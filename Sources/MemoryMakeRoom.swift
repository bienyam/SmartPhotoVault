import SwiftUI
import Photos

/// A row on Make room: a year, a kept event, or long videos, with what of it can leave.
struct MemoryRoomRow: Identifiable, Equatable {
    let id: String
    let title: String
    let records: [ArchivedRecord]
    /// Protected best in the same group, which stay.
    let protectedStaying: Int
    /// "over 1 minute each" for long videos; otherwise the date the newest copy was checked.
    let note: String?
    let coverPhotoID: String?
    var bytes: Int64 { records.reduce(0) { $0 + $1.totalBytes } }
}

/// What can leave the phone, worked out from the archive list (spec 5.2): on the phone, with a checked copy,
/// never a favorite or a protected best.
enum MemoryRoom {
    static let longVideo: Double = 60

    static func rows(records: [ArchivedRecord], assets: [AssetRecord], protected: Set<String>, events: [MemoryEventSummary],
                     facts: [String: AssetFacts], calendar: Calendar = .current) -> [MemoryRoomRow] {
        let byID = Dictionary(uniqueKeysWithValues: assets.map { ($0.id, $0) })
        let onPhone = Set(assets.filter { !$0.favorite && !protected.contains($0.id) }.map(\.id))
        // The latest copy of each photo, at any place.
        var latest: [String: ArchivedRecord] = [:]
        for record in records {
            guard let photo = record.photoID, onPhone.contains(photo) else { continue }
            if let seen = latest[photo], seen.date >= record.date { continue }
            latest[photo] = record
        }
        var eventOf: [String: MemoryEventSummary] = [:]
        for event in events { for id in event.photoIDs { eventOf[id] = event } }
        var groups: [String: (title: String, sort: Double, records: [ArchivedRecord])] = [:]
        for (photo, record) in latest {
            let asset = byID[photo]
            let key: String, title: String, sort: Double
            if let event = eventOf[photo] {
                key = "event-\(event.id)"; title = event.group.title; sort = event.group.starts.timeIntervalSince1970
            } else if asset?.mediaType == PHAssetMediaType.video.rawValue, (facts[photo]?.duration ?? 0) > longVideo {
                key = "long-videos"; title = "Long videos"; sort = -1
            } else if let taken = asset?.createdAt {
                let year = calendar.component(.year, from: taken)
                key = "year-\(year)"; title = String(year); sort = Double(year)
            } else {
                key = "undated"; title = ArchiveLayout.undated; sort = -2
            }
            groups[key, default: (title, sort, [])].records.append(record)
        }
        return groups.map { key, value in
            let protectedStaying = key.hasPrefix("event-") ? (events.first { "event-\($0.id)" == key }?.photoIDs.filter(protected.contains).count ?? 0) : 0
            let newest = value.records.map(\.date).max()
            return MemoryRoomRow(id: key, title: value.title, records: value.records.sorted { $0.id < $1.id },
                                 protectedStaying: protectedStaying,
                                 note: key == "long-videos" ? "over 1 minute each" : newest.map { "saved \($0.formatted(.dateTime.month(.abbreviated).day()))" },
                                 coverPhotoID: value.records.first?.photoID)
        }
        .sorted { $0.bytes == $1.bytes ? $0.id < $1.id : $0.bytes > $1.bytes }
    }
}

/// Make room (mockup screen 9, approved change 3): the mockup's list, then the shipped removal screen with
/// its own checks and sign-off. Nothing is pre-selected (CLAUDE.md, spec 5.2).
struct MemoryMakeRoomPage: View {
    @ObservedObject var model: DashboardModel
    @ObservedObject var memories: MemoriesModel
    let snapshot: ScanSnapshot?
    /// From a year or an event page: only these photos.
    var only: Set<String>? = nil
    @State private var rows: [MemoryRoomRow] = []
    @State private var chosen: Set<String> = []
    @State private var loading = true
    @State private var removal: ArchiveCompletion?
    @State private var choosingPlace = false
    @State private var toast: String?

    private var selected: [ArchivedRecord] { rows.filter { chosen.contains($0.id) }.flatMap(\.records) }
    private var selectedBytes: Int64 { selected.reduce(0) { $0 + $1.totalBytes } }
    private var places: [ArchivedPlace] {
        Dictionary(grouping: selected, by: ArchivedOnPhone.place(of:))
            .map { ArchivedPlace(place: $0.key, records: $0.value) }
            .sorted { $0.bytes > $1.bytes }
    }
    private var allBytes: Int64 { rows.reduce(0) { $0 + $1.bytes } }
    private var allCount: Int { rows.reduce(0) { $0 + $1.records.count } }
    private var protectedCount: Int { memories.protectedPhotos.count }
    private var notSaved: Int { memories.statusByPhoto.values.filter { $0 == .onPhone }.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Make room").font(.largeTitle.weight(.bold)).foregroundStyle(Brand.ink)
                    Text("Only things with a checked copy on your drive are listed here.").font(.subheadline).foregroundStyle(Brand.muted)
                }
                summary
                if !rows.isEmpty {
                    label("Safe to leave your phone")
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            if index > 0 { Divider().overlay(Brand.hairline).padding(.leading, 88) }
                            rowView(row)
                        }
                    }
                    .background(Brand.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                label("Staying on your phone")
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        MemoryInfoCard(symbol: "checkmark.shield", title: "\(protectedCount.formatted()) protected best",
                                       text: "Milestones, picks and favorites are never on this list, even though they may be saved too. They stay here in full quality so they are always with you.")
                        Button("Can I change that?") {
                            toast = "You can let a protected photo leave from the child's page. It is always your call."
                        }
                        .font(.footnote.weight(.semibold)).foregroundStyle(Brand.primary).padding(.leading, 50)
                    }
                    MemoryInfoCard(symbol: "iphone", title: "\(notSaved.formatted()) not saved yet",
                                   text: "Anything without a checked copy stays until you save it.")
                }
                .padding(16)
                .background(Brand.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .padding(20)
        }
        .safeAreaInset(edge: .bottom) {
            MemoryPrimaryButton(title: chosen.isEmpty ? "Pick something above" : "Make room",
                                detail: chosen.isEmpty ? nil : "\(selectedBytes.fileSize) · \(selected.count.formatted()) items · you confirm twice",
                                enabled: !chosen.isEmpty) { next() }
                .accessibilityIdentifier("make-room-go")
                .padding(.horizontal, 20).padding(.vertical, 10)
                .background(Brand.backdrop)
        }
        .background(Brand.backdrop.ignoresSafeArea())
        .navigationTitle("Make room")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(item: $removal, onDismiss: { Task { chosen = []; await memories.reloadKeepingInsights(); await load() } }) { done in
            NavigationStack { ArchivedRemovalView(done: done, model: model) }
        }
        .confirmationDialog("Which copies first?", isPresented: $choosingPlace, titleVisibility: .visible) {
            ForEach(places) { place in
                Button("\(place.place) · \(place.bytes.fileSize)") { removal = ArchivedOnPhone.completion(for: place) }
            }
        } message: {
            Text("Your picks are saved in more than one place. Each place is checked on its own.")
        }
        .memoryToast($toast)
        .accessibilityIdentifier("memory-make-room")
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Could leave this \(Device.name)").font(.footnote.weight(.semibold)).foregroundStyle(Brand.muted)
            if loading {
                ProgressView().padding(.vertical, 8)
            } else {
                Text(allBytes.fileSize).font(.system(size: 52, weight: .bold, design: .rounded)).foregroundStyle(Brand.ink)
                Text(allCount == 0 ? "Nothing yet. Save something to your drive first, then it can leave this \(Device.name)."
                                   : "\(allCount.formatted()) photos and videos, each with a checked copy\(placeLine).")
                    .font(.footnote).foregroundStyle(Brand.muted)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var placeLine: String {
        let names = Set(rows.flatMap(\.records).map(ArchivedOnPhone.place(of:)))
        return names.count == 1 ? " in \(names.first!)" : ""
    }

    private func rowView(_ row: MemoryRoomRow) -> some View {
        Toggle(isOn: Binding(get: { chosen.contains(row.id) }, set: { on in if on { chosen.insert(row.id) } else { chosen.remove(row.id) } })) {
            HStack(spacing: 14) {
                MemoryPhoto(photoID: row.coverPhotoID)
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.title).font(.callout.weight(.semibold)).foregroundStyle(Brand.ink)
                    Text(detail(row)).font(.footnote).foregroundStyle(Brand.muted)
                }
            }
        }
        .tint(Brand.safe)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .accessibilityIdentifier("make-room-\(row.id)")
    }

    private func detail(_ row: MemoryRoomRow) -> String {
        var parts = ["\(row.records.count.formatted()) items", row.bytes.fileSize]
        if row.protectedStaying > 0 { parts.append("\(row.protectedStaying) protected best stay") } else if let note = row.note { parts.append(note) }
        return parts.joined(separator: " · ")
    }

    private func label(_ text: String) -> some View {
        Text(text.uppercased()).font(.caption.weight(.bold)).tracking(0.6).foregroundStyle(Brand.muted).padding(.top, 6)
    }

    private func next() {
        let found = places
        if found.count == 1, let only = found.first { removal = ArchivedOnPhone.completion(for: only) } else if found.count > 1 { choosingPlace = true }
    }

    private func load() async {
        loading = true
        let only = self.only
        let assets = (snapshot?.assets ?? []).filter { only?.contains($0.id) ?? true }
        let protected = memories.protectedPhotos
        let events = memories.events
        let demo = memories.demo
        rows = await Task.detached(priority: .userInitiated) { () -> [MemoryRoomRow] in
            guard !demo else { return [] }
            let records = (try? InventoryStore.openDefault().archived()) ?? []
            // Only photos still in the library count; their files are checked again before anything goes.
            let present = Set(assets.map(\.id))
            let onPhone = assets.filter { present.contains($0.id) }
            let videos = onPhone.filter { $0.mediaType == PHAssetMediaType.video.rawValue }
            return MemoryRoom.rows(records: records, assets: onPhone, protected: protected, events: events, facts: AssetFacts.all(for: videos))
        }.value
        chosen = chosen.intersection(Set(rows.map(\.id)))
        loading = false
    }
}
