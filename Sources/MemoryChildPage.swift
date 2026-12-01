import SwiftUI
import Photos
import SQLite3

/// A milestone as the child page shows it.
struct MemoryMilestone: Identifiable, Equatable, Sendable {
    let id: String
    let childID: String
    var title: String
    let date: Date?
    let status: MemoryDecision
    let coverPhotoID: String?
    let reason: String?
    /// The rule that suggested it; nil when the parent made it by hand.
    var ruleID: String? = nil
}

extension MemoryStore {
    /// A child's milestones that are kept or waiting for an answer, oldest first. Turned-down ones never show.
    func milestones(childID: String) throws -> [MemoryMilestone] {
        try rows("""
            SELECT m.id, m.child_id, m.title, m.date, m.status, m.reason,
              (SELECT item.photo_id FROM item WHERE item.id = m.cover_item),
              (SELECT item.photo_id FROM milestone_item mi JOIN item ON item.id = mi.item_id
                 WHERE mi.milestone_id = m.id AND item.photo_id IS NOT NULL LIMIT 1),
              m.rule
            FROM milestone m WHERE m.child_id=? AND m.status != 'rejected' ORDER BY COALESCE(m.date, m.created)
            """, [.text(childID)]) { s in
            MemoryMilestone(id: Self.text(s, 0) ?? "", childID: Self.text(s, 1) ?? "", title: Self.text(s, 2) ?? "",
                            date: Self.date(s, 3), status: MemoryDecision(rawValue: Self.text(s, 4) ?? "") ?? .suggested,
                            coverPhotoID: Self.text(s, 6) ?? Self.text(s, 7), reason: Self.text(s, 5), ruleID: Self.text(s, 8))
        }
    }

    func renameChild(_ id: String, to name: String, birthDate: Date) throws {
        try run("UPDATE child SET name=?, birth_date=? WHERE id=?", [.text(name), .real(birthDate.timeIntervalSince1970), .text(id)])
    }
}

/// A child's page, the heart of the Vault (mockup screen 3): their photo and age, milestones, then each year
/// with its protected best and where it lives.
struct MemoryChildPage: View {
    let summary: MemoryChildSummary
    let snapshot: ScanSnapshot?
    @ObservedObject var memories: MemoriesModel
    @EnvironmentObject private var pro: ProStore
    @State private var milestones: [MemoryMilestone] = []
    @State private var viewing: ViewerRequest?
    @State private var editing = false
    @State private var offer: ProOffer?
    @State private var reviewing: [MemoryMilestone]?
    @State private var saving: [MemorySaveScope]?

    struct ViewerRequest: Identifiable {
        let id = UUID()
        let who: String
        let slides: [MemorySlide]
        let intro: (small: String, big: String)?
        let start: Int
        let play: Bool
    }

    private var child: MemoryChild { summary.child }
    private var calendar: Calendar { .current }
    private var thisYear: Int { calendar.component(.year, from: .now) }

    private var records: [AssetRecord] {
        (snapshot?.assets ?? []).filter { summary.photoIDs.contains($0.id) }
            .sorted { ($0.createdAt ?? .distantPast, $0.id) > ($1.createdAt ?? .distantPast, $1.id) }
    }

    private var years: [(year: Int, records: [AssetRecord])] {
        var byYear = Dictionary(grouping: records.filter { $0.createdAt != nil }) { calendar.component(.year, from: $0.createdAt!) }
        // A year whose photos are all on the drive still shows, so they can be brought back.
        for item in summary.awayItems { if let year = item.year, byYear[year] == nil { byYear[year] = [] } }
        return byYear.map { ($0.key, $0.value) }.sorted { $0.year > $1.year }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero
                milestonesSection
                ForEach(years, id: \.year) { entry in yearBlock(entry.year, entry.records) }
                VStack(alignment: .leading, spacing: 18) {
                    MemoryInfoCard(symbol: "checkmark.shield", title: "Protected best",
                                   text: "\(child.name)'s milestones and the favorites you pick stay on your phone in full quality. They are never suggested for deleting, unless you say otherwise.")
                    MemoryInfoCard(symbol: "lock", title: "Private, on this \(Device.name)",
                                   text: "\(child.name)'s page, name and birth date live only on this \(Device.name). The photos go nowhere except the copies you choose to save to your own drive.",
                                   green: true)
                }
                .padding(20)
                .padding(.bottom, 20)
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(Brand.backdrop.ignoresSafeArea())
        .navigationTitle(child.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { editing = true } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("Change \(child.name)'s page")
                    .accessibilityIdentifier("child-more")
            }
        }
        .task(id: child.id) { await loadMilestones() }
        .fullScreenCover(item: $viewing) { request in
            MemoryViewer(who: request.who, slides: request.slides, intro: request.intro, start: request.start, play: request.play)
                .environmentObject(pro)
        }
        .sheet(isPresented: $editing) { MemoryChildEdit(child: child) }
        .sheet(isPresented: Binding(get: { saving != nil }, set: { if !$0 { saving = nil } })) {
            MemorySaveSheet(scopes: saving ?? [], snapshot: snapshot, memories: memories).environmentObject(pro)
        }
        .sheet(item: Binding(get: { reviewing.map { ReviewList(items: $0) } }, set: { reviewing = $0?.items }),
               onDismiss: { Task { await loadMilestones() } }) { list in
            MilestoneReview(milestones: list.items, children: [child], demo: memories.demo).environmentObject(pro)
        }
        .proSheet($offer, pro: pro)
        .accessibilityIdentifier("vault")
    }

    // MARK: Hero

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            MemoryPhoto(photoID: summary.coverPhotoID)
            LinearGradient(stops: [.init(color: Brand.photoGlass.opacity(0.35), location: 0), .init(color: .clear, location: 0.3),
                                   .init(color: Brand.photoGlass.opacity(0.82), location: 1)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 4) {
                Text(child.name).font(.system(size: 46, weight: .bold))
                if let age = ChildAge.text(born: child.birthDate, at: .now) {
                    Text(age).font(.title3.weight(.semibold))
                }
                Text("\(summary.photos.formatted()) photos · \(summary.videos.formatted()) videos · born \(child.birthDate.formatted(.dateTime.month(.abbreviated).day().year()))")
                    .font(.footnote).opacity(0.85)
                Button { play(year: thisYear) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill").foregroundStyle(Brand.primary)
                        Text("Play \(child.name)'s \(String(thisYear))").font(.callout.weight(.bold)).foregroundStyle(Brand.navy)
                        ProBadge()
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 46)
                    .background(Brand.onViewer.opacity(0.94), in: Capsule())
                }
                .padding(.top, 10)
                .accessibilityIdentifier("child-play")
            }
            .foregroundStyle(Brand.onPhotoGlass)
            .padding(20)
        }
        .frame(height: 430)
        .clipped()
    }

    // MARK: Milestones

    @ViewBuilder private var milestonesSection: some View {
        let kept = milestones.filter { $0.status == .confirmed }.count
        let waiting = milestones.filter { $0.status == .suggested }.count
        HStack(alignment: .firstTextBaseline) {
            Text("Milestones").font(.title2.weight(.bold)).foregroundStyle(Brand.ink)
            Spacer()
            Text(waiting > 0 ? "\(kept) kept · \(waiting) to look at" : "\(kept) kept").font(.footnote).foregroundStyle(Brand.muted)
        }
        .padding(.horizontal, 20)
        .padding(.top, 26)
        .padding(.bottom, 10)
        if milestones.isEmpty {
            Text("Milestones you keep appear here, each protected on your phone.")
                .font(.footnote).foregroundStyle(Brand.muted)
                .padding(.horizontal, 20)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(milestones) { milestone in
                        Button { open(milestone) } label: { MemoryMilestoneCard(milestone: milestone, child: child) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    private struct ReviewList: Identifiable {
        let items: [MemoryMilestone]
        var id: String { items.map(\.id).joined() }
    }

    private func open(_ milestone: MemoryMilestone) {
        if milestone.status == .suggested {
            let waiting = milestones.filter { $0.status == .suggested }
            let start = waiting.firstIndex { $0.id == milestone.id } ?? 0
            reviewing = Array(waiting[start...] + waiting[..<start])
            return
        }
        let kept = milestones.filter { $0.status == .confirmed }
        let slides = kept.map { item in
            MemorySlide(id: item.id, photoID: item.coverPhotoID, title: item.title, meta: meta(item.date), status: status(item.coverPhotoID))
        }
        guard let start = kept.firstIndex(where: { $0.id == milestone.id }) else { return }
        viewing = ViewerRequest(who: "\(child.name)'s milestones", slides: slides, intro: ("Protected best", "\(child.name)'s milestones"),
                                start: start, play: false)
    }

    // MARK: Years

    private func yearBlock(_ year: Int, _ items: [AssetRecord]) -> some View {
        var tally = MemoryTally()
        for record in items { tally.add(memories.statusByPhoto[record.id] ?? .onPhone) }
        let away = summary.awayItems.filter { $0.year == year }
        for _ in away { tally.add(.saved) }
        let protectedCount = items.filter { memories.protectedPhotos.contains($0.id) }.count
        let line = [ChildAge.yearSpan(born: child.birthDate, year: year), "\(items.count.formatted()) photos",
                    protectedCount > 0 ? "\(protectedCount) protected best" : nil].compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(year)).font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(Brand.ink)
                    Text(line).font(.footnote).foregroundStyle(Brand.muted)
                }
                Spacer()
                MemoryStatusChip(status: tally.chip)
            }
            .padding(.horizontal, 20)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                ForEach(Array(items.prefix(6).enumerated()), id: \.element.id) { position, record in
                    Button { show(year: year, items: items, start: position) } label: {
                        MemoryPhoto(photoID: record.id)
                            .aspectRatio(1, contentMode: .fill)
                            .clipped()
                            .memoryMarks(memories.statusByPhoto[record.id] ?? .onPhone, protected: memories.protectedPhotos.contains(record.id),
                                         video: record.mediaType == PHAssetMediaType.video.rawValue)
                    }
                    .buttonStyle(.plain)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if tally.onPhone > 0 {
                    Button {
                        saving = [MemorySaveScope(id: "child-year", symbol: "calendar", title: "This year",
                                                  detail: "\(child.name)'s \(String(year))", photoIDs: items.map(\.id)),
                                  MemorySaveScope(id: "child", symbol: "person", title: "\(child.name), every year", detail: "Every year",
                                                  photoIDs: Array(summary.photoIDs))]
                    } label: {
                        Label("Save to my drive", systemImage: "arrow.up")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Brand.ink)
                            .padding(.horizontal, 18).frame(height: 44)
                            .background(Brand.surface, in: Capsule())
                    }
                    .accessibilityIdentifier("child-year-\(year)-save")
                }
                if year == thisYear || pro.allows(.bestOfEveryYear) {
                    NavigationLink { MemoryBestPage(child: child, year: year, records: items, memories: memories) } label: {
                        Label("Best of \(String(year))", systemImage: "star")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Brand.ink)
                            .padding(.horizontal, 18).frame(height: 44)
                            .background(Brand.surface, in: Capsule())
                    }
                    .accessibilityIdentifier("child-year-\(year)-best")
                } else {
                    Button { offer = .memories(.bestOfEveryYear) } label: {
                        HStack(spacing: 6) {
                            Label("Best of \(String(year))", systemImage: "star")
                            ProBadge()
                        }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Brand.ink)
                        .padding(.horizontal, 18).frame(height: 44)
                        .background(Brand.surface, in: Capsule())
                    }
                    .accessibilityIdentifier("child-year-\(year)-best")
                }
                NavigationLink(value: MemoryChildYear(childID: child.id, name: child.name, year: year, photoIDs: items.map(\.id), tally: tally, awayItems: away)) {
                    Text("See all")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Brand.ink)
                        .padding(.horizontal, 18).frame(height: 44)
                        .background(Brand.surface, in: Capsule())
                }
                .accessibilityIdentifier("child-year-\(year)-all")
            }
            .padding(.horizontal, 20)
            }
        }
        .padding(.top, 26)
    }

    // MARK: Viewer

    private func show(year: Int, items: [AssetRecord], start: Int) {
        viewing = ViewerRequest(who: "\(child.name)'s \(String(year))", slides: slides(items), intro: intro(year),
                                start: start, play: false)
    }

    private func play(year: Int) {
        guard pro.allows(.playTheYear) else {
            offer = .memories(.playTheYear)
            return
        }
        let items = years.first { $0.year == year }?.records ?? records
        viewing = ViewerRequest(who: "\(child.name)'s \(String(year))", slides: slides(items), intro: intro(year), start: 0, play: true)
    }

    private func intro(_ year: Int) -> (small: String, big: String) {
        let span = ChildAge.yearSpan(born: child.birthDate, year: year).map { $0.prefix(1).lowercased() + $0.dropFirst() } ?? ""
        return ("\(child.name)\(span.isEmpty ? "" : " · \(span)")", "\(child.name)'s \(String(year))")
    }

    private func slides(_ items: [AssetRecord]) -> [MemorySlide] {
        let events = memories.events
        return items.reversed().map { record in
            let event = events.first { $0.photoIDs.contains(record.id) }?.group.title
            let title = event ?? (record.createdAt?.formatted(.dateTime.month(.wide).day()) ?? "")
            return MemorySlide(id: record.id, photoID: record.id, title: title, meta: meta(record.createdAt), status: status(record.id))
        }
    }

    /// "Jan 18, 2026 · Abby, 1 yr 4 mos" (mockup viewer caption).
    private func meta(_ date: Date?) -> String {
        guard let date else { return child.name }
        let day = date.formatted(.dateTime.month(.abbreviated).day().year())
        guard let age = ChildAge.text(born: child.birthDate, at: date) else { return day }
        return "\(day) · \(child.name), \(age)"
    }

    private func status(_ photoID: String?) -> MemoryStatus {
        photoID.flatMap { memories.statusByPhoto[$0] } ?? (photoID == nil ? .saved : .onPhone)
    }

    private func loadMilestones() async {
        guard !memories.demo else {
            milestones = memories.milestones.filter { $0.childID == child.id }
            return
        }
        let id = child.id
        milestones = await Task.detached(priority: .userInitiated) {
            (try? MemoryStore.openDefault().milestones(childID: id)) ?? []
        }.value
    }
}

/// A child's year, opened from "See all" on the child page.
struct MemoryChildYear: Hashable {
    let childID: String
    let name: String
    let year: Int
    let photoIDs: [String]
    let tally: MemoryTally
    var awayItems: [MemoryItem] = []

    static func == (a: Self, b: Self) -> Bool { a.childID == b.childID && a.year == b.year }
    func hash(into hasher: inout Hasher) { hasher.combine(childID); hasher.combine(year) }
}

/// A milestone card (mockup: 158 pt wide, photo, title, date and age). A suggested one has a dashed edge.
struct MemoryMilestoneCard: View {
    let milestone: MemoryMilestone
    let child: MemoryChild

    private var suggested: Bool { milestone.status == .suggested }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MemoryPhoto(photoID: milestone.coverPhotoID)
                .frame(height: 150)
                .clipped()
                .overlay(alignment: .topLeading) {
                    Group {
                        if suggested {
                            Label("Suggested", systemImage: "sparkle")
                                .foregroundStyle(Brand.chipText)
                                .background(Brand.chipBack, in: Capsule())
                        } else {
                            Label("Protected", systemImage: "checkmark.shield")
                                .foregroundStyle(Brand.onPhotoGlass)
                                .background(Brand.photoGlass.opacity(0.42), in: Capsule())
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .labelStyle(.titleAndIcon)
                    .padding(8)
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(suggested && MilestoneRules.isGuess(milestone.ruleID) ? "\(milestone.title)?" : milestone.title)
                    .font(.callout.weight(.bold)).foregroundStyle(Brand.ink).lineLimit(2)
                if let line = dateLine { Text(line).font(.caption).foregroundStyle(Brand.muted) }
                if suggested { Text("Tap to decide").font(.caption.weight(.semibold)).foregroundStyle(Brand.primary) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .frame(width: 158)
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            if suggested {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Brand.primary, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var dateLine: String? {
        guard let date = milestone.date else { return nil }
        let day = date.formatted(.dateTime.month(.abbreviated).day().year())
        guard let age = ChildAge.text(born: child.birthDate, at: date) else { return day }
        return "\(day) · \(age)"
    }
}

/// Change a child's name or birth date, or remove their page (mockup: the … button).
struct MemoryChildEdit: View {
    let child: MemoryChild
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var birth: Date
    @State private var confirmRemove = false

    init(child: MemoryChild) {
        self.child = child
        _name = State(initialValue: child.name)
        _birth = State(initialValue: child.birthDate)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("First name", text: $name)
                    DatePicker("Birth date", selection: $birth, in: ...Date.now, displayedComponents: .date)
                } footer: {
                    Text("Folders already saved keep the name they were saved with. New saves use the new name.")
                }
                Section {
                    Button("Remove \(child.name)'s page") { confirmRemove = true }
                        .foregroundStyle(Brand.primary)
                } footer: {
                    Text("Only the page goes. Every photo stays in Photos, and saved copies stay on your drive.")
                }
            }
            .navigationTitle(child.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let trimmed = name.trimmingCharacters(in: .whitespaces)
                        let id = child.id
                        let day = Calendar.current.startOfDay(for: birth)
                        if !trimmed.isEmpty { try? MemoryStore.openDefault().renameChild(id, to: String(trimmed.prefix(20)), birthDate: day) }
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("Remove \(child.name)'s page?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Remove page") {
                    try? MemoryStore.openDefault().deleteChild(child.id)
                    dismiss()
                }
                Button("Keep it", role: .cancel) {}
            } message: {
                Text("Milestones and picks for \(child.name) are removed from this \(Device.name). No photo is deleted.")
            }
        }
        .tint(Brand.primary)
    }
}
