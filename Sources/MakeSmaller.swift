import AVFoundation
import Photos
import SwiftUI

/// Videos made smaller, kept between launches: each original's ID with its smaller copy's ID. An
/// original listed here is never made smaller twice; it waits for the person to remove it.
enum ShrunkVideos {
    private static let key = "shrunkVideos"

    static func all(_ store: UserDefaults = .standard) -> [String: String] {
        store.dictionary(forKey: key) as? [String: String] ?? [:]
    }

    static func add(original: String, smaller: String, store: UserDefaults = .standard) {
        var map = all(store)
        map[original] = smaller
        store.set(map, forKey: key)
    }

    /// Forgets originals that are gone (removed, or deleted elsewhere).
    static func keep(only originals: Set<String>, store: UserDefaults = .standard) {
        let map = all(store).filter { originals.contains($0.key) }
        store.set(map, forKey: key)
    }
}

/// Which large videos can be made smaller: archived first (a checked full-size copy is in the
/// archive), not a favorite, big enough to be worth it, and not already made smaller.
enum ShrinkCandidates {
    static let minimum: Int64 = 100_000_000

    static func pick(videos: [AssetRecord], archivedPhotoIDs: Set<String>, shrunk: [String: String]) -> (ready: [AssetRecord], notArchived: Int) {
        let smallCopies = Set(shrunk.values)
        let eligible = videos.filter { !$0.keptForGood && $0.displayBytes >= minimum && shrunk[$0.id] == nil && !smallCopies.contains($0.id) }
        let ready = eligible.filter { archivedPhotoIDs.contains($0.id) }
        return (ready, eligible.count - ready.count)
    }

    /// A smaller copy is kept only when it saves at least a quarter, and plays as long as the original.
    static func worthKeeping(original: Int64, smaller: Int64, originalSeconds: Double, smallerSeconds: Double) -> Bool {
        smaller > 0 && Double(smaller) <= Double(original) * 0.75 && abs(originalSeconds - smallerSeconds) <= 1.0
    }
}

enum ShrinkError: LocalizedError {
    case gone, noExport, exportFailed(String), notSmaller, notSaved
    var errorDescription: String? {
        switch self {
        case .gone: "It's no longer in Photos."
        case .noExport: "Photos couldn't prepare it."
        case .exportFailed(let reason): "Making it smaller failed: \(reason)"
        case .notSmaller: "It wouldn't get much smaller, so it was left as it is."
        case .notSaved: "The smaller copy couldn't be saved to Photos."
        }
    }
}

/// Makes one video smaller: HEVC at up to 1080p, written to a temporary file, checked (shorter by no
/// more than a second, at least a quarter smaller), then added to Photos as a new item with the
/// original's date and place. The original is not touched here.
enum VideoShrinker {
    static let preset = AVAssetExportPresetHEVC1920x1080

    static func shrink(_ id: String) async throws -> (smallerID: String, bytes: Int64) {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { throw ShrinkError.gone }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        let session: AVAssetExportSession = try await withCheckedThrowingContinuation { done in
            PHImageManager.default().requestExportSession(forVideo: asset, options: options, exportPreset: preset) { session, _ in
                if let session { done.resume(returning: session) } else { done.resume(throwing: ShrinkError.noExport) }
            }
        }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("smaller-\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: output) }
        session.outputURL = output
        session.outputFileType = .mov
        session.shouldOptimizeForNetworkUse = false
        await withTaskCancellationHandler {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                session.exportAsynchronously { done.resume() }
            }
        } onCancel: { session.cancelExport() }
        try Task.checkCancellation()
        guard session.status == .completed else {
            throw ShrinkError.exportFailed(session.error?.localizedDescription ?? "unknown")
        }
        let bytes = Int64((try? output.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        let seconds = try await AVURLAsset(url: output).load(.duration).seconds
        let original = DuplicateScanner.reportedSize(of: PHAssetResource.assetResources(for: asset)) ?? 0
        guard ShrinkCandidates.worthKeeping(original: original, smaller: bytes, originalSeconds: asset.duration, smallerSeconds: seconds) else {
            throw ShrinkError.notSmaller
        }
        var placeholder: String?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let resource = PHAssetResourceCreationOptions()
            resource.shouldMoveFile = true
            request.addResource(with: .video, fileURL: output, options: resource)
            request.creationDate = asset.creationDate
            request.location = asset.location
            placeholder = request.placeholderForCreatedAsset?.localIdentifier
        }
        guard let placeholder else { throw ShrinkError.notSaved }
        return (placeholder, bytes)
    }
}

/// Large videos › Make smaller (Pro). For archived videos only: a smaller copy goes into Photos, the
/// full size stays in the archive, and the person then removes the originals with the usual sign-off
/// and Apple's confirmation. Nothing is pre-selected; favorites are never offered.
struct MakeSmallerView: View {
    let videos: [AssetRecord]
    @ObservedObject var model: DashboardModel
    @EnvironmentObject private var pro: ProStore
    @State private var ready: [AssetRecord] = []
    @State private var notArchived = 0
    @State private var picked: Set<String> = []
    @State private var working = false
    @State private var done = 0
    @State private var total = 0
    /// Originals whose smaller copy is in Photos, waiting to be removed: original ID → (name, saved bytes).
    @State private var waiting: [AssetRecord] = []
    @State private var smallerBytes: [String: Int64] = [:]
    @State private var notes: [String] = []
    @State private var agreed = false
    @State private var removing = false
    @State private var message: String?
    @State private var result: RemovedResult?
    @State private var offer: ProOffer?
    @State private var task: Task<Void, Never>?

    private var unlocked: Bool { pro.allows(.makeSmaller) }
    private var waitingBytes: Int64 { waiting.reduce(0) { $0 + $1.displayBytes } }

    var body: some View {
        List {
            Section {
                Text("A smaller copy of each video stays on this \(Device.name) and in Photos. The full-size original is already in your archive, so you can get it back any time.")
                    .font(.subheadline).foregroundStyle(.secondary)
                if notArchived > 0 {
                    Text("\(notArchived.formatted()) more large \(notArchived == 1 ? "video isn't" : "videos aren't") archived yet. Archive them first to make them smaller.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("smaller-not-archived")
                }
            }
            if !unlocked {
                Section {
                    HStack { Text("Make smaller is part of TidyAway Pro."); Spacer(); ProBadge() }
                    Button("See what Pro adds") {
                        offer = ProOffer(id: "make-smaller", title: "Make videos smaller",
                                         what: "keeps a smaller copy of each archived video on this \(Device.name), while the full size stays in your archive.",
                                         found: ready.isEmpty ? nil : "\(ready.count.formatted()) archived videos could be made smaller.",
                                         symbol: "arrow.down.right.and.arrow.up.left")
                    }
                    .accessibilityIdentifier("smaller-pro")
                }
            }
            if !waiting.isEmpty {
                Section("Smaller copies made") {
                    ForEach(waiting) { video in
                        HStack {
                            Text(video.filename).lineLimit(1)
                            Spacer()
                            Text("\(video.displayBytes.fileSize) → \((smallerBytes[video.id] ?? 0).fileSize)")
                                .font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    Text("Remove the originals to get the space back. Apple asks you to confirm, and they wait in Recently Deleted for 30 days.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if !notes.isEmpty {
                Section { ForEach(notes, id: \.self) { Text($0).font(.footnote) } }
            }
            if working {
                Section {
                    ProgressView(value: Double(done), total: Double(max(total, 1))) {
                        Text("Making videos smaller: \(done) of \(total)")
                    }
                    Text("Keep TidyAway open. Large videos can take a minute each.").font(.footnote).foregroundStyle(.secondary)
                    Button("Stop") { task?.cancel() }
                }
            } else if unlocked, !ready.isEmpty {
                Section("Archived videos") {
                    Button(picked.count == ready.count ? "Select none" : "Select all") {
                        picked = picked.count == ready.count ? [] : Set(ready.map(\.id))
                    }
                    .accessibilityIdentifier("smaller-select-all")
                    ForEach(ready) { video in
                        Button { toggle(video.id) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: picked.contains(video.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(picked.contains(video.id) ? Brand.primary : Color.secondary)
                                    .accessibilityHidden(true)
                                AssetThumbnail(assetID: video.id)
                                Text(video.filename).lineLimit(1)
                                Spacer()
                                Text(video.displayBytes.fileSize).font(.subheadline.weight(.semibold)).monospacedDigit()
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(picked.contains(video.id) ? .isSelected : [])
                        .accessibilityIdentifier("smaller-video")
                    }
                    Button("Make \(picked.count.formatted()) smaller") { start() }
                        .font(.headline)
                        .disabled(picked.isEmpty)
                        .accessibilityIdentifier("smaller-start")
                }
            } else if unlocked, waiting.isEmpty {
                Section { Text("No archived videos of 100 MB or more to make smaller.").foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Make smaller")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(working || removing)
        .safeAreaInset(edge: .bottom) {
            if !waiting.isEmpty, !working {
                RemovalBar(count: waiting.count, bytes: waitingBytes, fullText: fullText, working: removing, message: message,
                           agreed: $agreed, delete: removeOriginals)
            }
        }
        .sheet(item: $result) { RescueResultView(result: $0, note: "Smaller copies stay in Photos. The full-size originals are in your archive; Get back brings them back.") }
        .proSheet($offer, pro: pro)
        .onAppear(perform: load)
        .onDisappear { task?.cancel() }
    }

    private var fullText: String {
        "I authorize TidyAway to delete \(waiting.count.formatted()) original videos from Apple Photos. A smaller copy of each stays in Photos, and the full-size original stays in your archive. If iCloud Photos is on, the originals will also be deleted from iCloud Photos and synced devices. Apple normally keeps deleted items in Recently Deleted for up to 30 days unless they're permanently deleted sooner."
    }

    private func toggle(_ id: String) {
        if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
    }

    private func load() {
        let archived = Set(((try? InventoryStore.openDefault().archived()) ?? []).compactMap(\.photoID))
        // Forget originals that are gone; the rest wait for removal.
        let present = Set(videos.map(\.id))
        ShrunkVideos.keep(only: present)
        let shrunk = ShrunkVideos.all()
        let found = ShrinkCandidates.pick(videos: videos, archivedPhotoIDs: archived, shrunk: shrunk)
        ready = found.ready
        notArchived = found.notArchived
        waiting = videos.filter { shrunk[$0.id] != nil && !$0.keptForGood }
        picked = picked.intersection(Set(ready.map(\.id)))
    }

    private func start() {
        let chosen = ready.filter { picked.contains($0.id) }
        guard !chosen.isEmpty, unlocked else { return }
        working = true
        done = 0
        total = chosen.count
        notes = []
        try? InventoryStore.openDefault().log("Started making \(chosen.count) archived video(s) smaller. Originals are untouched until removed separately.")
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task {
            defer { UIApplication.shared.isIdleTimerDisabled = false }
            var made = 0, left = 0
            for video in chosen {
                if Task.isCancelled { break }
                do {
                    let small = try await VideoShrinker.shrink(video.id)
                    ShrunkVideos.add(original: video.id, smaller: small.smallerID)
                    smallerBytes[video.id] = small.bytes
                    made += 1
                } catch is CancellationError {
                    break
                } catch {
                    left += 1
                    notes.append("\(video.filename): \(error.localizedDescription)")
                }
                done += 1
            }
            try? InventoryStore.openDefault().log("Made \(made) video(s) smaller; \(left) left as they were.")
            working = false
            picked = []
            load()
        }
    }

    private func removeOriginals() {
        let ids = waiting.map(\.id)
        guard agreed, !removing, !ids.isEmpty else { return }
        removing = true
        message = nil
        Task {
            let outcome = await model.removeItems(ids, bytes: waitingBytes, from: "videos made smaller")
            removing = false
            agreed = false
            switch outcome {
            case let .removed(count, bytes):
                result = RemovedResult(count: count, bytes: bytes)
                ShrunkVideos.keep(only: Set(videos.map(\.id)).subtracting(ids))
                waiting = []
            case .cancelled: message = "Cancelled. Nothing was removed."
            case .sample: message = "Sample data. Nothing was removed."
            case .blocked(let reason): message = reason
            }
        }
    }
}
