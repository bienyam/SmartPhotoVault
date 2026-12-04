import AVFoundation
import Photos
import SwiftUI
import VideoToolbox

// Make smaller straight from Large videos (dev round item 5, approved by the owner 2026-12-02): one video
// or a batch, a quality level with a before and after size, the archive destination, one sign-off, then
// a job that archives each original (checked), makes the smaller copy and offers removing the originals
// with the usual sign-off and Apple's confirmation. Stays Pro (`ProFeature.makeSmaller`).

/// How small: an explicit HEVC bitrate and the longest side of the picture, at most 1080p.
enum ShrinkLevel: String, CaseIterable, Identifiable {
    case high, medium, small

    var id: String { rawValue }

    var title: String {
        switch self {
        case .high: "High"
        case .medium: "Medium"
        case .small: "Small"
        }
    }

    var detail: String {
        switch self {
        case .high: "looks the same"
        case .medium: "great on a phone"
        case .small: "for sharing"
        }
    }

    /// The longest side of the picture, in pixels. Never more than 1080p (owner rule, 2026-11-30).
    var longSide: Int {
        switch self {
        case .high, .medium: 1920
        case .small: 1280
        }
    }

    /// Video bits per second for a full frame of `longSide`; a smaller picture gets proportionally fewer.
    var videoBitrate: Int {
        switch self {
        case .high: 10_000_000
        case .medium: 5_000_000
        case .small: 2_000_000
        }
    }

    var audioBitrate: Int {
        switch self {
        case .high: 160_000
        case .medium: 128_000
        case .small: 96_000
        }
    }
}

/// The size and bitrate one video is encoded at.
struct ShrinkSize: Equatable {
    let width: Int
    let height: Int
    let bitrate: Int
}

enum ShrinkSettings {
    /// Fits the picture inside the level's frame (never larger than the original), with even sides,
    /// and scales the bitrate down for a picture with fewer pixels than the level's full frame.
    static func plan(width: Int, height: Int, level: ShrinkLevel) -> ShrinkSize {
        let long = max(width, height)
        guard long > 0, min(width, height) > 0 else {
            return ShrinkSize(width: level.longSide, height: level.longSide * 9 / 16, bitrate: level.videoBitrate)
        }
        let scale = min(1, Double(level.longSide) / Double(long))
        let w = even(Double(width) * scale), h = even(Double(height) * scale)
        let full = Double(level.longSide) * Double(level.longSide) * 9 / 16
        let share = min(1, max(0.25, Double(w * h) / full))
        return ShrinkSize(width: w, height: h, bitrate: Int(Double(level.videoBitrate) * share))
    }

    private static func even(_ value: Double) -> Int { max(2, Int(value.rounded()) / 2 * 2) }

    /// HEVC at an explicit average bitrate. HDR originals stay HDR: 10-bit Main10 with HLG colour.
    static func videoSettings(_ size: ShrinkSize, hdr: Bool) -> [String: Any] {
        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: size.bitrate,
            AVVideoMaxKeyFrameIntervalDurationKey: 2,
            AVVideoAllowFrameReorderingKey: true
        ]
        if hdr { compression[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main10_AutoLevel as String }
        let color: [String: Any] = hdr
            ? [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
               AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_2100_HLG,
               AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020]
            : [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
               AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
               AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]
        return [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: size.width,
            AVVideoHeightKey: size.height,
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
            AVVideoColorPropertiesKey: color,
            AVVideoCompressionPropertiesKey: compression
        ]
    }

    static func audioSettings(_ level: ShrinkLevel) -> [String: Any] {
        [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: level.audioBitrate]
    }
}

/// Before and after sizes, worked out from the level's bitrate and the video's length. Always shown as "about".
enum ShrinkEstimate {
    /// When the length isn't known (sample data, or Photos didn't say), an iPhone video of about 20 Mbit/s.
    static let assumedBitrate = 20_000_000.0

    static func bytes(original: Int64, seconds: Double?, width: Int?, height: Int?, level: ShrinkLevel) -> Int64 {
        guard original > 0 else { return 0 }
        let length = (seconds ?? 0) > 0 ? seconds! : Double(original) * 8 / assumedBitrate
        let size = ShrinkSettings.plan(width: width ?? 1920, height: height ?? 1080, level: level)
        // A little over the bitrates themselves, for the container and key frames.
        let bits = Double(size.bitrate + level.audioBitrate) * length * 1.02
        return min(original, Int64(bits / 8))
    }

    /// The same rule the finished copy must meet: at least a quarter smaller.
    static func worthIt(original: Int64, estimate: Int64) -> Bool {
        original > 0 && estimate > 0 && Double(estimate) <= Double(original) * 0.75
    }

    /// Each video's estimate at this level, for the ones it would make at least a quarter smaller.
    static func batch(_ videos: [AssetRecord], seconds: [String: Double], level: ShrinkLevel) -> (before: Int64, after: Int64, worth: [AssetRecord]) {
        var before: Int64 = 0, after: Int64 = 0, worth: [AssetRecord] = []
        for video in videos {
            let estimate = bytes(original: video.displayBytes, seconds: seconds[video.id], width: video.pixelWidth, height: video.pixelHeight, level: level)
            guard worthIt(original: video.displayBytes, estimate: estimate) else { continue }
            before += video.displayBytes
            after += estimate
            worth.append(video)
        }
        return (before, after, worth)
    }

    /// Each video's length from Photos. Reads no file.
    static func seconds(for ids: [String]) -> [String: Double] {
        var found: [String: Double] = [:]
        guard !ids.isEmpty else { return found }
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { asset, _, _ in
            found[asset.localIdentifier] = asset.duration
        }
        return found
    }
}

/// Which videos a batch may touch, and the safety rules between its steps.
enum ShrinkBatch {
    /// Videos that can be made smaller from Large videos: never a favorite or a protected item, a kind
    /// the archive can copy and check, not made smaller already, and not itself a smaller copy.
    static func eligible(_ videos: [AssetRecord], shrunk: [String: String]) -> [AssetRecord] {
        let smallCopies = Set(shrunk.values)
        return videos.filter {
            $0.mediaType == PHAssetMediaType.video.rawValue && !$0.keptForGood && shrunk[$0.id] == nil
                && !smallCopies.contains($0.id) && SmartGrouper.canArchive($0)
        }
    }

    /// The videos that may be made smaller after the copy step: each had a verified archive copy before
    /// the run or got one now, and a verified copy still stands after it. Nothing else goes on.
    static func covered(_ ids: [String], verifiedBefore: Set<String>, copiedNow: Set<String>, verifiedAfter: Set<String>) -> [String] {
        ids.filter { (verifiedBefore.contains($0) || copiedNow.contains($0)) && verifiedAfter.contains($0) }
    }

    /// Originals that may be offered for removal: a smaller copy is in Photos, a verified archive copy
    /// still stands, and it is never a favorite or a protected item.
    static func removable(_ ids: [String], shrunk: [String: String], verified: Set<String>, kept: Set<String>) -> [String] {
        ids.filter { shrunk[$0] != nil && verified.contains($0) && !kept.contains($0) }
    }
}

/// The removal sign-off's full text (behind the (i)), the same words as Make smaller in Archive.
enum ShrinkDisclosure {
    static func removal(count: Int) -> String {
        "I authorize TidyAway to delete \(count.formatted()) original videos from Apple Photos. A smaller copy of each stays in Photos, and the full-size original stays in your archive. If iCloud Photos is on, the originals will also be deleted from iCloud Photos and synced devices. Apple normally keeps deleted items in Recently Deleted for up to 30 days unless they're permanently deleted sooner."
    }

    /// ACTION_AUTHORIZATION.md, "Archive and make smaller": the checkbox line.
    static func line(count: Int, place: String) -> String {
        count == 1
            ? "I approve copying this video to \(place) and adding a smaller copy to Photos."
            : "I approve copying these \(count.formatted()) videos to \(place) and adding smaller copies to Photos."
    }

    /// ACTION_AUTHORIZATION.md, "Archive and make smaller": the full text behind (i).
    static func full(count: Int, place: String) -> String {
        "I authorize TidyAway to copy \(count.formatted()) \(count == 1 ? "video" : "videos") to \(place), check each copy, and only then add a smaller copy of each to Apple Photos. Videos already archived are not copied again. The originals stay in Photos until I remove them separately, with their own sign-off and Apple's confirmation. This step frees no space."
    }
}

/// Where originals go, chosen in the sheet and remembered for next time.
struct ShrinkTarget: Equatable {
    typealias Destination = PhotoArchiveView.Destination
    let kind: Destination
    /// For a folder, drive or server; nil for Google Drive, OneDrive and Dropbox.
    let folder: URL?

    var name: String {
        switch kind {
        case .google: "Google Drive"
        case .oneDrive: "OneDrive"
        case .dropbox: "Dropbox"
        default: folder?.lastPathComponent ?? kind.title
        }
    }

    private static let kindKey = "makeSmaller.where"
    private static let folderKey = "makeSmaller.folder"

    func remember(_ store: UserDefaults = .standard) {
        store.set(kind.rawValue, forKey: Self.kindKey)
        if let folder {
            let active = folder.startAccessingSecurityScopedResource()
            defer { if active { folder.stopAccessingSecurityScopedResource() } }
            store.set(try? folder.bookmarkData(), forKey: Self.folderKey)
        } else {
            store.removeObject(forKey: Self.folderKey)
        }
    }

    /// The last choice, if it can still be used without asking: a connected service, the saved drive,
    /// or a folder whose bookmark still opens.
    static func remembered(_ store: UserDefaults = .standard) -> (kind: Destination, folder: URL?)? {
        guard let raw = store.string(forKey: kindKey), let kind = Destination(rawValue: raw) else { return nil }
        switch kind {
        case .google, .oneDrive, .dropbox:
            return (kind, nil)
        case .drive:
            guard let saved = SavedDrive.load(), let status = DriveStatus.read(saved) else { return (kind, nil) }
            return (kind, status.url)
        default:
            var stale = false
            guard let data = store.data(forKey: folderKey),
                  let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale) else { return (kind, nil) }
            return (kind, url)
        }
    }
}

/// One video made smaller, for the result list.
struct ShrinkResult: Identifiable, Equatable {
    let id: String
    let name: String
    let before: Int64
    let after: Int64
}

/// The running batch. App-wide, so leaving Large videos (or the tab) never loses it; a pill above the
/// tab bar shows its progress and opens it.
@MainActor
final class ShrinkJob: ObservableObject {
    static let shared = ShrinkJob()

    enum Stage: Equatable { case idle, copying, shrinking, finished }

    @Published private(set) var stage = Stage.idle
    @Published private(set) var total = 0
    @Published private(set) var done = 0
    /// How far the current video is, 0 to 1.
    @Published private(set) var current: Double = 0
    @Published private(set) var placeName = ""
    @Published private(set) var made: [ShrinkResult] = []
    @Published private(set) var notes: [String] = []
    /// Originals removed from this batch already, so they aren't offered again.
    @Published private(set) var removedIDs: Set<String> = []
    @Published var showing = false
    @Published private(set) var stopping = false
    let run = ArchiveRun()
    /// Started with the app (the pill reads the job at launch), so a home server's Wi-Fi is known by the time a copy runs.
    private let wifi = ArchiveWiFi()
    private var task: Task<Void, Never>?
    private var background: UIBackgroundTaskIdentifier = .invalid

    var isRunning: Bool { stage == .copying || stage == .shrinking }
    var waiting: [ShrinkResult] { made.filter { !removedIDs.contains($0.id) } }

    /// Starts a batch. The sheet has the sign-off; this logs it, copies the originals that have no
    /// verified copy yet, and makes smaller only what is covered by a verified copy.
    func start(_ videos: [AssetRecord], level: ShrinkLevel, target: ShrinkTarget, demo: Bool) {
        guard !isRunning, !videos.isEmpty else { return }
        made = []
        notes = []
        removedIDs = []
        done = 0
        current = 0
        stopping = false
        total = videos.count
        placeName = target.name
        if demo {
            stage = .finished
            notes = ["Sample data. Nothing was copied or changed."]
            return
        }
        let operation = UUID()
        guard (try? InventoryStore.openDefault().log("Authorized archive copy and make smaller (\(operation)), disclosure v1, \(videos.count) video(s), \(level.rawValue) quality.")) != nil else {
            stage = .finished
            notes = ["The app could not save your authorization. Nothing was copied. Try again."]
            return
        }
        target.remember()
        stage = .copying
        UIApplication.shared.isIdleTimerDisabled = true
        holdInBackground()
        task = Task { await work(videos, level: level, target: target, operation: operation) }
    }

    func stop() {
        stopping = true
        run.stopping = true
        task?.cancel()
    }

    /// Clears a finished batch (the pill goes away).
    func close() {
        guard !isRunning else { return }
        stage = .idle
        showing = false
        made = []
        notes = []
        removedIDs = []
    }

    private func work(_ videos: [AssetRecord], level: ShrinkLevel, target: ShrinkTarget, operation: UUID) async {
        defer {
            UIApplication.shared.isIdleTimerDisabled = false
            releaseBackground()
        }
        let ids = videos.map(\.id)
        let before = await Task.detached(priority: .userInitiated) { BackupLedger.verifiedPhotoIDs(among: ids) }.value
        let toCopy = videos.filter { !before.contains($0.id) }
        var copiedNow: Set<String> = []
        if !toCopy.isEmpty {
            let items = await Task.detached(priority: .userInitiated) { Self.archiveItems(toCopy) }.value
            if items.count < toCopy.count {
                notes.append("\((toCopy.count - items.count).formatted()) couldn't be read from Photos, so they were left as they are.")
            }
            run.start(items.count)
            copiedNow = await copy(items, to: target)
        }
        try? InventoryStore.openDefault().log("Archive copy (\(operation)) for make smaller: \(copiedNow.count) of \(toCopy.count) copied and checked; \(before.count) already archived.")
        let after = await Task.detached(priority: .userInitiated) { BackupLedger.verifiedPhotoIDs(among: ids) }.value
        let covered = ShrinkBatch.covered(ids, verifiedBefore: before, copiedNow: copiedNow, verifiedAfter: after)
        if covered.count < ids.count, !Task.isCancelled {
            let left = ids.count - covered.count
            notes.append("\(left.formatted()) \(left == 1 ? "video wasn't" : "videos weren't") archived and checked, so \(left == 1 ? "it was" : "they were") left as \(left == 1 ? "it is" : "they are").")
        }
        stage = .shrinking
        total = covered.count
        done = 0
        let byID = Dictionary(videos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var left = 0
        for id in covered {
            if Task.isCancelled { break }
            guard let video = byID[id] else { continue }
            current = 0
            do {
                let small = try await VideoShrinker.shrink(id, level: level) { [weak self] share in self?.current = share }
                ShrunkVideos.add(original: id, smaller: small.smallerID)
                made.append(ShrinkResult(id: id, name: video.filename, before: video.displayBytes, after: small.bytes))
            } catch is CancellationError {
                break
            } catch {
                left += 1
                notes.append("\(video.filename): \(error.localizedDescription)")
            }
            done += 1
        }
        if Task.isCancelled { notes.append("Stopped. Videos not reached yet were left as they are.") }
        try? InventoryStore.openDefault().log("Make smaller (\(operation)): \(made.count) smaller copies added to Photos; \(left) left as they were. Originals untouched until removed separately.")
        current = 0
        stage = .finished
        stopping = false
        task = nil
    }

    /// The same items the Archive tab and Memories copy: each original with the scan's fingerprints.
    nonisolated static func archiveItems(_ records: [AssetRecord]) -> [ArchiveItem] {
        var names: [String: String] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: records.map(\.id), options: nil).enumerateObjects { asset, _, _ in
            names[asset.localIdentifier] = VerifiedArchive.primary(for: asset)?.originalFilename
        }
        return records.compactMap { record in
            guard let name = names[record.id] else { return nil }
            return ArchiveItem(id: record.id, name: name, source: .photo(record.id, expected: ArchivePlan.primaryFingerprint(of: record)),
                               size: record.displayBytes > 0 ? record.displayBytes : nil,
                               expectedParts: ArchivePlan.partFingerprints(of: record))
        }
    }

    /// The shipped copy-and-check loops. Returns the items whose copy was checked and recorded.
    private func copy(_ items: [ArchiveItem], to target: ShrinkTarget) async -> Set<String> {
        switch target.kind {
        case .google:
            let google = GoogleDriveAccount.shared
            let result = await ArchiveEngine.copyToGoogleDrive(items, accessToken: { try await google.accessToken() }, run: run)
            notes += result.problems
            return Set(result.copies.keys)
        case .oneDrive, .dropbox:
            let service: CloudService = target.kind == .oneDrive ? .oneDrive : .dropbox
            let account = CloudAccount.shared(service)
            let result = await ArchiveEngine.copyToCloud(items, service: service, folder: OnlineFolders.chosen(OnlinePlace(service)),
                                                         accessToken: { try await account.accessToken() }, run: run)
            notes += result.problems
            return Set(result.copies.keys)
        default:
            guard let folder = target.folder else {
                notes.append("The folder couldn't be opened. Nothing was copied.")
                return []
            }
            let result = await ArchiveEngine.copyToFolder(items, destination: folder, home: target.kind == .home, wifi: wifi, run: run)
            notes += result.problems
            return Set(result.copies.keys)
        }
    }

    /// iOS gives a little time to finish when TidyAway goes to the background; the job asks for it.
    private func holdInBackground() {
        releaseBackground()
        background = UIApplication.shared.beginBackgroundTask(withName: "Make smaller") { [weak self] in
            Task { @MainActor in self?.releaseBackground() }
        }
    }

    private func releaseBackground() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }

    /// Removes the originals of this batch that are still safe to remove, after the usual sign-off;
    /// Photos shows Apple's own confirmation.
    func removeOriginals(model: DashboardModel) async -> DuplicateRemovalOutcome {
        let ids = waiting.map(\.id)
        let check = await Task.detached(priority: .userInitiated) { () -> (verified: Set<String>, kept: Set<String>) in
            var kept: Set<String> = []
            PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { asset, _, _ in
                if asset.keptForGood { kept.insert(asset.localIdentifier) }
            }
            return (BackupLedger.verifiedPhotoIDs(among: ids), kept)
        }.value
        let safe = ShrinkBatch.removable(ids, shrunk: ShrunkVideos.all(), verified: check.verified, kept: check.kept)
        guard !safe.isEmpty else { return .blocked("The archive copies couldn't be checked, so nothing was removed.") }
        let bytes = made.filter { safe.contains($0.id) }.reduce(0) { $0 + $1.before }
        let outcome = await model.removeItems(safe, bytes: bytes, from: "videos made smaller")
        if case .removed = outcome {
            removedIDs.formUnion(safe)
            ShrunkVideos.keep(only: Set(ShrunkVideos.all().keys).subtracting(safe))
        }
        return outcome
    }
}

/// Large videos: the shipped list (select, delete, archive instead) plus Make smaller on one video or
/// on the selection. The toolbar's Make smaller for already-archived videos stays as it was.
struct LargeVideosView: View {
    let videos: [AssetRecord]
    @ObservedObject var model: DashboardModel
    /// Set when opened from the Large videos tile: the result screen then offers the next group.
    var group: FreeUpGroup? = nil
    @EnvironmentObject private var pro: ProStore
    @State private var seconds: [String: Double] = [:]
    @State private var request: ShrinkRequest?
    @State private var offer: ProOffer?

    var body: some View {
        CleanupListView(title: "Large videos",
                        guidance: "Videos are usually the biggest files on an \(Device.name). These are the ones on this \(Device.name), largest first.",
                        items: videos, source: "Large videos", allowsRemoval: true, model: model,
                        selectionAction: action, group: group)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { MakeSmallerView(videos: videos, model: model) } label: {
                        Label("Make smaller", systemImage: "arrow.down.right.and.arrow.up.left")
                    }
                    .accessibilityIdentifier("videos-make-smaller")
                }
            }
            .sheet(item: $request) { request in
                MakeSmallerSheet(request: request, seconds: seconds, model: model).environmentObject(pro)
            }
            .proSheet($offer, pro: pro)
            .task {
                let ids = videos.map(\.id)
                seconds = await Task.detached(priority: .utility) { ShrinkEstimate.seconds(for: ids) }.value
            }
    }

    private var unlocked: Bool { pro.allows(.makeSmaller) }

    private var action: ListSelectionAction {
        ListSelectionAction(
            rowTitle: "Make smaller",
            systemImage: "arrow.down.right.and.arrow.up.left",
            identifier: "make-selected-smaller",
            locked: !unlocked,
            title: { selected in
                let usable = ShrinkBatch.eligible(selected, shrunk: ShrunkVideos.all())
                let estimate = ShrinkEstimate.batch(usable, seconds: seconds, level: .medium)
                let saves = estimate.before - estimate.after
                let count = "Make \(selected.count == 1 ? "it" : selected.count.formatted()) smaller"
                return saves > 0 ? "\(count) · saves about \(saves.fileSize)" : count
            },
            perform: { selected, focus in
                guard unlocked else {
                    offer = ProOffer(id: "make-smaller", title: "Make videos smaller",
                                     what: "keeps a smaller copy of each video on this \(Device.name), after the full size is copied to your archive and checked.",
                                     found: selected.count > 1 ? "\(selected.count.formatted()) videos selected." : nil,
                                     symbol: "arrow.down.right.and.arrow.up.left")
                    return
                }
                request = ShrinkRequest(selected: selected, focus: focus)
            })
    }
}

/// What the sheet opens with: the selection, and the one video it was opened on, if any.
struct ShrinkRequest: Identifiable {
    let id = UUID()
    let selected: [AssetRecord]
    let focus: AssetRecord?
}

/// "Make N videos smaller": One video / All N selected, three levels with before → after, where the
/// originals go, the sign-off and one button. Mockup 1.0.3, walkthrough "Make smaller" and navigation §4.
struct MakeSmallerSheet: View {
    typealias Destination = PhotoArchiveView.Destination
    enum Scope: Hashable { case one, all }

    let request: ShrinkRequest
    let seconds: [String: Double]
    @ObservedObject var model: DashboardModel
    @EnvironmentObject private var pro: ProStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var job = ShrinkJob.shared
    @ObservedObject private var google = GoogleDriveAccount.shared
    @ObservedObject private var oneDrive = CloudAccount.oneDrive
    @ObservedObject private var dropbox = CloudAccount.dropbox
    @State private var scope = Scope.all
    @State private var level = ShrinkLevel.medium
    @State private var kind: Destination?
    @State private var folder: URL?
    @State private var check: FolderCheck?
    @State private var choosingWhere = false
    @State private var picking = false
    @State private var consent = false
    @State private var showFullText = false
    @State private var archivedBytes: Int64 = 0
    @State private var alreadyArchived: Set<String> = []

    private var usable: [AssetRecord] { ShrinkBatch.eligible(request.selected, shrunk: ShrunkVideos.all()) }
    private var one: AssetRecord? {
        let pick = usable
        if let focus = request.focus, let found = pick.first(where: { $0.id == focus.id }) { return found }
        return pick.first
    }
    private var inScope: [AssetRecord] {
        if scope == .one || usable.count == 1 { return one.map { [$0] } ?? [] }
        return usable
    }
    private var estimate: (before: Int64, after: Int64, worth: [AssetRecord]) { ShrinkEstimate.batch(inScope, seconds: seconds, level: level) }
    private var chosen: [AssetRecord] { estimate.worth }
    private var toCopyBytes: Int64 { chosen.filter { !alreadyArchived.contains($0.id) }.reduce(0) { $0 + $1.displayBytes } }
    private var target: ShrinkTarget? { kind.map { ShrinkTarget(kind: $0, folder: folder) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    if usable.count > 1 {
                        Picker("Which", selection: $scope) {
                            Text("One video").tag(Scope.one)
                            Text("All \(usable.count.formatted()) selected").tag(Scope.all)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: scope) { _, _ in consent = false }
                        .accessibilityIdentifier("shrink-scope")
                    }
                    ForEach(ShrinkLevel.allCases) { option in levelRow(option) }
                    leftOut
                    whereCard
                    allowanceLine
                    if ready, !chosen.isEmpty { signOff }
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) { footer.padding(.horizontal, 20).padding(.top, 8).background(Brand.backdrop) }
            .background(Brand.backdrop.ignoresSafeArea())
            .navigationTitle("Make smaller")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                }
            }
        }
        .presentationDetents([.large])
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { use(url) }
        }
        .task { await load() }
        .accessibilityIdentifier("shrink-sheet")
    }

    // MARK: Parts

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(inScope.count == 1 ? "Make it smaller" : "Make \(inScope.count.formatted()) videos smaller")
                    .font(.title2.weight(.bold)).foregroundStyle(Brand.ink)
                    .accessibilityIdentifier("shrink-title")
                ProBadge()
            }
            Text(inScope.count == 1 ? "Keeps the full-size original in your archive first." : "Full-size originals go to your archive first.")
                .font(.subheadline).foregroundStyle(Brand.muted)
        }
    }

    private func levelRow(_ option: ShrinkLevel) -> some View {
        let sizes = ShrinkEstimate.batch(inScope, seconds: seconds, level: option)
        let picked = level == option
        return Button {
            level = option
            consent = false
        } label: {
            HStack(spacing: 10) {
                Image(systemName: picked ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(picked ? Brand.primary : Brand.muted)
                    .accessibilityHidden(true)
                Text("\(option.title) · \(option.detail)").font(.callout).foregroundStyle(Brand.ink)
                Spacer(minLength: 8)
                Text(sizes.worth.isEmpty ? "won't get smaller" : "\(sizes.before.fileSize) → about \(sizes.after.fileSize)")
                    .font(.callout.weight(.semibold)).monospacedDigit().foregroundStyle(sizes.worth.isEmpty ? Brand.muted : Brand.ink)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 14).frame(minHeight: 52)
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(picked ? Brand.primary : Brand.cardEdge, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityIdentifier("shrink-level-\(option.rawValue)")
    }

    @ViewBuilder private var leftOut: some View {
        let skipped = request.selected.count - usable.count
        if skipped > 0 {
            Text("\(skipped.formatted()) selected can't be made smaller here (favorites, slo-mo, or made smaller already).")
                .font(.footnote).foregroundStyle(Brand.muted)
        }
        let small = inScope.count - chosen.count
        if small > 0 {
            Text("\(small.formatted()) wouldn't get at least a quarter smaller at this level, so \(small == 1 ? "it's" : "they're") left out.")
                .font(.footnote).foregroundStyle(Brand.muted)
        }
        let archived = chosen.filter { alreadyArchived.contains($0.id) }.count
        if archived > 0 {
            Text("\(archived.formatted()) already archived and checked, so \(archived == 1 ? "it isn't" : "they aren't") copied again.")
                .font(.footnote).foregroundStyle(Brand.muted)
        }
    }

    @ViewBuilder private var whereCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(inScope.count == 1 ? "Original goes to:" : "Originals go to:").font(.subheadline).foregroundStyle(Brand.muted)
                Text(kind == nil ? "Choose" : placeName).font(.subheadline.weight(.bold)).foregroundStyle(Brand.ink).lineLimit(1)
                Spacer(minLength: 8)
                Button(choosingWhere ? "Done" : (kind == nil ? "Choose" : "Change")) { choosingWhere.toggle() }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Brand.primary)
                    .accessibilityIdentifier("shrink-where-change")
            }
            .padding(.horizontal, 14).frame(minHeight: 48)
            if choosingWhere || kind == nil {
                ForEach(Destination.offered, id: \.self) { place in
                    Divider().overlay(Brand.hairline)
                    Button { choose(place) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: place.icon).frame(width: 24).foregroundStyle(Brand.primary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(place.title).font(.callout).foregroundStyle(Brand.ink)
                                Text(status(of: place)).font(.caption).foregroundStyle(Brand.muted)
                            }
                            Spacer()
                            if kind == place { Image(systemName: "checkmark").foregroundStyle(Brand.primary) }
                        }
                        .padding(.horizontal, 14).frame(minHeight: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("shrink-where-\(String(describing: place))")
                }
            }
        }
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        if let kind, needsSignIn(kind) {
            Button("Connect \(kind.title)") { Task { await connect(kind) } }
                .font(.callout.weight(.semibold)).foregroundStyle(Brand.primary)
        }
        if let problem = check?.problem {
            Text(problem).font(.footnote).foregroundStyle(Brand.caution)
        }
    }

    @ViewBuilder private var allowanceLine: some View {
        switch ProStore.archiveAllowance(used: archivedBytes, selection: toCopyBytes, unlocked: pro.allows(.unlimitedArchive)) {
        case .over:
            Text("These originals are more than what's left of the free 5 GB of archiving.").font(.footnote).foregroundStyle(Brand.muted)
        default:
            EmptyView()
        }
    }

    private var signOff: some View {
        HStack(alignment: .top, spacing: 8) {
            Button { consent.toggle() } label: {
                Label(ShrinkDisclosure.line(count: chosen.count, place: placeName), systemImage: consent ? "checkmark.square.fill" : "square")
                    .font(.footnote).foregroundStyle(Brand.ink).multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(consent ? .isSelected : [])
            .accessibilityIdentifier("shrink-consent")
            Button { showFullText = true } label: { Image(systemName: "info.circle").foregroundStyle(Brand.primary) }
                .accessibilityLabel("Full wording")
                .popover(isPresented: $showFullText) {
                    Text(ShrinkDisclosure.full(count: chosen.count, place: placeName)).font(.footnote).padding()
                        .presentationCompactAdaptation(.popover)
                }
        }
        .padding(14)
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(consent ? Brand.primary : Brand.cardEdge, lineWidth: 1.5))
    }

    private var footer: some View {
        VStack(spacing: 4) {
            Button { go() } label: {
                Text("Archive and make smaller").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .tint(Brand.primary)
            .disabled(!canGo)
            .accessibilityIdentifier("shrink-go")
            Text(job.isRunning ? "Another batch is still running. It shows above the tab bar."
                               : "Originals stay in Photos until you remove them, with Apple's confirmation.")
                .font(.footnote).foregroundStyle(Brand.muted).multilineTextAlignment(.center)
        }
        .padding(.bottom, 10)
    }

    // MARK: State

    private var ready: Bool {
        guard let kind else { return false }
        switch kind {
        case .google: return google.connected
        case .oneDrive: return oneDrive.connected
        case .dropbox: return dropbox.connected
        default: return folder != nil && check?.problem == nil
        }
    }

    private var canGo: Bool {
        guard consent, ready, !chosen.isEmpty, !job.isRunning, pro.allows(.makeSmaller) else { return false }
        if case .over = ProStore.archiveAllowance(used: archivedBytes, selection: toCopyBytes, unlocked: pro.allows(.unlimitedArchive)) {
            return false
        }
        return true
    }

    private var placeName: String {
        switch kind {
        case .google: "Google Drive"
        case .oneDrive: "OneDrive"
        case .dropbox: "Dropbox"
        default: folder?.lastPathComponent ?? kind?.title ?? "your archive"
        }
    }

    private func status(of place: Destination) -> String {
        switch place {
        case .google: return google.connected ? "Connected" + (google.email.map { " · \($0)" } ?? "") : "Not set up yet"
        case .oneDrive: return oneDrive.connected ? "Connected" : "Not set up yet"
        case .dropbox: return dropbox.connected ? "Connected" : "Not set up yet"
        case .drive: return kind == .drive && folder != nil ? folder!.lastPathComponent : (SavedDrive.load()?.name ?? "Choose it in Files")
        default: return kind == place && folder != nil ? folder!.lastPathComponent : "Choose a folder in Files"
        }
    }

    private func needsSignIn(_ place: Destination) -> Bool {
        switch place {
        case .google: !google.connected
        case .oneDrive: !oneDrive.connected
        case .dropbox: !dropbox.connected
        default: false
        }
    }

    // MARK: Actions

    private func load() async {
        // Opened on one row: that video first, the rest of the selection one tap away.
        if request.focus != nil { scope = .one }
        if let saved = ShrinkTarget.remembered() {
            kind = saved.kind
            if let url = saved.folder { use(url) }
        }
        let ids = request.selected.map(\.id)
        let demo = model.isDemo
        let found = await Task.detached(priority: .userInitiated) { () -> (Int64, Set<String>) in
            let used = (try? InventoryStore.openDefault().archivedBytes()) ?? 0
            return (used, demo ? [] : BackupLedger.verifiedPhotoIDs(among: ids))
        }.value
        archivedBytes = found.0
        alreadyArchived = found.1
    }

    private func choose(_ place: Destination) {
        consent = false
        kind = place
        folder = nil
        check = nil
        switch place {
        case .google, .oneDrive, .dropbox:
            choosingWhere = false
        case .drive:
            if let saved = SavedDrive.load(), let status = DriveStatus.read(saved) { use(status.url) } else { picking = true }
        default:
            picking = true
        }
    }

    private func use(_ url: URL) {
        folder = url
        check = nil
        choosingWhere = false
        if kind == .drive { SavedDrive.remember(url) }
        Task { check = await Task.detached(priority: .userInitiated) { FolderCheck.run(on: url) }.value }
    }

    private func connect(_ place: Destination) async {
        switch place {
        case .google: await google.connect()
        case .oneDrive: await oneDrive.connect()
        case .dropbox: await dropbox.connect()
        default: break
        }
    }

    private func go() {
        guard canGo, let target else { return }
        consent = false
        ShrinkJob.shared.start(chosen, level: level, target: target, demo: model.isDemo)
        dismiss()
    }
}

/// The batch's progress, above the tab bar on every tab. Tapping it opens the batch.
struct ShrinkJobPill: View {
    @ObservedObject var model: DashboardModel
    @ObservedObject private var job = ShrinkJob.shared
    @ObservedObject private var run = ShrinkJob.shared.run

    var body: some View {
        if job.stage != .idle {
            Button { job.showing = true } label: {
                HStack(spacing: 10) {
                    if job.isRunning {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: job.made.isEmpty ? "info.circle" : "checkmark.circle.fill")
                            .foregroundStyle(job.made.isEmpty ? Brand.muted : Brand.safe)
                    }
                    Text(text).font(.footnote.weight(.semibold)).foregroundStyle(Brand.ink)
                        .lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up").font(.caption.weight(.bold)).foregroundStyle(Brand.muted)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Brand.hairline, lineWidth: 1))
                .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .accessibilityIdentifier("shrink-pill")
            .sheet(isPresented: $job.showing) { ShrinkJobView(model: model) }
        }
    }

    private var text: String {
        switch job.stage {
        case .idle: ""
        case .copying: "Copying \(run.total.formatted()) originals to \(job.placeName) and checking each one… \(min(run.tried + 1, max(run.total, 1)).formatted()) of \(run.total.formatted())"
        case .shrinking: "Making videos smaller… \(min(job.done + 1, max(job.total, 1)).formatted()) of \(job.total.formatted())"
        case .finished:
            job.waiting.isEmpty ? (job.made.isEmpty ? "Make smaller finished" : "Smaller copies are in Photos")
                : "\(job.waiting.count.formatted()) smaller · remove originals to get the space back"
        }
    }
}

/// The batch opened from the pill: progress and Stop while it runs; then each before → after, any
/// problems, and removing the originals with the usual sign-off and Apple's confirmation.
struct ShrinkJobView: View {
    @ObservedObject var model: DashboardModel
    @ObservedObject private var job = ShrinkJob.shared
    @ObservedObject private var run = ShrinkJob.shared.run
    @Environment(\.dismiss) private var dismiss
    @State private var agreed = false
    @State private var removing = false
    @State private var message: String?
    @State private var result: RemovedResult?

    private var waitingBytes: Int64 { job.waiting.reduce(0) { $0 + $1.before } }

    var body: some View {
        NavigationStack {
            List {
                switch job.stage {
                case .copying:
                    Section {
                        ProgressView(value: Double(run.tried), total: Double(max(run.total, 1))) {
                            Text("Copying originals to \(job.placeName) and checking each one: \(run.tried.formatted()) of \(run.total.formatted())")
                        }
                        if let phase = run.phase { Text(phase).font(.footnote).foregroundStyle(.secondary) }
                    }
                    stopSection
                case .shrinking:
                    Section {
                        ProgressView(value: Double(job.done) + job.current, total: Double(max(job.total, 1))) {
                            Text("Making videos smaller: \(min(job.done + 1, max(job.total, 1)).formatted()) of \(job.total.formatted())")
                        }
                        Text("Keep TidyAway open. Large videos can take a minute each.").font(.footnote).foregroundStyle(.secondary)
                    }
                    stopSection
                case .finished, .idle:
                    if !job.made.isEmpty {
                        Section("Smaller copies made") {
                            ForEach(job.made) { video in
                                HStack {
                                    Text(video.name).lineLimit(1)
                                    Spacer()
                                    Text("\(video.before.fileSize) → \(video.after.fileSize)")
                                        .font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                                }
                            }
                            if !job.waiting.isEmpty {
                                Text("Remove the originals to get the space back. Apple asks you to confirm, and they wait in Recently Deleted for 30 days.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if !job.notes.isEmpty {
                    Section { ForEach(job.notes, id: \.self) { Text($0).font(.footnote) } }
                }
            }
            .navigationTitle("Make smaller")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if job.isRunning {
                        Button("Hide") { dismiss() }
                    } else {
                        Button("Done") {
                            if job.waiting.isEmpty { job.close() } else { dismiss() }
                        }
                        .accessibilityIdentifier("shrink-done")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if job.stage == .finished, !job.waiting.isEmpty {
                    RemovalBar(count: job.waiting.count, bytes: waitingBytes, fullText: ShrinkDisclosure.removal(count: job.waiting.count),
                               working: removing, message: message, agreed: $agreed, delete: remove)
                }
            }
            .sheet(item: $result, onDismiss: { if job.waiting.isEmpty { job.close() } }) {
                RescueResultView(result: $0, note: "Smaller copies stay in Photos. The full-size originals are in your archive; Get back brings them back.")
            }
        }
        .accessibilityIdentifier("shrink-job")
    }

    private var stopSection: some View {
        Section {
            Button(job.stopping ? "Stopping…" : "Stop") { job.stop() }.disabled(job.stopping)
            Text("You can leave this screen; the pill above the tab bar keeps the progress.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func remove() {
        guard agreed, !removing else { return }
        removing = true
        message = nil
        Task {
            let outcome = await job.removeOriginals(model: model)
            removing = false
            agreed = false
            switch outcome {
            case let .removed(count, bytes): result = RemovedResult(count: count, bytes: bytes)
            case .cancelled: message = "Cancelled. Nothing was removed."
            case .sample: message = "Sample data. Nothing was removed."
            case .blocked(let reason): message = reason
            }
        }
    }
}
