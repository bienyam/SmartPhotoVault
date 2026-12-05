import SwiftUI

// The 1.0.3 Free up (decisions D2 to D4 in mockups/1.0.3/navigation-mockup.html, waiting for Ben's yes):
// one pinned number with the storage bar, six picture tiles with name, count and size, one docked
// "Start with" button, the Analysis page, and "Next" on the result screen.

/// D3: exact duplicates arrive ticked. Every extra copy of an exact, byte-for-byte group is ticked
/// when Duplicates opens; one copy of each always stays and favorites are never ticked (both are
/// left out of `DuplicateRemovalPlan`). Anything can be unticked. Everything else stays unticked.
/// Set to false if Ben says no to D3: the screen then shows "Select all" as before.
enum DuplicatePreselect {
    static let enabled = true
}

/// How many photos a cleared amount makes room for. About 3 MB a photo on a recent iPhone.
enum RoomFor {
    static let bytesPerPhoto: Int64 = 3_000_000

    static func photos(_ bytes: Int64) -> Int { Int(max(0, bytes) / bytesPerPhoto) }
}

/// The six groups on Free up, in the order the tiles show them.
enum FreeUpGroup: String, CaseIterable, Identifiable, Hashable {
    case duplicates, lookAlikes, screenshots, videos, livePhotos, moreTypes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .duplicates: "Duplicates"
        case .lookAlikes: "Look-alikes"
        case .screenshots: "Screenshots"
        case .videos: "Large videos"
        case .livePhotos: "Live Photos"
        case .moreTypes: "More types"
        }
    }

    /// The tile's accessibility identifier. The four groups that were rows keep their row names.
    var rowID: String {
        switch self {
        case .duplicates: "row-duplicates"
        case .lookAlikes: "row-lookalikes"
        case .screenshots: "row-screenshots"
        case .videos: "row-videos"
        case .livePhotos: "row-live"
        case .moreTypes: "row-more"
        }
    }

    /// A word on the tile, kept from the row it was: Large videos are best copied first.
    var chip: String? { self == .videos ? "Copy first" : nil }

    var symbol: String {
        switch self {
        case .duplicates: "square.on.square"
        case .lookAlikes: "star.square.on.square"
        case .screenshots: "camera.viewfinder"
        case .videos: "video"
        case .livePhotos: "livephoto"
        case .moreTypes: "square.grid.2x2"
        }
    }
}

/// One tile: what the group holds and what clearing it would give back on this iPhone.
struct FreeUpTileInfo: Identifiable, Equatable {
    let group: FreeUpGroup
    let count: Int
    /// "27 copies", "840", "Blurry, receipts…"
    let countText: String
    /// Phone space only.
    let bytes: Int64
    let sizeText: String
    /// Up to three photos from the group.
    let coverIDs: [String]
    /// A Pro group someone can't open yet: the tile shows the PRO badge and opens the half sheet.
    var locked = false

    var id: String { group.rawValue }
    var hasSomething: Bool { count > 0 }

    /// "Duplicates · 2.1 GB", for the docked button and Next.
    var short: String { "\(group.title) · \(bytes > 0 ? bytes.fileSize : sizeText)" }

    /// Every tile from one scan. Look-alike sets come from on-device recognition and may be empty
    /// while it runs.
    static func make(rescue: RescueSummary, sets: [KeepSet], lookAlikesLocked: Bool) -> [FreeUpTileInfo] {
        func noun(_ number: Int, _ one: String, _ many: String) -> String {
            "\(number.formatted()) \(number == 1 ? one : many)"
        }
        func size(_ local: Int64, _ iCloud: Int64, _ count: Int) -> String {
            if count == 0 { return "None" }
            return local > 0 ? local.fileSize : (iCloud > 0 ? "\(iCloud.fileSize) in iCloud" : "Size unknown")
        }
        var tiles: [FreeUpTileInfo] = []

        let copies = rescue.duplicateCopies
        let kept = rescue.duplicatePlans.map(\.keepID)
        tiles.append(FreeUpTileInfo(group: .duplicates, count: copies,
                                    countText: copies == 0 ? "None found" : noun(copies, "copy", "copies"),
                                    bytes: rescue.duplicateBytes,
                                    sizeText: copies == 0 ? "None" : rescue.duplicateBytes.fileSize,
                                    coverIDs: Array(kept.prefix(3))))

        let extras = sets.flatMap(\.extras).filter { !$0.keptForGood }
        let extraBytes = extras.reduce(Int64(0)) { $0 + $1.localBytes }
        tiles.append(FreeUpTileInfo(group: .lookAlikes, count: extras.count,
                                    countText: extras.isEmpty ? "None yet" : noun(extras.count, "photo", "photos"),
                                    bytes: extraBytes,
                                    sizeText: extras.isEmpty ? "None" : extraBytes.fileSize,
                                    coverIDs: Array(sets.prefix(3).map(\.keep.id)),
                                    locked: lookAlikesLocked))

        let shots = rescue.screenshots
        tiles.append(FreeUpTileInfo(group: .screenshots, count: shots.items.count,
                                    countText: shots.items.isEmpty ? "None found" : shots.items.count.formatted(),
                                    bytes: shots.localBytes,
                                    sizeText: size(shots.localBytes, shots.iCloudBytes, shots.items.count),
                                    coverIDs: Array(shots.items.prefix(3).map(\.id))))

        tiles.append(FreeUpTileInfo(group: .videos, count: rescue.videos.count,
                                    countText: rescue.videos.isEmpty ? "None found" : rescue.videos.count.formatted(),
                                    bytes: rescue.videoBytes,
                                    sizeText: size(rescue.videoBytes, rescue.videoICloudBytes, rescue.videos.count),
                                    coverIDs: Array(rescue.videos.prefix(3).map(\.id))))

        let live = rescue.otherTypes.first { $0.category == .livePhotos }
        let liveItems = live?.items ?? []
        tiles.append(FreeUpTileInfo(group: .livePhotos, count: liveItems.count,
                                    countText: liveItems.isEmpty ? "None found" : liveItems.count.formatted(),
                                    bytes: live?.localBytes ?? 0,
                                    sizeText: size(live?.localBytes ?? 0, live?.iCloudBytes ?? 0, liveItems.count),
                                    coverIDs: Array(liveItems.prefix(3).map(\.id))))

        let others = rescue.otherTypes.filter { $0.category != .livePhotos && !$0.items.isEmpty }
        let otherBytes = others.filter { $0.category.allowsRemoval }.reduce(Int64(0)) { $0 + $1.localBytes }
        let otherCount = others.reduce(0) { $0 + $1.items.count }
        let names = others.prefix(2).map(\.category.title).joined(separator: ", ")
        tiles.append(FreeUpTileInfo(group: .moreTypes, count: otherCount,
                                    countText: others.isEmpty ? "None found" : (others.count > 2 ? "\(names)…" : names),
                                    bytes: otherBytes,
                                    sizeText: others.isEmpty ? "None" : otherBytes.fileSize,
                                    coverIDs: Array(others.compactMap { $0.items.first?.id }.prefix(3))))
        return tiles
    }

    /// The group "Start with" opens: the first tile, safest first, that has something to clear and
    /// can be opened.
    static func start(_ tiles: [FreeUpTileInfo]) -> FreeUpTileInfo? {
        tiles.first { $0.hasSomething && $0.bytes > 0 && !$0.locked }
    }

    /// D4: the group after this one, for "Next" on the result screen.
    static func next(after group: FreeUpGroup, in tiles: [FreeUpTileInfo]) -> FreeUpTileInfo? {
        guard let index = tiles.firstIndex(where: { $0.group == group }) else { return nil }
        return tiles[(index + 1)...].first { $0.hasSomething && $0.bytes > 0 && !$0.locked }
    }
}

/// Free up's navigation, shared with the result screen so "Next" can open the next group.
@MainActor
final class FreeUpRouter: ObservableObject {
    static let shared = FreeUpRouter()

    @Published var path: [FreeUpGroup] = []
    /// The tiles as Free up last worked them out.
    @Published var tiles: [FreeUpTileInfo] = []

    func next(after group: FreeUpGroup) -> FreeUpTileInfo? { FreeUpTileInfo.next(after: group, in: tiles) }

    /// Opens a group screen straight from Free up, in place of whatever group is showing.
    func open(_ group: FreeUpGroup) { path = [group] }
}

/// What Free up says can be cleared, for the slim bar pinned on the group screens.
private struct FreeUpClearableKey: EnvironmentKey {
    static let defaultValue: Int64? = nil
}

extension EnvironmentValues {
    var freeUpClearable: Int64? {
        get { self[FreeUpClearableKey.self] }
        set { self[FreeUpClearableKey.self] = newValue }
    }
}

extension View {
    /// The slim "You can clear X" bar at the top of a group screen opened from Free up. Nothing elsewhere.
    func pinnedClearTotal() -> some View {
        safeAreaInset(edge: .top, spacing: 0) { PinnedClearBar() }
    }
}

/// The pinned number on a group screen, so it never leaves the top.
struct PinnedClearBar: View {
    @Environment(\.freeUpClearable) private var clearable

    var body: some View {
        if let clearable {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("You can clear").font(.footnote).foregroundStyle(Brand.muted)
                Spacer(minLength: 8)
                Text(clearable.fileSize).font(.subheadline.weight(.heavy)).monospacedDigit().foregroundStyle(Brand.ink)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(.ultraThinMaterial)
            .overlay(alignment: .bottom) { Rectangle().fill(Brand.hairline).frame(height: 1) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("You can clear about \(clearable.fileSize), an estimate")
            .accessibilityIdentifier("pinned-clear")
        }
    }
}

// MARK: - The pinned card

/// The top of Free up: "You can clear X · room for about N photos", the storage bar, the grade badge
/// (opens the score sheet) and the Analysis button.
struct ClearHeroCard: View {
    let storage: DeviceStorage
    let photos: Int64?
    /// Nil before the first check.
    let clearable: Int64?
    let scanning: Bool
    let showScore: () -> Void
    let openAnalysis: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var score: StorageScore { StorageScore(free: storage.available, total: storage.total) }
    private var split: StorageSplit { StorageSplit(storage: storage, photos: photos) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(scanning ? "Found so far" : "Clutter found")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Brand.muted)
                        InfoDot(text: "Found on this \(Device.name). Nothing goes until you OK it and Apple confirms.")
                    }
                    if let clearable {
                        Text(clearable.fileSize)
                            .font(.system(.largeTitle, design: .rounded).weight(.heavy))
                            .monospacedDigit()
                            .foregroundStyle(Brand.ink)
                            .contentTransition(.numericText())
                            .lineLimit(1).minimumScaleFactor(0.6)
                            .accessibilityLabel("About \(clearable.fileSize) you could clear, an estimate")
                            .accessibilityIdentifier("hero-bytes")
                        Text("That's ~\(RoomFor.photos(clearable).formatted()) new photos.")
                            .font(.footnote).foregroundStyle(Brand.muted)
                            .accessibilityIdentifier("hero-room")
                    } else {
                        Text("Check your photos to see")
                            .font(.title3.weight(.heavy)).foregroundStyle(Brand.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 8) {
                    Button(action: showScore) {
                        BandChip(band: score.band)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Storage Score \(score.value) of 100, band \(score.band.rawValue), \(score.band.name). How the Storage Score works")
                    .accessibilityIdentifier("score-info")
                    Button(action: openAnalysis) {
                        Label("Analysis", systemImage: "chart.bar.xaxis")
                            .font(.footnote.weight(.bold))
                            .padding(.horizontal, 10)
                            .frame(minHeight: 32)
                            .foregroundStyle(ArchiveStyle.link)
                            .background(Brand.surface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("open-analysis")
                }
            }
            StorageBar(split: split, photosKnown: photos != nil)
            legend
        }
        .homeCard(padding: 14)
    }

    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { legendItems }
            VStack(alignment: .leading, spacing: 4) { legendItems }
        }
        .font(.caption)
        .foregroundStyle(Brand.muted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(storage.used.fileSize) of \(storage.total.fileSize) used, \(split.free.fileSize) free")
    }

    @ViewBuilder
    private var legendItems: some View {
        if photos != nil { dot(Brand.storagePhotos, "Photos") }
        dot(Brand.storageRest, photos != nil ? "Everything else" : "Used")
        dot(Brand.storageFree, "Free \(split.free.fileSize)", hollow: true)
    }

    private func dot(_ color: Color, _ title: String, hollow: Bool = false) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
                .overlay { if hollow { Circle().stroke(Brand.storageFreeEdge, lineWidth: 1) } }
            Text(title).lineLimit(1)
        }
    }
}

// MARK: - Tiles

/// One group as a picture tile: up to three photos, the name, the count and the size.
struct FreeUpTile: View {
    let tile: FreeUpTileInfo
    @Environment(\.proTrial) private var trial

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            covers
            HStack(spacing: 6) {
                Text(tile.group.title).font(.headline).foregroundStyle(Brand.ink)
                    .lineLimit(1).minimumScaleFactor(0.8)
                if tile.locked { ProBadge() }
                if let chip = tile.group.chip, !tile.locked {
                    ChipLabel(text: chip, back: Brand.moveTile, color: Brand.primary)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(tile.countText).font(.footnote).foregroundStyle(Brand.muted)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Text(tile.sizeText).font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(Brand.ink)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Brand.cardEdge, lineWidth: 1))
        // A Pro tile someone can try for free: "7 DAYS FREE" on its pictures and a short pulse (dev round item 8).
        .overlay(alignment: .topLeading) {
            if tile.locked, let trial { ProTrialTagLabel(text: trial.tag).padding(14) }
        }
        .proPulse(cornerRadius: 18, active: tile.locked && trial != nil, repeats: 3)
        .opacity(tile.hasSomething ? 1 : 0.7)
        .contentShape(Rectangle())
    }

    private var covers: some View {
        HStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { index in
                ZStack {
                    Brand.surface
                    if index < tile.coverIDs.count {
                        AssetCover(assetID: tile.coverIDs[index], side: 200)
                    } else if index == 0 {
                        Image(systemName: tile.group.symbol)
                            .font(.title3)
                            .foregroundStyle(Brand.primary)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Analysis

/// What sits behind the pinned number: the score, what can be cleared by group, and what is already
/// archived. Read-only: nothing here deletes or copies.
struct FreeUpAnalysisView: View {
    let storage: DeviceStorage?
    let photos: Int64?
    let tiles: [FreeUpTileInfo]
    let clearable: Int64?
    let isDemo: Bool
    var photosBytes: Int64 = 0
    @State private var archived: (count: Int, bytes: Int64)?
    @State private var showScoreInfo = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let storage { scoreCard(storage) }
                clearCard
                archivedCard
                if let storage {
                    NavigationLink {
                        WhatsUsingView(storage: storage, photosBytes: photosBytes, isDemo: isDemo)
                    } label: {
                        HStack {
                            Text(mostlyNotPhotos(storage) ? "Most of your space isn't photos. See what's using it"
                                                          : "See what's using your \(Device.name)")
                                .font(.subheadline.weight(.bold))
                                .multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.bold())
                        }
                        .foregroundStyle(ArchiveStyle.link)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("analysis-whats-using")
                }
                Text("Sizes are estimates for this \(Device.name). Space comes back once Recently Deleted is emptied.")
                    .font(.footnote).foregroundStyle(Brand.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 520)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .background(HomeBackdrop())
        .navigationTitle("Analysis")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showScoreInfo) {
            if let storage { ScoreInfoSheet(storage: storage, photos: photos) }
        }
        .task { await loadArchived() }
    }

    private func mostlyNotPhotos(_ storage: DeviceStorage) -> Bool {
        !isDemo && storage.used > 0 && Double(min(photosBytes, storage.used)) / Double(storage.used) < 0.4
    }

    private func scoreCard(_ storage: DeviceStorage) -> some View {
        let score = StorageScore(free: storage.available, total: storage.total)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                ScoreRing(score: score, size: 84)
                VStack(alignment: .leading, spacing: 6) {
                    (Text(storage.used.fileSize).font(.title2.weight(.heavy)).foregroundColor(Brand.ink)
                        + Text(" of \(storage.total.fileSize) used").font(.subheadline).foregroundColor(Brand.muted))
                        .accessibilityIdentifier("storage-used")
                    HStack(spacing: 8) {
                        BandChip(band: score.band)
                        Text(score.band.name).font(.headline).foregroundStyle(Brand.ink)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Band \(score.band.rawValue), \(score.band.name)")
                    .accessibilityIdentifier("storage-band")
                }
            }
            Text(outlook(storage))
                .font(.subheadline).foregroundStyle(Brand.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("analysis-outlook")
            Button("How the Storage Score works") { showScoreInfo = true }
                .font(.subheadline.weight(.bold))
                .tint(ArchiveStyle.link)
                .frame(minHeight: 44)
                .accessibilityIdentifier("analysis-score-info")
        }
        .homeCard()
    }

    /// "21 GB free of 128 GB. Clearing about 14.2 GB, then emptying Recently Deleted, would make it A."
    private func outlook(_ storage: DeviceStorage) -> String {
        let now = "\(storage.available.fileSize) free of \(storage.total.fileSize)."
        guard let clearable, clearable > 0 else { return now }
        let after = StorageScore(free: min(storage.total, storage.available + clearable), total: storage.total)
        return "\(now) Clearing about \(clearable.fileSize), then emptying Recently Deleted, would make it \(after.band.rawValue) (\(after.band.name))."
    }

    private var clearCard: some View {
        let biggest = max(1, tiles.map(\.bytes).max() ?? 1)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("What you can clear").font(.headline).foregroundStyle(Brand.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if let clearable {
                    Text(clearable.fileSize).font(.headline).monospacedDigit().foregroundStyle(Brand.ink)
                }
            }
            if tiles.isEmpty {
                Text("Check your photos to see what can be cleared.")
                    .font(.subheadline).foregroundStyle(Brand.muted)
            }
            ForEach(tiles) { tile in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(tile.group.title).font(.subheadline.weight(.semibold)).foregroundStyle(Brand.ink)
                        if tile.locked { ProBadge() }
                        Spacer()
                        Text(tile.hasSomething ? tile.sizeText : "None").font(.subheadline.weight(.bold)).monospacedDigit()
                            .foregroundStyle(Brand.ink)
                    }
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Brand.track)
                            Capsule().fill(Brand.primary)
                                .frame(width: tile.bytes > 0 ? max(6, proxy.size.width * CGFloat(Double(tile.bytes) / Double(biggest))) : 0)
                        }
                    }
                    .frame(height: 8)
                    Text(tile.countText).font(.caption).foregroundStyle(Brand.muted)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(tile.group.title): \(tile.hasSomething ? tile.sizeText : "none"), \(tile.countText)")
                .accessibilityIdentifier("analysis-\(tile.group.rawValue)")
            }
        }
        .homeCard()
    }

    private var archivedCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Archived so far").font(.headline).foregroundStyle(Brand.ink)
                .accessibilityAddTraits(.isHeader)
            if let archived {
                Text(archived.count == 0
                     ? "Nothing archived yet. Archive copies photos to your own drive or cloud, checked file by file."
                     : "\(archived.count.formatted()) \(archived.count == 1 ? "file" : "files") · \(archived.bytes.fileSize), each with a checked copy.")
                    .font(.subheadline).foregroundStyle(Brand.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("analysis-archived")
            } else {
                ProgressView().accessibilityLabel("Reading the archive list")
            }
        }
        .homeCard()
    }

    private func loadArchived() async {
        guard !isDemo else {
            archived = (0, 0)
            return
        }
        let records = await Task.detached(priority: .utility) { (try? InventoryStore.openDefault().archived()) ?? [] }.value
        archived = (records.count, records.reduce(Int64(0)) { $0 + $1.bytes })
    }
}

// MARK: - The slim row

/// One small link in the slim row under the tiles.
struct SlimLink: View {
    let title: String
    let symbol: String

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.footnote.weight(.bold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(ArchiveStyle.link)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Brand.cardEdge, lineWidth: 1))
            .contentShape(Rectangle())
    }
}
