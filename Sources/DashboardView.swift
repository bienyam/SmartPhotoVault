import SwiftUI
import Photos

/// The launch tab (1.0.3 layout, D2): the pinned "You can clear" card with the storage bar, the grade
/// badge and Analysis; six picture tiles with name, count and size; Smart clean; one slim row with
/// everything else; and one docked "Start with" button. Pull down to check again.
struct FreeUpView: View {
    @ObservedObject var model: DashboardModel
    /// The gear in the header opens the More tab, where the settings live.
    var openMore: () -> Void = {}
    @EnvironmentObject private var pro: ProStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.proTrial) private var proTrial
    @State private var storage = DeviceStorage.current()
    @State private var showRecentlyDeleted = false
    @State private var showScoreInfo = false
    @State private var showAnalysis = false
    @ObservedObject private var insights = InsightModel.shared
    @ObservedObject private var sorter = ScreenshotSorter.shared
    @ObservedObject private var router = FreeUpRouter.shared
    /// Smart groups from on-device recognition, remade as results come in.
    @State private var smart: [CleanupGroup] = []
    /// Smart Pro: photos already archived, and look-alike sets for Best shots.
    @State private var archived: [ArchivedPlace] = []
    @State private var sets: [KeepSet] = []
    @State private var totals: TidyTotals?
    @State private var offer: ProOffer?
    @AppStorage("grandfather.noteSeen") private var earlyNoteSeen = false

    /// The card stays pinned at the top, except at accessibility text sizes, where it would cover
    /// most of the screen: there it scrolls with the page.
    private var pinsHero: Bool { !typeSize.isAccessibilitySize }

    /// What the pinned number shows: found so far during a check, then what can be cleared, each item once.
    private var clearable: Int64? {
        guard let rescue = model.rescue else { return nil }
        return model.isScanning ? rescue.upToBytes : (totals?.total ?? rescue.upToBytes)
    }

    var body: some View {
        NavigationStack(path: $router.path) {
            ZStack {
                // Stays put: only the cards move, passing under the frosted header.
                HomeBackdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // App Store pictures are made from sample data and leave this label off.
                        if model.isDemo, !LaunchFlags.has("--store-pictures") {
                            Label("Sample photos, not yours", systemImage: "testtube.2")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Brand.ink)
                        }
                        if !pinsHero { hero }
                        if model.isScanning {
                            scanning
                        } else if model.rescue == nil {
                            start
                        }
                        problems
                        if let rescue = model.rescue {
                            tileGrid
                            smartCleanRow(rescue)
                            if pro.grandfathered && !pro.unlocked && !earlyNoteSeen {
                                EarlySupporterNote { earlyNoteSeen = true }
                            }
                        }
                        slimRow
                        notes
                        promise
                    }
                    .frame(maxWidth: 520)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                }
                // Pull down to check again: the same as "Check again" in the slim row.
                .refreshable {
                    await MainActor.run {
                        if !model.isScanning, !model.isDemo, model.rescue != nil { model.startDuplicateScan() }
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if pinsHero {
                    hero
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("pinned-hero")
                        .frame(maxWidth: 520)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(Brand.backdrop)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { fittedDock }
            .navigationTitle("TidyAway")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: FreeUpGroup.self) { group in
                groupScreen(group)
            }
            .navigationDestination(isPresented: $showAnalysis) {
                FreeUpAnalysisView(storage: storage, photos: measuredPhotos, tiles: router.tiles,
                                   clearable: model.isScanning ? nil : clearable, isDemo: model.isDemo,
                                   photosBytes: model.rescue?.libraryLocalBytes ?? 0)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 8) {
                        BrandMark(size: 30)
                        Text("TidyAway").font(.title3.weight(.heavy)).foregroundStyle(Brand.ink)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("TidyAway")
                    .accessibilityAddTraits(.isHeader)
                }
                // The brand on the left is the title; the bar keeps its name for VoiceOver and tests.
                ToolbarItem(placement: .principal) {
                    Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: openMore) {
                        Image(systemName: "gearshape")
                    }
                    .tint(Brand.ink)
                    .accessibilityLabel("Settings and more")
                    .accessibilityIdentifier("home-settings")
                }
            }
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .sheet(isPresented: $showRecentlyDeleted, onDismiss: { storage = DeviceStorage.current() }) {
                RecentlyDeletedGuide()
            }
            .sheet(isPresented: $showScoreInfo) {
                if let storage { ScoreInfoSheet(storage: storage, photos: measuredPhotos) }
            }
            .proSheet($offer, pro: pro)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { storage = DeviceStorage.current() }
            }
            .onAppear { storage = DeviceStorage.current() }
            .onChange(of: tileKey, initial: true) { remakeTiles() }
            .task(id: "\(insights.revision)-\(model.rescue?.snapshot.assets.count ?? 0)-\(model.isScanning)") { await remakeSmart() }
            .task(id: model.rescue?.snapshot.date) { await loadSmartPro() }
            .onChange(of: insights.revision) { Task { await makeSets() } }
            .onChange(of: pro.unlocked) { _, unlocked in
                if unlocked, let rescue = model.rescue { sorter.start(rescue.screenshots.items.map(\.id)) }
            }
        }
        // The group screens show the same number in a slim bar at the top.
        .environment(\.freeUpClearable, model.isScanning ? nil : clearable)
    }

    // MARK: - The pinned card

    @ViewBuilder
    private var hero: some View {
        if let storage {
            ClearHeroCard(storage: storage, photos: measuredPhotos, clearable: clearable, scanning: model.isScanning,
                          showScore: { showScoreInfo = true }, openAnalysis: { showAnalysis = true })
        }
    }

    /// Photos and videos on this iPhone from the last check. Sample data has no real sizes; the
    /// App Store pictures use a stand-in share so the card looks as it does on a real library.
    private var measuredPhotos: Int64? {
        guard let rescue = model.rescue, let storage else { return nil }
        if model.isDemo {
            return LaunchFlags.has("--store-pictures") ? Int64(Double(storage.used) * 0.43) : nil
        }
        return min(rescue.libraryLocalBytes, storage.used)
    }

    // MARK: - Before and during a check

    private var start: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Storage full? Get your camera back.")
                .font(.title2.bold())
                .foregroundStyle(Brand.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 2) {
                Text("Nothing is removed until you approve it.")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(ArchiveStyle.safeText)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(ArchiveStyle.safeBack, in: Capsule())
                InfoButton(title: "How it works",
                           text: "TidyAway looks through the photos and videos on this \(Device.name) and lists the biggest things you could remove. It reads them on your \(Device.name) and sends nothing anywhere. You choose what goes, sign off, and Apple asks you to confirm.")
            }
        }
        .homeCard()
    }

    private var scanning: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Looking through your photos").font(.title3.bold()).foregroundStyle(Brand.ink)
                .accessibilityAddTraits(.isHeader)
            ProgressView(value: model.total > 0 ? Double(model.completed) / Double(model.total) : 0)
                .tint(Brand.primary)
                .accessibilityLabel("\(model.completed.formatted()) of \(model.total.formatted()) checked")
            if model.total > 0 {
                Text("Looking through \(model.completed.formatted()) of \(model.total.formatted())")
                    .font(.subheadline).monospacedDigit().foregroundStyle(Brand.muted)
            }
            Text("Biggest first. Start anytime.")
                .font(.footnote).foregroundStyle(Brand.muted)
                .fixedSize(horizontal: false, vertical: true)
            Button("Stop", role: .cancel) { model.cancel() }
                .buttonStyle(ArchiveOutlineStyle())
        }
        .homeCard()
    }

    @ViewBuilder
    private var problems: some View {
        if let error = model.errorMessage {
            Text(error).font(.subheadline).foregroundStyle(Brand.caution)
        }
        if model.authorization == .denied || model.authorization == .restricted {
            VStack(alignment: .leading, spacing: 8) {
                ShortLine(text: "Photos access is off.", info: "TidyAway needs access to your photos to find space.", font: .body, color: Brand.ink)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: - Tiles

    /// Changes whenever the tiles could: a new check, a deletion, new look-alike sets, or Pro.
    private var tileKey: String {
        let date = model.rescue?.snapshot.date.timeIntervalSince1970 ?? 0
        return "\(date)-\(model.rescue?.snapshot.assets.count ?? -1)-\(sets.count)-\(pro.allows(.smartPro))-\(model.isScanning)"
    }

    private func remakeTiles() {
        guard let rescue = model.rescue else {
            router.tiles = []
            return
        }
        router.tiles = FreeUpTileInfo.make(rescue: rescue, sets: sets, lookAlikesLocked: !pro.allows(.smartPro))
    }

    /// Two tiles a row (one at accessibility text sizes). Not lazy: six tiles are always all there.
    private var tileGrid: some View {
        let tiles = router.tiles
        let perRow = typeSize.isAccessibilitySize ? 1 : 2
        return VStack(spacing: 12) {
            ForEach(Array(stride(from: 0, to: tiles.count, by: perRow)), id: \.self) { start in
                HStack(alignment: .top, spacing: 12) {
                    ForEach(tiles[start..<min(start + perRow, tiles.count)]) { tile in
                        tileButton(tile)
                    }
                    if perRow == 2 && start + 1 >= tiles.count {
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private func spoken(_ tile: FreeUpTileInfo) -> String {
        let trialTag = tile.locked ? proTrial.map { ", \($0.tag)" } ?? "" : ""
        return "\(tile.group.title)\(tile.locked ? ", Pro" : "")\(trialTag). \(tile.countText), \(tile.sizeText)"
    }

    /// A tile opens its group. A Pro tile someone can't open yet shows what it is on a half sheet instead.
    @ViewBuilder
    private func tileButton(_ tile: FreeUpTileInfo) -> some View {
        if tile.locked {
            Button {
                let found = tile.hasSomething
                    ? "Found on this \(Device.name): \(tile.countText), about \(tile.sizeText). You still approve every one."
                    : nil
                offer = ProOffer(id: tile.group.rowID, title: tile.group.title, what: Self.lookAlikesWhat,
                                 found: found, symbol: tile.group.symbol)
            } label: {
                FreeUpTile(tile: tile)
            }
            .buttonStyle(PressableStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken(tile))
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Available in TidyAway Pro")
            .accessibilityIdentifier(tile.group.rowID)
        } else {
            NavigationLink(value: tile.group) {
                FreeUpTile(tile: tile)
            }
            .buttonStyle(PressableStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken(tile))
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier(tile.group.rowID)
        }
    }

    static let lookAlikesWhat = "picks the photo to keep in each set of look-alike shots and says why: the sharpest, eyes open, the clearest faces. You only decide what goes."

    /// The screen each tile opens. Every list keeps its sign-off and Apple's confirmation.
    @ViewBuilder
    private func groupScreen(_ group: FreeUpGroup) -> some View {
        if let rescue = model.rescue {
            switch group {
            case .duplicates: DuplicatesListView(model: model, offersNext: true)
            case .lookAlikes: BestShotsView(model: model, sets: sets).pinnedClearTotal()
            case .screenshots: screenshotsList(rescue)
            case .videos: videosList(rescue)
            case .livePhotos: liveList(rescue)
            case .moreTypes: MoreTypesView(types: rescue.otherTypes, model: model)
            }
        } else {
            Text("Nothing here right now.").foregroundStyle(.secondary)
        }
    }

    // MARK: - Smart clean (the smart picks and the old shelves)

    /// One row under the tiles: the smart groups that used to sit on the Worth a look and Safe to
    /// clear shelves, the suggestion, Best shots, Screenshots, read, and Already archived.
    private func smartCleanRow(_ rescue: RescueSummary) -> some View {
        let groups = rows(rescue).filter { $0.kind != .type }
        let bytes = totals?.shelves[TidyRow.Shelf.look.rawValue] ?? groups.reduce(Int64(0)) { $0 + $1.bytes }
        let row = TidyRow(id: "smart-clean", shelf: .look, kind: .pro, title: "Smart clean",
                          detail: insights.running ? "Growing as TidyAway looks: \(insights.done.formatted()) of \(insights.total.formatted())"
                                                   : "We pick. You nod.",
                          size: bytes > 0 ? bytes.fileSize : "", count: "\(groups.count) \(groups.count == 1 ? "group" : "groups")",
                          symbol: "sparkles", bytes: bytes,
                          info: insights.running ? nil : "Smart picks, best shots and more, each with the reason it was picked.")
        return NavigationLink { smartCleanPage(rescue) } label: {
            TidyRowLabel(row: row, locked: !pro.allows(.smartPicks),
                         yours: pro.grandfathered && !pro.unlocked)
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("smart-clean")
        .padding(.horizontal, 16)
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Brand.cardEdge, lineWidth: 1))
    }

    /// The smart rows, on the shelves they had, with the same PRO badges and half sheet.
    private func smartCleanPage(_ rescue: RescueSummary) -> some View {
        let shown = rows(rescue).filter { $0.kind != .type }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if pro.allows(.smartPicks), let pick = CleanupGrouper.suggestion(from: smart) {
                    NavigationLink { smartList(pick) } label: {
                        TidyRowLabel(row: TidyRow(id: "smart-suggested", shelf: .safe, kind: .smart, title: "Suggested for you",
                                                  detail: pick.why, size: pick.bytes.fileSize,
                                                  count: "\(pick.items.count.formatted()) \(pick.items.count == 1 ? "item" : "items")",
                                                  symbol: "wand.and.stars", bytes: pick.bytes),
                                     locked: false)
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("smart-suggested")
                    .homeCard(padding: 12)
                }
                ForEach(TidyRow.Shelf.allCases) { shelf in
                    let list = shown.filter { $0.shelf == shelf }
                    if !list.isEmpty {
                        VStack(spacing: 0) {
                            ShelfHeader(shelf: shelf, total: list.reduce(Int64(0)) { $0 + $1.bytes })
                            if shelf == .look {
                                Rectangle().fill(Brand.hairline).frame(height: 1)
                                VStack(spacing: 10) {
                                    ForEach(list) { row in rowButton(row, rescue) }
                                }
                                .padding(.vertical, 12)
                            } else {
                                ForEach(list) { row in
                                    Rectangle().fill(Brand.hairline).frame(height: 1)
                                    rowButton(row, rescue)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Brand.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Brand.cardEdge, lineWidth: 1))
                    }
                }
                if shown.isEmpty && !insights.running {
                    ShortLine(text: "No smart groups yet.", info: "They appear as TidyAway looks through your photos.", font: .subheadline)
                }
                if insights.running {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Label("Sorting: \(insights.done.formatted()) of \(insights.total.formatted())", systemImage: "sparkles")
                        InfoDot(text: "Smart groups grow as TidyAway looks through your photos: \(insights.done.formatted()) of \(insights.total.formatted()). On this \(Device.name) only.")
                    }
                    .font(.footnote).foregroundStyle(Brand.muted)
                }
            }
            .frame(maxWidth: 520)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .background(HomeBackdrop())
        .navigationTitle("Smart clean")
        .navigationBarTitleDisplayMode(.inline)
        .pinnedClearTotal()
    }

    /// The person's own numbers for the Pro sheet: "Found on this iPhone: 1,286 items, about 3.4 GB."
    private func found(_ row: TidyRow) -> String? {
        var parts: [String] = []
        if row.id == "smart-screenshots" {
            parts.append("\(row.size) \(row.count)")
        } else {
            if !row.count.isEmpty { parts.append(row.count) }
            if row.bytes > 0 { parts.append("about \(row.size)") }
        }
        guard !parts.isEmpty else { return nil }
        return "Found on this \(Device.name): \(parts.joined(separator: ", ")). You still approve every one."
    }

    private func locked(_ row: TidyRow) -> Bool {
        guard let feature = row.feature else { return false }
        return !pro.allows(feature)
    }

    /// A row opens its list. A Pro row someone can't open yet shows what it is on a half sheet instead.
    @ViewBuilder
    private func rowButton(_ row: TidyRow, _ rescue: RescueSummary) -> some View {
        if locked(row) {
            Button {
                offer = ProOffer(id: row.id, title: row.title, what: row.what, found: found(row), symbol: row.symbol)
            } label: {
                rowLabel(row, locked: true)
            }
            .buttonStyle(PressableStyle())
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Available in TidyAway Pro")
            .accessibilityIdentifier(row.id)
        } else {
            NavigationLink { destination(row, rescue) } label: {
                rowLabel(row, locked: false, yours: row.feature == .smartPicks && pro.grandfathered && !pro.unlocked)
            }
            .buttonStyle(PressableStyle())
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier(row.id)
        }
    }

    /// Worth a look groups are picture cards; the other shelves keep their plain rows.
    @ViewBuilder
    private func rowLabel(_ row: TidyRow, locked: Bool, yours: Bool = false) -> some View {
        if row.shelf == .look {
            TidyPhotoCard(row: row, locked: locked, yours: yours)
        } else {
            TidyRowLabel(row: row, locked: locked, yours: yours)
        }
    }

    @ViewBuilder
    private func destination(_ row: TidyRow, _ rescue: RescueSummary) -> some View {
        switch row.id {
        case "row-duplicates": DuplicatesListView(model: model)
        case "row-videos": videosList(rescue)
        case "row-screenshots": screenshotsList(rescue)
        case "row-more": MoreTypesView(types: rescue.otherTypes, model: model)
        case "smart-archived": ArchivedOnPhoneView(model: model, places: archived).pinnedClearTotal()
        case "smart-best": BestShotsView(model: model, sets: sets).pinnedClearTotal()
        case "smart-screenshots": ScreenshotGroupsView(model: model, items: rescue.screenshots.items).pinnedClearTotal()
        default:
            if let group = smart.first(where: { "smart-\($0.id)" == row.id }) {
                smartList(group)
            } else {
                Text("Nothing here right now.").foregroundStyle(.secondary)
            }
        }
    }

    /// Every group, once, on the shelf that says how safe it is to clear. The by-type rows are the
    /// tiles now; Smart clean lists the rest.
    private func rows(_ rescue: RescueSummary) -> [TidyRow] {
        var list: [TidyRow] = []
        let shots = rescue.screenshots

        // Safe to clear
        let archivedCount = Set(archived.flatMap(\.records).compactMap(\.photoID)).count
        if archivedCount > 0 {
            let bytes = archived.reduce(0) { $0 + $1.bytes }
            list.append(TidyRow(id: "smart-archived", shelf: .safe, kind: .pro, title: "Already archived",
                                detail: "A verified copy exists",
                                size: bytes.fileSize, count: "\(archivedCount.formatted()) \(archivedCount == 1 ? "item" : "items")",
                                symbol: "archivebox", bytes: bytes, feature: .smartPro,
                                what: "lists photos still on this \(Device.name) that already have a verified copy in your archive, so you can free them knowing the copy is checked again first."))
        }

        // Worth a look
        for group in smart {
            let number = group.items.count
            list.append(TidyRow(id: "smart-\(group.id)", shelf: .look, kind: .smart, title: group.title,
                                detail: group.why, size: group.bytes.fileSize,
                                count: "\(number.formatted()) \(number == 1 ? "item" : "items")",
                                symbol: group.symbol, bytes: group.items.reduce(0) { $0 + $1.localBytes },
                                feature: .smartPicks, what: ProGate.smartPickWhat(group.id), coverID: group.coverID))
        }
        if !sets.isEmpty {
            let extras = sets.flatMap(\.extras)
            let bytes = extras.reduce(0) { $0 + $1.localBytes }
            list.append(TidyRow(id: "smart-best", shelf: .look, kind: .pro, title: "Best shots",
                                detail: "Best shot marked, with the reason",
                                size: bytes > 0 ? bytes.fileSize : "\(sets.count.formatted())",
                                count: "\(sets.count.formatted()) look-alike \(sets.count == 1 ? "set" : "sets")",
                                symbol: "star.square.on.square", bytes: bytes, feature: .smartPro,
                                what: Self.lookAlikesWhat,
                                coverID: sets.first?.keep.id))
        }
        if !shots.items.isEmpty {
            list.append(TidyRow(id: "smart-screenshots", shelf: .look, kind: .pro, title: "Screenshots, read",
                                detail: sortedDetail(rescue), size: shots.items.count.formatted(), count: "screenshots",
                                symbol: "text.viewfinder", bytes: 0, feature: .smartPro,
                                what: "reads the words in your screenshots on this \(Device.name) and sorts them: login codes, expired tickets, receipts, chats and maps. The words are never kept or sent.",
                                coverID: shots.items.first?.id))
        }
        return list
    }

    private func sortedDetail(_ rescue: RescueSummary) -> String {
        let ids = rescue.screenshots.items.map(\.id)
        guard pro.allows(.smartPro) else { return "Sorted by what they say" }
        if sorter.running { return "Reading \(sorter.done.formatted()) of \(sorter.total.formatted())" }
        let codes = ids.filter { sorter.kinds[$0] == .loginCode }.count
        return codes > 0 ? "\(codes.formatted()) login codes found" : "Read on this \(Device.name)"
    }

    private func smartList(_ group: CleanupGroup) -> some View {
        CleanupListView(title: group.id == "for-you" ? "Suggested for you" : group.title, guidance: group.info,
                        items: group.items, source: group.id == "for-you" ? "Suggested for you" : group.title,
                        allowsRemoval: true, model: model, sets: group.sets)
    }

    /// Remakes the smart groups from the scan and the recognition results, off the main thread.
    private func remakeSmart() async {
        guard !model.isScanning, let rescue = model.rescue else { return }
        guard !model.isDemo else {
            await remakeTotals()
            return
        }
        let snapshot = rescue.snapshot
        insights.start(snapshot.assets)
        let found = insights.insights
        let made = await Task.detached(priority: .utility) {
            let facts = AssetFacts.all(for: snapshot.assets)
            return CleanupGrouper.groups(in: snapshot, insights: found, facts: facts)
        }.value
        smart = made
        // Check-ins compare against the latest totals, including in the background.
        if let rescue = model.rescue { CheckInCenter.shared.noteCheck(groups: made, rescue: rescue) }
        await remakeTotals()
    }

    /// Photos already archived and the look-alike sets, read off the main thread.
    private func loadSmartPro() async {
        guard !model.isDemo, let rescue = model.rescue else { return }
        archived = await Task.detached(priority: .utility) { ArchivedOnPhone.load() }.value
        await makeSets()
        if pro.allows(.smartPro) { sorter.start(rescue.screenshots.items.map(\.id)) }
    }

    private func makeSets() async {
        guard !model.isDemo, let snapshot = model.rescue?.snapshot else { return }
        let found = insights.insights
        sets = await Task.detached(priority: .utility) {
            CleanupGrouper.keepSets(in: snapshot.assets, insights: found, facts: AssetFacts.all(for: snapshot.assets))
        }.value
        await remakeTotals()
    }

    /// The pinned total and the shelf totals, counting each item once.
    private func remakeTotals() async {
        guard let rescue = model.rescue else {
            totals = nil
            return
        }
        let groups = smart, places = archived, kept = sets
        totals = await Task.detached(priority: .utility) {
            TidyTotals.make(rescue: rescue, smart: groups, archived: places, sets: kept)
        }.value
    }

    private var duplicatesList: some View { DuplicatesListView(model: model) }

    /// Large videos, with Make smaller on one video or the selection (`LargeVideosView`).
    private func videosList(_ rescue: RescueSummary) -> some View {
        LargeVideosView(videos: rescue.videos, model: model, group: .videos)
    }

    private func screenshotsList(_ rescue: RescueSummary) -> some View {
        CleanupListView(title: "Screenshots", guidance: CleanCategory.screenshots.guidance,
                        items: rescue.screenshots.items, source: "Screenshots", allowsRemoval: true, model: model,
                        group: .screenshots, swipe: true)
    }

    /// Live Photos as a list to pick from, as in More types.
    private func liveList(_ rescue: RescueSummary) -> some View {
        let live = rescue.otherTypes.first { $0.category == .livePhotos }
        return CleanupListView(title: CleanCategory.livePhotos.title, guidance: CleanCategory.livePhotos.guidance,
                               items: live?.items ?? [], source: CleanCategory.livePhotos.title,
                               allowsRemoval: CleanCategory.livePhotos.allowsRemoval, model: model, group: .livePhotos)
            .toolbar {
                // Live Photos to stills is also under More types; here it is one tap from the tile.
                if !rescue.liveStills.candidates.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink { LiveStillsView(model: model) } label: {
                            Label("Turn into stills", systemImage: "livephoto.slash")
                        }
                        .accessibilityIdentifier("live-to-stills")
                    }
                }
            }
    }

    // MARK: - The slim row and notes

    /// Everything else that was on Free up, one tap away: Recently Deleted, Storage Checkup, Scan
    /// details, Check again and what's using the iPhone.
    private var slimRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Once TidyAway has moved something there, the full card says how much is waiting.
            let waiting = RecentRemovals.waiting()
            if waiting != nil {
                RecentlyDeletedCard(open: { showRecentlyDeleted = true }, waiting: waiting)
            }
            // Not lazy, so every link is there before it is scrolled to.
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    if waiting == nil {
                        Button { showRecentlyDeleted = true } label: {
                            SlimLink(title: "Recently Deleted", symbol: "trash")
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Deleted photos still use space for up to 30 days")
                        .accessibilityIdentifier("recently-deleted-card")
                    }
                    NavigationLink { StorageCheckupView() } label: {
                        SlimLink(title: "Storage Checkup", symbol: "checklist")
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Guided steps for apps and Messages")
                    .accessibilityIdentifier("storage-checkup")
                }
                if let rescue = model.rescue, !model.isScanning {
                    HStack(spacing: 8) {
                        NavigationLink { ScanDetailsView(snapshot: rescue.snapshot, isDemo: model.isDemo) } label: {
                            SlimLink(title: "Scan details", symbol: "list.bullet.rectangle")
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("scan-details")
                        Button { model.startDuplicateScan() } label: {
                            SlimLink(title: model.isDemo ? "Use my photos" : "Check again", symbol: "arrow.clockwise")
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("check-again")
                    }
                }
                if let storage, let rescue = model.rescue {
                    NavigationLink {
                        WhatsUsingView(storage: storage, photosBytes: rescue.libraryLocalBytes, isDemo: model.isDemo)
                    } label: {
                        SlimLink(title: "What's using it", symbol: "internaldrive")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("whats-using")
                }
            }
        }
    }

    @ViewBuilder
    private var notes: some View {
        if let rescue = model.rescue, rescue.includesICloud {
            HStack(alignment: .top, spacing: 4) {
                Text("Some live in iCloud.")
                    .font(.footnote).foregroundStyle(ArchiveStyle.muted)
                InfoButton(title: "Items in iCloud",
                           text: "Optimize \(Device.name) Storage is on, so the full-size originals of these items are in iCloud and your \(Device.name) keeps smaller copies. Deleting them frees their full size in iCloud and the smaller copy on this \(Device.name). Duplicates can only be confirmed for items whose originals are on this \(Device.name).")
            }
            .accessibilityIdentifier("icloud-note")
        }
        if model.libraryChanged {
            Text("Photos changed. Pull down to recheck.")
                .font(.footnote).foregroundStyle(ArchiveStyle.muted)
        }
        if let status = model.duplicateScanStatus, status != "Scan complete." {
            Text(status).font(.footnote).foregroundStyle(ArchiveStyle.muted)
        }
    }

    // MARK: - Dock

    /// At accessibility text sizes the dock would cover most of the page, so it scrolls in a capped strip.
    @ViewBuilder
    private var fittedDock: some View {
        if showsDock {
            if typeSize.isAccessibilitySize {
                ViewThatFits(in: .vertical) {
                    dock
                    ScrollView { dock }.scrollBounceBehavior(.basedOnSize)
                }
                .frame(maxHeight: 200)
                .background(.ultraThinMaterial)
            } else {
                dock
            }
        }
    }

    private var showsDock: Bool {
        guard !model.isScanning else { return false }
        return model.rescue == nil || FreeUpTileInfo.start(router.tiles) != nil
    }

    /// Docked above the tab bar: one button. Before the first check it starts the check; after it,
    /// it opens the safest group that has something to clear.
    private var dock: some View {
        VStack(spacing: 8) {
            if model.rescue != nil, let first = FreeUpTileInfo.start(router.tiles) {
                NavigationLink(value: first.group) {
                    Text("Start with \(first.short)")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .buttonStyle(ArchiveButtonStyle())
                .accessibilityHint("Opens \(first.group.title)")
                .accessibilityIdentifier("review-next")
            } else if model.rescue == nil {
                Button("Free up space") { model.startDuplicateScan() }
                    .buttonStyle(ArchiveButtonStyle())
                    .accessibilityHint("Checks photos on this \(Device.name)")
                    .accessibilityIdentifier("free-up-space")
            }
        }
        .frame(maxWidth: 520)
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Rectangle().fill(Brand.hairline).frame(height: 1) }
    }

    // MARK: - Page bottom

    private var promise: some View {
        Label {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Favorites? Untouchable.")
                InfoDot(text: "Favorites are never offered. Nothing is deleted until you approve it and iOS confirms. Get back restores a copy.")
            }
        } icon: {
            Image(systemName: "checkmark.shield").foregroundStyle(Brand.safe)
        }
        .font(.footnote)
        .foregroundStyle(Brand.muted)
        .accessibilityIdentifier("home-promise")
    }
}

/// What's using this iPhone. iOS doesn't let apps read the Settings breakdown (apps, System Data),
/// so this shows what TidyAway can measure: photos and videos on the phone, free space, and the rest.
struct PhoneBreakdown: View {
    let storage: DeviceStorage
    let photosBytes: Int64
    let isDemo: Bool

    private var photos: Int64 { isDemo ? 0 : min(photosBytes, storage.used) }
    private var rest: Int64 { max(0, storage.used - photos) }
    private var mostlyNotPhotos: Bool { !isDemo && storage.used > 0 && Double(photos) / Double(storage.used) < 0.4 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("What's using your \(Device.name)").font(.headline)
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    Rectangle().fill(Brand.primary)
                        .frame(width: proxy.size.width * fraction(photos))
                    Rectangle().fill(Color.gray.opacity(0.7))
                        .frame(width: proxy.size.width * fraction(rest))
                    Rectangle().fill(Color.secondary.opacity(0.2))
                }
                .clipShape(Capsule())
            }
            .frame(height: 12)
            legend(Brand.primary, "Photos & videos", isDemo ? "—" : photos.fileSize)
            legend(Color.gray.opacity(0.7), "Apps, System Data & other", isDemo ? "—" : rest.fileSize)
            legend(Color.secondary.opacity(0.2), "Free", storage.available.fileSize)
            if mostlyNotPhotos {
                NavigationLink { StorageExplainer() } label: {
                    HStack {
                        Text("Mostly not photos. See what's there")
                            .font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.footnote.bold())
                    }
                    .foregroundStyle(Brand.primary)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("breakdown-explainer")
            }
            HStack(spacing: 4) {
                Text("Per-app sizes are in Settings, General, \(Device.name) Storage.").font(.caption).foregroundStyle(.secondary)
                InfoButton(title: "Why not per app?",
                           text: "Apple keeps the per-app and System Data figures inside Settings, and doesn't let any app read them. TidyAway measures your photos and videos itself and works out the rest from your \(Device.name)'s used space.")
            }
        }
        .padding(16)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityIdentifier("phone-breakdown")
    }

    private func fraction(_ bytes: Int64) -> CGFloat {
        storage.total > 0 ? CGFloat(Double(bytes) / Double(storage.total)) : 0
    }

    private func legend(_ color: Color, _ title: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(title).font(.subheadline)
            Spacer()
            Text(value).font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// GIFs, Live Photos, slo-mo and the rest, each opening its own list.
struct MoreTypesView: View {
    let types: [CleanCategorySummary]
    @ObservedObject var model: DashboardModel

    var body: some View {
        List {
            if types.isEmpty {
                Text("Check again to sort by type.")
            }
            ForEach(types, id: \.category) { summary in
                NavigationLink {
                    CleanupListView(title: summary.category.title, guidance: summary.category.guidance,
                                    items: summary.items, source: summary.category.title,
                                    allowsRemoval: summary.category.allowsRemoval, model: model,
                                    swipe: summary.category.allowsRemoval)
                } label: {
                    HStack {
                        Label(summary.category.title, systemImage: summary.category.systemImage)
                        Spacer()
                        Text(detail(summary)).foregroundStyle(.secondary)
                    }
                }
                .disabled(summary.items.isEmpty)
                .accessibilityIdentifier("category-\(summary.category.rawValue)")
            }
            if let live = model.rescue?.liveStills, !live.candidates.isEmpty {
                Section {
                    NavigationLink { LiveStillsView(model: model) } label: {
                        HStack {
                            Label("Live Photos to stills", systemImage: "livephoto.slash")
                            Spacer()
                            Text(live.tileDetail).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("live-stills")
                } footer: {
                    Text("Keep the photo, drop the short video.")
                }
            }
        }
        .navigationTitle("More types")
        .navigationBarTitleDisplayMode(.inline)
        .pinnedClearTotal()
    }

    private func detail(_ summary: CleanCategorySummary) -> String {
        guard !summary.items.isEmpty else { return "None" }
        if summary.category == .bursts { return "\(summary.items.count.formatted()) · view only" }
        return "\(summary.items.count.formatted()) · \(summary.localBytes > 0 ? summary.localBytes.fileSize : "in iCloud")"
    }
}

/// Storage TidyAway can't clear itself, explained plainly with the steps to clear it yourself.
struct StorageExplainer: View {
    var body: some View {
        List {
            Section("Apps: usually the biggest win") {
                Text("1. Open Settings, then General, then \(Device.name) Storage. Apps are listed largest first.")
                Text("2. Tap a big app you rarely use and choose Offload App. It frees the app but keeps its documents and data; tap its icon later to reinstall.")
                Text("3. To do this automatically, turn on Offload Unused Apps on that same screen (or in Settings, App Store).")
                ShortLine(text: "Delete App wipes its data too.", info: "Delete App removes its data too, so only use it for apps you don't need anymore.", color: .secondary)
            }
            Section("System Data") {
                ShortLine(text: "iOS's own clutter. Apps can't touch it.",
                          info: "Caches, logs and temporary files that iOS manages. It grows and shrinks on its own; apps can't clear it." + " If it stays very large, updating iOS usually helps.", font: .body, color: Brand.ink)
            }
            Section("Recently Deleted") {
                ShortLine(text: "Deleted photos linger 30 days.", info: "Photos you delete wait here for 30 days and still use space. Open Photos, tap Collections, scroll to Utilities, tap Recently Deleted, then Select, the ••• button and Delete All.", font: .body, color: Brand.ink)
            }
            Section("Files downloaded from iCloud Drive") {
                ShortLine(text: "Opened files stay downloaded.", info: "Files you open from iCloud Drive stay downloaded. In the Files app, touch and hold a file or folder, then tap Remove Download. It stays in iCloud.", font: .body, color: Brand.ink)
            }
            Section("Apps") {
                ShortLine(text: "Offload what you rarely open.", info: "In Settings, General, \(Device.name) Storage, choose an app and tap Offload App. Its documents stay, and it reinstalls when you tap it.", font: .body, color: Brand.ink)
            }
        }
        .navigationTitle("Where your storage goes")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Apple doesn't let apps switch on Optimize Storage, so this is the one setting to change yourself.
struct OptimizeStorageTip: View {
    var body: some View {
        List {
            Section {
                ShortLine(text: "Small copies here, originals in iCloud.", info: "If you use iCloud Photos, your \(Device.name) can keep smaller versions of photos and videos and leave the full-size originals in iCloud. It frees space without deleting anything.", font: .body, color: Brand.ink)
            }
            Section("Turn it on") {
                Text("1. Open Settings and tap your name.")
                Text("2. Tap iCloud, then Photos.")
                Text("3. Choose Optimize \(Device.name) Storage.")
            }
            Section {
                ShortLine(text: "Needs iCloud room for it all.",
                          info: "You need enough iCloud storage to hold your whole library. Menu names can differ slightly between iOS versions.",
                          color: .secondary)
            }
        }
        .navigationTitle("Keep smaller copies")
        .navigationBarTitleDisplayMode(.inline)
    }
}

enum FreeUpSection: String, CaseIterable { case forYou = "For you", smart = "Smart picks", byType = "By type" }

/// The info button on a picture card: what the group holds, what is selected and what is kept.
struct CardInfo: View {
    let title: String
    let text: String

    var body: some View {
        InfoButton(title: title, text: text)
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.4), radius: 3)
    }
}
