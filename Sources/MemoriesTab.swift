import SwiftUI
import Photos

/// What the Memories tab shows, worked out off the main thread from the last scan, the archive list and
/// `memories.sqlite`. The database is created the first time this tab opens, never before.
@MainActor
final class MemoriesModel: ObservableObject {
    @Published private(set) var years: [MemoryYear] = []
    @Published private(set) var statusByPhoto: [String: MemoryStatus] = [:]
    @Published private(set) var protectedPhotos: Set<String> = []
    /// Items only on the person's drive, by year, for the year grids.
    @Published private(set) var away: [MemoryItem] = []
    @Published private(set) var loading = false
    private var loadedFor: Date?

    func load(_ snapshot: ScanSnapshot?, demo: Bool) async {
        guard let snapshot, loadedFor != snapshot.date || years.isEmpty else { return }
        loading = true
        defer { loading = false }
        let assets = snapshot.assets
        let result = await Task.detached(priority: .userInitiated) { () -> (statuses: [String: MemoryStatus], away: [MemoryItem], protected: Set<String>) in
            // Sample data never touches the Memories database.
            guard !demo, let store = try? MemoryStore.openDefault() else { return ([:], [], []) }
            let photos = assets.filter { $0.issue == nil }.map { (photoID: $0.id, taken: $0.createdAt, media: $0.mediaType) }
            _ = try? store.items(forPhotos: photos)
            try? store.reconcile(presentPhotoIDs: Set(photos.map(\.photoID)))
            if let records = try? InventoryStore.openDefault().archived() { try? store.syncSaved(from: records) }
            try? store.pruneGone()
            let items = (try? store.allItems()) ?? []
            var statuses: [String: MemoryStatus] = [:]
            for item in items { if let photo = item.photoID { statuses[photo] = item.status } }
            return (statuses, items.filter { $0.status == .saved }, (try? store.protectedPhotoIDs()) ?? [])
        }.value
        statusByPhoto = result.statuses
        away = result.away
        protectedPhotos = result.protected
        if !demo { Protection.replace(with: result.protected) }
        years = MemoryYears.make(assets: assets, statusByPhoto: result.statuses, away: result.away)
        loadedFor = snapshot.date
    }
}

/// The Memories tab (mockup screen 1). This first build carries the shared groundwork only: Years and the
/// status marks. Children, suggestions, events and Make room arrive with Phase 1.
struct MemoriesTabView: View {
    @ObservedObject var model: DashboardModel
    @StateObject private var memories = MemoriesModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Memories")
                            .font(.largeTitle.weight(.bold))
                            .foregroundStyle(Brand.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text("Your family's photos, in their place.")
                            .font(.subheadline).foregroundStyle(Brand.muted)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)

                    if model.snapshot == nil {
                        ArchiveScanCard(model: model)
                            .padding(.horizontal, 20)
                            .padding(.top, 20)
                    } else {
                        section("Years")
                        if memories.years.isEmpty && memories.loading {
                            ProgressView().padding(.horizontal, 20)
                        }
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

                    MemoryStatusLegend()
                        .padding(.horizontal, 20)
                        .padding(.top, 22)
                        .padding(.bottom, 24)
                }
            }
            .background(Brand.backdrop.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: MemoryYear.self) { year in
                MemoryYearView(year: year, snapshot: model.snapshot, memories: memories)
            }
            .accessibilityIdentifier("memories-home")
        }
        .task(id: model.snapshot?.date) { await memories.load(model.snapshot, demo: model.isDemo) }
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
}

extension MemoryYear: Hashable {
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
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
                    .font(.system(size: 26, weight: .bold, design: .rounded))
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

/// One year: counts by where they live, a filter and every item with its mark (mockup event/year screen).
struct MemoryYearView: View {
    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", onPhone = "On phone", saved = "Saved"
        var id: String { rawValue }
    }

    let year: MemoryYear
    let snapshot: ScanSnapshot?
    @ObservedObject var memories: MemoriesModel
    @State private var filter = Filter.all

    private struct Tile: Identifiable {
        let id: String
        let photoID: String?
        let status: MemoryStatus
        let isVideo: Bool
    }

    private var tiles: [Tile] {
        let calendar = Calendar.current
        let here = (snapshot?.assets ?? [])
            .filter { $0.issue == nil && $0.createdAt.map { calendar.component(.year, from: $0) } == year.year }
            .sorted { ($0.createdAt ?? .distantPast, $0.id) > ($1.createdAt ?? .distantPast, $1.id) }
            .map { Tile(id: $0.id, photoID: $0.id, status: memories.statusByPhoto[$0.id] ?? .onPhone,
                        isVideo: $0.mediaType == PHAssetMediaType.video.rawValue) }
        let gone = memories.away.filter { $0.year == year.year }
            .map { Tile(id: $0.id, photoID: nil, status: .saved, isVideo: $0.media == PHAssetMediaType.video.rawValue) }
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
                    Text(year.title).font(.largeTitle.weight(.bold)).foregroundStyle(Brand.ink)
                    Text("\(year.photos.formatted()) photos · \(year.videos.formatted()) videos")
                        .font(.subheadline).foregroundStyle(Brand.muted)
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
                    ForEach(tiles) { tile in
                        MemoryPhoto(photoID: tile.photoID)
                            .aspectRatio(1, contentMode: .fill)
                            .clipped()
                            .memoryMarks(tile.status, protected: tile.photoID.map(memories.protectedPhotos.contains) ?? false,
                                         video: tile.isVideo)
                    }
                }

                Text("A green check means a photo is on your phone and saved. Faded photos are only on your drive. A shield marks your protected best.")
                    .font(.footnote).foregroundStyle(Brand.muted)
                    .padding(20)
            }
        }
        .background(Brand.backdrop.ignoresSafeArea())
        .navigationTitle(year.title)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("memory-year")
    }

    private var counts: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                count(year.tally.onPhone, .onPhone)
                count(year.tally.onPhoneAndSaved, .onPhoneAndSaved)
                count(year.tally.savedOnly, .saved)
            }
            Text(year.tally.unsavedLine)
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
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundStyle(Brand.ink)
            MemoryStatusChip(status: status)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A photo from Apple Photos at any size, filling its frame. A memory that is only on the drive shows the
/// small preview TidyAway kept when it was saved (Phase 1); until then, a quiet placeholder.
struct MemoryPhoto: View {
    let photoID: String?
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
            .task(id: photoID) { await load(size: geometry.size) }
        }
        .accessibilityHidden(true)
    }

    private func load(size: CGSize) async {
        guard let photoID, !photoID.hasPrefix("sample-") else { return }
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
