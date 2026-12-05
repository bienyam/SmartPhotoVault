import SwiftUI
import Photos

/// A child as the home card shows them.
struct MemoryChildSummary: Identifiable, Equatable, Hashable, Sendable {
    let child: MemoryChild
    let photoIDs: Set<String>
    /// The child's items that are only on the drive, so their years can bring them back.
    var awayItems: [MemoryItem] = []
    let photos: Int
    let videos: Int
    let milestones: Int
    let coverPhotoID: String?
    var id: String { child.id }
    func hash(into hasher: inout Hasher) { hasher.combine(child.id) }
}

/// A kept event or trip as the home row and the event page show it.
struct MemoryEventSummary: Identifiable, Equatable, Hashable, Sendable {
    let group: MemoryGroup
    let photoIDs: [String]
    /// Items of this event that are only on the drive.
    var awayItems: [MemoryItem] = []
    let tally: MemoryTally
    let coverPhotoID: String?
    var id: String { group.id }
    func hash(into hasher: inout Hasher) { hasher.combine(group.id) }
}

/// What the Memories tab shows, worked out off the main thread from the last scan, the archive list and
/// `memories.sqlite`. The database is created the first time this tab opens, never before.
@MainActor
final class MemoriesModel: ObservableObject {
    @Published private(set) var years: [MemoryYear] = []
    @Published private(set) var statusByPhoto: [String: MemoryStatus] = [:]
    @Published private(set) var protectedPhotos: Set<String> = []
    /// Items only on the person's drive, for the year grids.
    @Published private(set) var away: [MemoryItem] = []
    /// For items only on the drive: the Photos ID they had when saved, which names their kept small preview.
    @Published private(set) var previewOf: [String: String] = [:]
    @Published private(set) var children: [MemoryChildSummary] = []
    @Published private(set) var events: [MemoryEventSummary] = []
    @Published private(set) var suggestions: [MemoryEventSuggestion] = []
    /// Milestones waiting for the parent's answer, across children, oldest first.
    @Published private(set) var milestones: [MemoryMilestone] = []
    /// What could leave the phone now: saved, on the phone, never a favorite or a protected best.
    @Published private(set) var roomBytes: Int64 = 0
    @Published private(set) var loading = false
    private(set) var demo = false
    private var lastInsights: [String: PhotoInsight] = [:]
    /// The recognition results this model was last read with, for Best of the year.
    var insightsForBest: [String: PhotoInsight] { lastInsights }
    private var loadedFor: Date?
    private var lastSnapshot: ScanSnapshot?

    func load(_ snapshot: ScanSnapshot?, demo: Bool, insights: [String: PhotoInsight], force: Bool = false) async {
        guard let snapshot, force || loadedFor != snapshot.date || years.isEmpty else { return }
        self.demo = demo
        lastSnapshot = snapshot
        lastInsights = insights
        loading = true
        defer { loading = false }
        let assets = snapshot.assets
        let result = await Task.detached(priority: .userInitiated) { Self.read(assets: assets, demo: demo, insights: insights) }.value
        statusByPhoto = result.statuses
        away = result.away
        previewOf = result.previewOf
        protectedPhotos = result.protected
        if !demo { Protection.replace(with: result.protected) }
        years = MemoryYears.make(assets: assets, statusByPhoto: result.statuses, away: result.away)
        children = result.children
        events = result.events
        suggestions = result.suggestions
        milestones = result.milestones
        roomBytes = result.roomBytes
        loadedFor = snapshot.date
    }

    func reload(insights: [String: PhotoInsight]) async {
        await load(lastSnapshot, demo: demo, insights: insights, force: true)
    }

    /// After a save, bring back or removal: statuses changed, recognition didn't.
    func reloadKeepingInsights() async {
        await load(lastSnapshot, demo: demo, insights: lastInsights, force: true)
    }

    /// Where each photo goes when saved (ArchiveLayout): its children, a kept milestone of its one child,
    /// and a kept event.
    func placements(for photoIDs: [String]) async -> [String: ArchiveLayout.Placement] {
        let wanted = Set(photoIDs)
        let taken = Dictionary(uniqueKeysWithValues: (lastSnapshot?.assets ?? []).filter { wanted.contains($0.id) }.map { ($0.id, $0.createdAt) })
        let children = self.children
        let events = self.events
        let demo = self.demo
        let milestonePhotos: [String: String] = await Task.detached(priority: .userInitiated) {
            guard !demo, let store = try? MemoryStore.openDefault() else { return [:] }
            var result: [String: String] = [:]
            for child in children {
                for milestone in (try? store.keptMilestonePhotos(childID: child.child.id)) ?? [] {
                    for photo in milestone.photoIDs where wanted.contains(photo) { result[photo] = milestone.title }
                }
            }
            return result
        }.value
        var result: [String: ArchiveLayout.Placement] = [:]
        for id in photoIDs {
            let names = children.filter { $0.photoIDs.contains(id) }.map(\.child.name)
            let event = events.first { $0.photoIDs.contains(id) }.map { (title: $0.group.title, starts: $0.group.starts) }
            result[id] = ArchiveLayout.Placement(childNames: names, taken: taken[id] ?? nil, milestone: milestonePhotos[id], event: event)
        }
        return result
    }

    private struct Reading: Sendable {
        var statuses: [String: MemoryStatus] = [:]
        var away: [MemoryItem] = []
        var previewOf: [String: String] = [:]
        var protected: Set<String> = []
        var children: [MemoryChildSummary] = []
        var events: [MemoryEventSummary] = []
        var suggestions: [MemoryEventSuggestion] = []
        var milestones: [MemoryMilestone] = []
        var roomBytes: Int64 = 0
    }

    /// The sample family (UI tests, demo and store pictures): Abby from the "Family" album with her suggested
    /// milestones, and her big sister Milka, picked by hand (Ben, 2026-12-05: Abby and Milka are the example names).
    nonisolated private static func sample(assets: [AssetRecord], insights: [String: PhotoInsight]) -> Reading {
        var reading = Reading()
        reading.suggestions = MemoryEvents.suggestions(assets: assets, insights: insights)
        guard assets.contains(where: { $0.albumIDs?.contains("album") == true }),
              let first = assets.compactMap(\.createdAt).min(),
              let born = Calendar.current.date(byAdding: .month, value: -14, to: first) else { return reading }
        let abby = MemoryChild(id: "sample-abby", name: "Abby", birthDate: born, source: .album, albumID: "album")
        let ids = MemoryChildren.photoIDs(of: abby, assets: assets, picked: [], removed: [])
        let records = assets.filter { ids.contains($0.id) }
        let found = MilestoneRules.suggestions(MilestoneRules.Input(child: abby, records: records, insights: insights, facts: [:]))
        reading.milestones = found.map { suggestion in
            MemoryMilestone(id: "sample-\(suggestion.rule)", childID: abby.id, title: suggestion.title, date: suggestion.date,
                            status: .suggested, coverPhotoID: suggestion.coverPhotoID, reason: suggestion.reason, ruleID: suggestion.rule)
        }
        let videos = records.filter { $0.mediaType == PHAssetMediaType.video.rawValue }.count
        reading.children = [MemoryChildSummary(child: abby, photoIDs: ids, photos: records.count - videos, videos: videos,
                                               milestones: 0, coverPhotoID: records.first?.id)]
        // Milka: every other photo, three years older.
        if let older = Calendar.current.date(byAdding: .year, value: -3, to: born) {
            let milka = MemoryChild(id: "sample-milka", name: "Milka", birthDate: older, source: .picked)
            let images = records.filter { $0.mediaType == PHAssetMediaType.image.rawValue }
            let picked = Set(images.enumerated().filter { $0.offset % 2 == 1 }.map(\.element.id))
            if !picked.isEmpty {
                reading.children.append(MemoryChildSummary(child: milka, photoIDs: picked, photos: picked.count, videos: 0,
                                                           milestones: 0, coverPhotoID: images.last?.id))
            }
        }
        return reading
    }

    nonisolated private static func read(assets: [AssetRecord], demo: Bool, insights: [String: PhotoInsight]) -> Reading {
        var reading = Reading()
        let media = Dictionary(uniqueKeysWithValues: assets.map { ($0.id, $0) })
        // Sample data never touches the Memories database.
        guard !demo, let store = try? MemoryStore.openDefault() else { return sample(assets: assets, insights: insights) }
        let photos = assets.filter { $0.issue == nil }.map { (photoID: $0.id, taken: $0.createdAt, media: $0.mediaType) }
        _ = try? store.items(forPhotos: photos)
        try? store.reconcile(presentPhotoIDs: Set(photos.map(\.photoID)))
        let records = (try? InventoryStore.openDefault().archived()) ?? []
        try? store.syncSaved(from: records)
        try? store.pruneGone()
        let items = (try? store.allItems()) ?? []
        for item in items { if let photo = item.photoID { reading.statuses[photo] = item.status } }
        reading.away = items.filter { $0.status == .saved }
        var savedFrom: [String: String] = [:]
        for record in records { if let photo = record.photoID { savedFrom[record.digest.lowercased()] = photo } }
        for item in reading.away { if let digest = item.digest, let photo = savedFrom[digest.lowercased()] { reading.previewOf[item.id] = photo } }
        reading.protected = (try? store.protectedPhotoIDs()) ?? []

        let children = (try? store.children()) ?? []
        let trips = children.isEmpty ? [] : SmartGrouper.trips(from: SmartGrouper.segments(in: assets), calendar: .current,
                                                               minimum: MemoryEvents.minimum).map { $0.items.map(\.id) }
        for child in children {
            let picked = (try? store.photoIDs(childID: child.id, status: .confirmed)) ?? []
            let removed = (try? store.photoIDs(childID: child.id, status: .rejected)) ?? []
            let ids = MemoryChildren.photoIDs(of: child, assets: assets, picked: picked, removed: removed)
            if child.source == .album { try? store.remember(photoIDs: ids, childID: child.id) }
            let childAway = (try? store.awayItems(childID: child.id)) ?? []
            let records = ids.compactMap { media[$0] }
            let videos = records.filter { $0.mediaType == PHAssetMediaType.video.rawValue }.count
            let cover = records.filter { $0.mediaType == PHAssetMediaType.image.rawValue }
                .max { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }?.id
            // New milestone suggestions: each rule once per child, never one already kept or turned down.
            let videoRecords = records.filter { $0.mediaType == PHAssetMediaType.video.rawValue }
            let input = MilestoneRules.Input(child: child, records: records, insights: insights, facts: AssetFacts.all(for: videoRecords),
                                             trips: trips)
            let decided = (try? store.decidedRules(childID: child.id)) ?? []
            try? store.addSuggestions(MilestoneRules.suggestions(input, decided: decided), childID: child.id)
            reading.milestones += ((try? store.milestones(childID: child.id)) ?? []).filter { $0.status == .suggested }
            reading.children.append(MemoryChildSummary(child: child, photoIDs: ids, awayItems: childAway, photos: records.count - videos, videos: videos,
                                                       milestones: (try? store.milestoneCount(childID: child.id, status: .confirmed)) ?? 0,
                                                       coverPhotoID: child.coverItem ?? cover))
        }

        var kept = Set<String>()
        for group in (try? store.keptGroups()) ?? [] {
            let ids = (try? store.photoIDs(inGroup: group.id)) ?? []
            kept.formUnion(ids)
            var tally = MemoryTally()
            for id in ids { tally.add(reading.statuses[id] ?? .onPhone) }
            let away = (try? store.awayItems(inGroup: group.id)) ?? []
            for _ in away { tally.add(.saved) }
            let cover = ids.first { media[$0]?.mediaType == PHAssetMediaType.image.rawValue }
            reading.events.append(MemoryEventSummary(group: group, photoIDs: ids, awayItems: away, tally: tally, coverPhotoID: cover))
        }
        reading.roomBytes = MemoryRoom.rows(records: records, assets: assets, protected: reading.protected, events: reading.events, facts: [:])
            .reduce(0) { $0 + $1.bytes }
        let seen = (try? store.seenKeys()) ?? []
        reading.suggestions = MemoryEvents.suggestions(assets: assets, insights: insights, children: children, excluding: kept, skipped: seen)
        return reading
    }
}

/// The Memories tab (mockup screen 1): children, suggestions, years, events and trips, and the legend.
struct MemoriesTabView: View {
    @ObservedObject var model: DashboardModel
    @StateObject private var memories = MemoriesModel()
    @ObservedObject private var insights = InsightModel.shared
    @EnvironmentObject private var pro: ProStore
    @State private var addingChild = false
    @State private var reviewing = false
    @State private var reviewingMilestones = false
    @State private var offer: ProOffer?
    @State private var path = NavigationPath()

    /// UI tests and store pictures: a sample family with dates, an album and a child (--demo-memories).
    private var sampleFamily: Bool { LaunchFlags.has("--demo-memories") }
    private var snapshot: ScanSnapshot? { sampleFamily ? DemoLibrary.archiveSnapshot : model.snapshot }
    private var demo: Bool { sampleFamily || model.isDemo }
    private var shownInsights: [String: PhotoInsight] { sampleFamily ? DemoLibrary.archiveInsights : insights.insights }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if snapshot == nil {
                        ArchiveScanCard(model: model)
                            .padding(.horizontal, 20)
                            .padding(.top, 20)
                    } else {
                        childrenSection
                        if let first = memories.milestones.first {
                            milestoneCard(first)
                        } else if let first = memories.suggestions.first {
                            suggestionCard(first)
                        }
                        yearsSection
                        eventsSection
                        roomSection
                    }
                    MemoryStatusLegend()
                        .padding(.horizontal, 20)
                        .padding(.top, 22)
                    NavigationLink { MemoryPrivacyView() } label: {
                        Label("Children & privacy", systemImage: "lock")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Brand.primary)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 24)
                    .accessibilityIdentifier("memories-privacy")
                }
            }
            .background(Brand.backdrop.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: MemoryYear.self) { year in
                let ids = photoIDs(inYear: year.year)
                MemoryGroupPage(title: year.title, subtitle: "\(year.photos.formatted()) photos · \(year.videos.formatted()) videos",
                                tally: year.tally, photoIDs: ids,
                                awayItems: memories.away.filter { $0.year == year.year }, memories: memories, snapshot: snapshot,
                                scopes: [MemorySaveScope(id: "year", symbol: "calendar", title: "This year", detail: "All of \(year.title)", photoIDs: ids)],
                                model: model)
            }
            .navigationDestination(for: MemoryChildSummary.self) { summary in
                MemoryChildPage(summary: summary, snapshot: snapshot, memories: memories)
            }
            .navigationDestination(for: MemoryChildYear.self) { entry in
                MemoryGroupPage(title: "\(entry.name)'s \(String(entry.year))", subtitle: "\(entry.photoIDs.count.formatted()) photos",
                                tally: entry.tally, photoIDs: entry.photoIDs, awayItems: entry.awayItems, memories: memories, snapshot: snapshot,
                                scopes: childScopes(entry), model: model)
            }
            .navigationDestination(for: MemoryEventSummary.self) { event in
                MemoryGroupPage(title: event.group.title,
                                subtitle: "\(MemoryEvents.dates(event.group.starts, event.group.ends, calendar: .current)) · \(event.photoIDs.count.formatted()) items",
                                tally: event.tally, photoIDs: event.photoIDs, awayItems: event.awayItems, memories: memories, snapshot: snapshot,
                                scopes: eventScopes(event), model: model)
            }
            .accessibilityIdentifier("memories-home")
        }
        .task(id: snapshot?.date) {
            // Free up runs this pass after each check; starting it here is cheap when it has already run.
            if let snapshot, !demo { insights.start(snapshot.assets) }
            await memories.load(snapshot, demo: demo, insights: shownInsights)
        }
        .onChange(of: insights.running) { _, running in
            // New results name events and find milestones: read again once the pass finishes or rests.
            if !running { Task { await memories.reload(insights: shownInsights) } }
        }
        .sheet(isPresented: $addingChild, onDismiss: { Task { await memories.reload(insights: shownInsights) } }) {
            MemoryChildSetup(snapshot: snapshot, demo: demo)
        }
        .sheet(isPresented: $reviewing, onDismiss: { Task { await memories.reload(insights: shownInsights) } }) {
            MemorySuggestionReview(suggestions: memories.suggestions, demo: demo)
        }
        .sheet(isPresented: $reviewingMilestones, onDismiss: { Task { await memories.reload(insights: shownInsights) } }) {
            MilestoneReview(milestones: memories.milestones, children: memories.children.map(\.child), demo: demo,
                            openChild: { id in
                                if let summary = memories.children.first(where: { $0.child.id == id }) { path.append(summary) }
                            })
                .environmentObject(pro)
        }
        .proSheet($offer, pro: pro)
    }

    // MARK: Sections

    /// The mockup's suggestion card: "Looks like Abby's first steps · Keep it as a milestone? You decide."
    private func milestoneCard(_ first: MemoryMilestone) -> some View {
        let count = memories.milestones.count + memories.suggestions.count
        return Button { reviewingMilestones = true } label: {
            HStack(spacing: 14) {
                MemoryPhoto(photoID: first.coverPhotoID)
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Label(count == 1 ? "1 new suggestion" : "\(count) new suggestions", systemImage: "sparkle")
                        .font(.caption.weight(.bold)).foregroundStyle(Brand.primary)
                    Text(MilestoneReview.heading(first)).font(.callout.weight(.semibold)).foregroundStyle(Brand.ink)
                    Text("Milestone? You decide.").font(.footnote).foregroundStyle(Brand.muted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(Brand.muted.opacity(0.6))
            }
            .padding(14)
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Brand.cardEdge))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .accessibilityIdentifier("memory-suggestion")
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Memories")
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(Brand.ink)
                    .accessibilityAddTraits(.isHeader)
                ShortLine(text: "Every kid, every year, in place.",
                          info: "Your family's photos sorted by child, year, trip and milestone, on this \(Device.name). Save a whole year to your drive in folders you can read.",
                          font: .subheadline)
                if insights.running && insights.total > 0 && !demo {
                    Text(insights.resting ? "Getting to know your photos · resting while the \(Device.name) is warm or saving power"
                                          : "Getting to know your photos · \(insights.done.formatted()) of \(insights.total.formatted())")
                        .font(.caption).foregroundStyle(Brand.muted)
                        .accessibilityIdentifier("memories-progress")
                }
            }
            Spacer()
            if snapshot != nil {
                Button(action: addChild) {
                    Image(systemName: "plus")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Brand.primary)
                        .frame(width: 44, height: 44)
                        .background(Brand.card.opacity(0.8), in: Circle())
                        .overlay(Circle().strokeBorder(Brand.cardEdge))
                }
                .accessibilityLabel("Add a child")
                .accessibilityIdentifier("memories-add")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private var childrenSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            section("Your kids")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(memories.children) { summary in
                        NavigationLink(value: summary) { MemoryChildCard(summary: summary) }
                            .buttonStyle(.plain)
                    }
                    Button(action: addChild) { addCard }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("memory-add-child")
                }
                .padding(.horizontal, 20)
            }
        }
    }

    private var addCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "plus")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Brand.primary)
                .frame(width: 48, height: 48)
                .background(Brand.surface, in: Circle())
            Text("Add").font(.headline).foregroundStyle(Brand.ink)
            if !memories.children.isEmpty && !pro.allows(.moreChildren) {
                VStack(spacing: 4) {
                    Text("A second child is part of").font(.caption).foregroundStyle(Brand.muted)
                    ProBadge()
                }
                .multilineTextAlignment(.center)
            }
        }
        .padding(12)
        .frame(width: 150, height: 278)
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous)
            .strokeBorder(Brand.primary.opacity(0.45), style: StrokeStyle(lineWidth: 2, dash: [6, 5])))
    }

    private func suggestionCard(_ first: MemoryEventSuggestion) -> some View {
        Button { reviewing = true } label: {
            HStack(spacing: 14) {
                MemoryPhoto(photoID: first.photoIDs.first)
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Label(memories.suggestions.count == 1 ? "1 new suggestion" : "\(memories.suggestions.count) new suggestions",
                          systemImage: "sparkle")
                        .font(.caption.weight(.bold)).foregroundStyle(Brand.primary)
                    Text("Looks like \(first.title)").font(.callout.weight(.semibold)).foregroundStyle(Brand.ink)
                    Text("Keep it as an event? You decide.").font(.footnote).foregroundStyle(Brand.muted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(Brand.muted.opacity(0.6))
            }
            .padding(14)
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Brand.cardEdge))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .accessibilityIdentifier("memory-suggestion")
    }

    private var yearsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            section("Years")
            if memories.years.isEmpty && memories.loading { ProgressView().padding(.horizontal, 20) }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(memories.years) { year in
                        NavigationLink(value: year) { MemoryYearCard(year: year) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("memory-year-\(year.id)")
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    @ViewBuilder private var eventsSection: some View {
        if !memories.events.isEmpty {
            section("Events & trips")
            VStack(spacing: 0) {
                ForEach(Array(memories.events.enumerated()), id: \.element.id) { index, event in
                    if index > 0 { Divider().overlay(Brand.hairline).padding(.leading, 88) }
                    NavigationLink(value: event) { MemoryEventRow(event: event) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("memory-event-\(index)")
                }
            }
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Brand.cardEdge))
            .padding(.horizontal, 20)
        }
    }

    /// "Room on your iPhone" (mockup home): what could leave, the storage bar, and Make room.
    private var roomSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            section("Room on your \(Device.name)")
            VStack(alignment: .leading, spacing: 10) {
                if memories.roomBytes > 0 {
                    Text(memories.roomBytes.fileSize).font(.memory(30, .bold, design: .rounded)).foregroundStyle(Brand.ink)
                    Text("is safely saved to your drive and could leave this \(Device.name). Your protected best always stay.")
                        .font(.footnote).foregroundStyle(Brand.muted)
                } else {
                    Text("All tidy ✨").font(.title3.weight(.bold)).foregroundStyle(Brand.ink)
                    ShortLine(text: "Nothing to move yet.",
                              info: "Only saved things can leave this \(Device.name). Save something to your drive first, then Make room can clear it.")
                }
                if let storage = Storage.read() {
                    GeometryReader { bar in
                        HStack(spacing: 0) {
                            Brand.primary.frame(width: bar.size.width * storage.photosFraction(photosBytes))
                            Brand.muted.opacity(0.45).frame(width: bar.size.width * storage.restFraction(photosBytes))
                            Spacer(minLength: 0)
                        }
                        .background(Brand.track)
                        .clipShape(Capsule())
                    }
                    .frame(height: 10)
                    .accessibilityHidden(true)
                    HStack {
                        Text("Photos and videos \(photosBytes.fileSize)")
                        Spacer()
                        Text("\(storage.free.fileSize) free of \(storage.total.fileSize)")
                    }
                    .font(.caption).foregroundStyle(Brand.muted)
                }
                NavigationLink { MemoryMakeRoomPage(model: model, memories: memories, snapshot: snapshot) } label: {
                    Label("Make room", systemImage: "sparkles")
                        .font(.headline).foregroundStyle(Brand.ink)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Brand.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .accessibilityIdentifier("memories-make-room")
            }
            .padding(16)
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Brand.cardEdge))
            .padding(.horizontal, 20)
        }
    }

    private var photosBytes: Int64 { (snapshot?.assets ?? []).reduce(0) { $0 + $1.localBytes } }

    /// This iPhone's space, for the bar.
    private struct Storage {
        let total: Int64
        let free: Int64

        static func read() -> Storage? {
            let home = URL(fileURLWithPath: NSHomeDirectory())
            guard let values = try? home.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
                  let total = values.volumeTotalCapacity, total > 0,
                  let free = values.volumeAvailableCapacityForImportantUsage else { return nil }
            return Storage(total: Int64(total), free: free)
        }

        func photosFraction(_ photos: Int64) -> Double { min(1, Double(photos) / Double(total)) }
        func restFraction(_ photos: Int64) -> Double { max(0, min(1, Double(total - free - photos) / Double(total))) }
    }

    private func section(_ title: String) -> some View {
        Text(title)
            .font(.title2.weight(.bold))
            .foregroundStyle(Brand.ink)
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, 20)
            .padding(.top, 26)
            .padding(.bottom, 10)
    }

    private func addChild() {
        if MemoryChildren.canAdd(existing: memories.children.count, pro: pro.allows(.moreChildren)) {
            addingChild = true
        } else {
            offer = .memories(.moreChildren)
        }
    }

    private func eventScopes(_ event: MemoryEventSummary) -> [MemorySaveScope] {
        let year = Calendar.current.component(.year, from: event.group.starts)
        return [MemorySaveScope(id: "event", symbol: "photo", title: "This event", detail: event.group.title, photoIDs: event.photoIDs),
                MemorySaveScope(id: "year", symbol: "calendar", title: "This year", detail: "All of \(year)", photoIDs: photoIDs(inYear: year))]
    }

    private func childScopes(_ entry: MemoryChildYear) -> [MemorySaveScope] {
        var scopes = [MemorySaveScope(id: "child-year", symbol: "calendar", title: "This year", detail: "\(entry.name)'s \(String(entry.year))",
                                      photoIDs: entry.photoIDs)]
        if let child = memories.children.first(where: { $0.child.id == entry.childID }) {
            scopes.append(MemorySaveScope(id: "child", symbol: "person", title: "\(entry.name), every year", detail: "",
                                          photoIDs: Array(child.photoIDs)))
        }
        return scopes
    }

    private func photoIDs(inYear year: Int?) -> [String] {
        let calendar = Calendar.current
        return (snapshot?.assets ?? [])
            .filter { $0.issue == nil && $0.createdAt.map { calendar.component(.year, from: $0) } == year }
            .sorted { ($0.createdAt ?? .distantPast, $0.id) > ($1.createdAt ?? .distantPast, $1.id) }
            .map(\.id)
    }
}

extension ProOffer {
    /// What the half sheet says for a locked Memories feature.
    static func memories(_ feature: ProFeature) -> ProOffer {
        switch feature {
        case .bestOfEveryYear:
            ProOffer(id: "memories-best", title: "Best of every year",
                     what: "picks the best of every year, not just this one, for you to keep or swap.",
                     found: "This year's best stays free.", symbol: "star")
        case .playTheYear:
            ProOffer(id: "memories-play", title: "Play the year",
                     what: "plays a year full screen with slow, gentle motion, moving on by itself.",
                     found: "Looking at every photo full screen stays free.", symbol: "play")
        default:
            ProOffer(id: "memories-children", title: "A page for each child",
                     what: "gives each of your children their own page, with their age on every moment and their milestones.",
                     found: "One child's page, saving, bringing back and making room stay free.", symbol: "person.2")
        }
    }
}

extension MemoryYear: Hashable {
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// A child's card (mockup: 232 × 278, photo, name, age, counts).
struct MemoryChildCard: View {
    let summary: MemoryChildSummary

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            MemoryPhoto(photoID: summary.coverPhotoID)
            LinearGradient(colors: [Brand.photoGlass.opacity(0), Brand.photoGlass.opacity(0.75)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.child.name).font(.memory(28, .bold))
                if let age = ChildAge.text(born: summary.child.birthDate, at: .now) {
                    Text(age).font(.subheadline.weight(.semibold))
                }
                Text("\(summary.photos.formatted()) photos · \(summary.milestones) \(summary.milestones == 1 ? "milestone" : "milestones")")
                    .font(.caption)
            }
            .foregroundStyle(Brand.onPhotoGlass)
            .padding(16)
        }
        .frame(width: 232, height: 278)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("memory-child-\(summary.child.id)")
    }
}

/// A row in Events & trips (mockup: 60 pt picture, title, date and count, chip).
struct MemoryEventRow: View {
    let event: MemoryEventSummary

    var body: some View {
        HStack(spacing: 14) {
            MemoryPhoto(photoID: event.coverPhotoID)
                .frame(width: 60, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(event.group.title).font(.callout.weight(.semibold)).foregroundStyle(Brand.ink)
                Text("\(MemoryEvents.dates(event.group.starts, event.group.ends, calendar: .current)) · \(event.photoIDs.count.formatted()) items")
                    .font(.footnote).foregroundStyle(Brand.muted)
            }
            Spacer(minLength: 8)
            MemoryStatusChip(status: event.tally.chip)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

/// A year's cover card (mockup: 132 × 156, cover photo, frosted chip, year and count).
struct MemoryYearCard: View {
    let year: MemoryYear

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            MemoryPhoto(photoID: year.coverPhotoID)
            LinearGradient(colors: [Brand.photoGlass.opacity(0.05), Brand.photoGlass.opacity(0.7)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                Text(year.title)
                    .font(.memory(26, .bold, design: .rounded))
                Text("\(year.photos.formatted()) \(year.photos == 1 ? "photo" : "photos")")
                    .font(.caption).opacity(0.9)
            }
            .foregroundStyle(Brand.onPhotoGlass)
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .overlay(alignment: .topLeading) {
            MemoryStatusChip(status: year.tally.chip, onPhoto: true).padding(8)
        }
        .frame(width: 132, height: 156)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(year.title), \(year.photos) photos, \(year.tally.chip.chipAccessibility)")
        .accessibilityAddTraits(.isButton)
    }
}

/// A year or an event (mockup event screen): counts by where they live, a filter and every item with its mark.
struct MemoryGroupPage: View {
    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", onPhone = "On phone", saved = "Saved"
        var id: String { rawValue }
    }

    let title: String
    let subtitle: String
    let tally: MemoryTally
    let photoIDs: [String]
    let awayItems: [MemoryItem]
    @ObservedObject var memories: MemoriesModel
    let snapshot: ScanSnapshot?
    /// What "Save to my drive" offers from here; none hides the button.
    var scopes: [MemorySaveScope] = []
    /// For Make room from this page; nil hides it.
    var model: DashboardModel? = nil
    @EnvironmentObject private var pro: ProStore
    @State private var filter = Filter.all
    @State private var viewing: Int?
    @State private var saving = false
    @State private var bringingBack = false

    private struct Tile: Identifiable {
        let id: String
        let photoID: String?
        let status: MemoryStatus
        let isVideo: Bool
        var preview: String? = nil
        var awayItem: MemoryItem? = nil
    }

    private var tiles: [Tile] {
        let video = Set((snapshot?.assets ?? []).filter { $0.mediaType == PHAssetMediaType.video.rawValue }.map(\.id))
        let here = photoIDs.map { Tile(id: $0, photoID: $0, status: memories.statusByPhoto[$0] ?? .onPhone, isVideo: video.contains($0)) }
        let gone = awayItems.map { Tile(id: $0.id, photoID: nil, status: .saved, isVideo: $0.media == PHAssetMediaType.video.rawValue,
                                        preview: memories.previewOf[$0.id], awayItem: $0) }
        let all = here + gone
        switch filter {
        case .all: return all
        case .onPhone: return all.filter { $0.status == .onPhone || $0.status == .onPhoneAndSaved }
        case .saved: return all.filter { $0.status == .saved || $0.status == .onPhoneAndSaved }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.largeTitle.weight(.bold)).foregroundStyle(Brand.ink)
                    Text(subtitle).font(.subheadline).foregroundStyle(Brand.muted)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)

                counts.padding(.horizontal, 20).padding(.top, 16)

                Picker("Show", selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 10)
                .accessibilityIdentifier("memory-filter")

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                    ForEach(Array(tiles.enumerated()), id: \.element.id) { position, tile in
                        Button { viewing = position } label: {
                            MemoryPhoto(photoID: tile.photoID, preview: tile.preview)
                                .aspectRatio(1, contentMode: .fill)
                                .clipped()
                                .memoryMarks(tile.status, protected: tile.photoID.map(memories.protectedPhotos.contains) ?? false,
                                             video: tile.isVideo)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text("A green check means a photo is on your phone and saved. Faded photos are only on your drive. A shield marks your protected best.")
                    .font(.footnote).foregroundStyle(Brand.muted)
                    .padding(20)
            }
        }
        .background(Brand.backdrop.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: Binding(get: { viewing.map { ViewerStart(index: $0) } }, set: { viewing = $0?.index })) { start in
            MemoryViewer(who: title, slides: slides, start: start.index, memories: memories).environmentObject(pro)
        }
        .accessibilityIdentifier("memory-year")
        .safeAreaInset(edge: .bottom) {
            if !scopes.isEmpty {
                VStack(spacing: 8) {
                    if !awayItems.isEmpty {
                        MemorySoftButton(title: "Bring back \(awayItems.count.formatted())", systemImage: "arrow.down") { bringingBack = true }
                            .accessibilityIdentifier("group-bring-back")
                    }
                    if tally.onPhone > 0 {
                        MemoryPrimaryButton(title: "Save to my drive", systemImage: "arrow.up",
                                            detail: "\(tally.onPhone.formatted()) not saved yet") { saving = true }
                            .accessibilityIdentifier("group-save")
                    } else if awayItems.isEmpty {
                        Label("All saved", systemImage: "checkmark.circle")
                            .font(.headline).foregroundStyle(Brand.safe)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(Brand.safeTile, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    if tally.onPhoneAndSaved > 0, let model {
                        NavigationLink {
                            MemoryMakeRoomPage(model: model, memories: memories, snapshot: snapshot, only: Set(photoIDs))
                        } label: {
                            Label("Make room", systemImage: "sparkles")
                                .font(.headline).foregroundStyle(Brand.ink)
                                .frame(maxWidth: .infinity, minHeight: 56)
                                .background(Brand.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .accessibilityIdentifier("group-make-room")
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 10)
                .background(Brand.backdrop)
            }
        }
        .sheet(isPresented: $saving) {
            MemorySaveSheet(scopes: scopes, snapshot: snapshot, memories: memories).environmentObject(pro)
        }
        .navigationDestination(isPresented: $bringingBack) {
            MemoryBringBackPage(title: title, items: awayItems, memories: memories)
        }
    }

    private struct ViewerStart: Identifiable {
        let index: Int
        var id: Int { index }
    }

    private var slides: [MemorySlide] {
        let taken = Dictionary(uniqueKeysWithValues: (snapshot?.assets ?? []).map { ($0.id, $0.createdAt) })
        return tiles.map { tile in
            let date = tile.photoID.flatMap { taken[$0] ?? nil }
            return MemorySlide(id: tile.id, photoID: tile.photoID, preview: tile.preview,
                               title: date?.formatted(.dateTime.month(.wide).day()) ?? title,
                               meta: date?.formatted(.dateTime.month(.abbreviated).day().year()) ?? "", status: tile.status, awayItem: tile.awayItem)
        }
    }

    private var counts: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                count(tally.onPhone, .onPhone)
                count(tally.onPhoneAndSaved, .onPhoneAndSaved)
                count(tally.savedOnly, .saved)
            }
            Text(tally.unsavedLine)
                .font(.footnote).foregroundStyle(Brand.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Brand.cardEdge))
    }

    private func count(_ value: Int, _ status: MemoryStatus) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(value.formatted())
                .font(.memory(24, .bold, design: .rounded))
                .foregroundStyle(Brand.ink)
            MemoryStatusChip(status: status)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A photo from Apple Photos at any size, filling its frame. A memory that is only on the drive shows a
/// quiet placeholder until its kept preview is wired in.
struct MemoryPhoto: View {
    let photoID: String?
    /// Only on the drive: the small preview kept when it was saved, by the Photos ID it had then.
    var preview: String? = nil
    @State private var image: UIImage?
    @Environment(\.displayScale) private var scale

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Brand.track
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                } else {
                    Image(systemName: "photo").foregroundStyle(Brand.muted)
                }
            }
            .task(id: photoID ?? preview) { await load(size: geometry.size) }
        }
        .accessibilityHidden(true)
    }

    private func load(size: CGSize) async {
        guard let photoID else {
            if let preview { image = await Task.detached(priority: .utility) { ArchiveThumbnails.keptPicture(preview) }.value }
            return
        }
        guard !photoID.hasPrefix("sample-") else { return }
        let access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard access == .authorized || access == .limited,
              let asset = PHAsset.fetchAssets(withLocalIdentifiers: [photoID], options: nil).firstObject else { return }
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.isNetworkAccessAllowed = false
        let target = CGSize(width: max(size.width, 60) * scale, height: max(size.height, 60) * scale)
        let stream = AsyncStream<UIImage> { continuation in
            let id = PHImageManager.default().requestImage(for: asset, targetSize: target, contentMode: .aspectFill, options: options) { image, info in
                if let image { continuation.yield(image) }
                if (info?[PHImageResultIsDegradedKey] as? Bool) != true { continuation.finish() }
            }
            continuation.onTermination = { _ in PHImageManager.default().cancelImageRequest(id) }
        }
        for await picture in stream { image = picture }
    }
}
