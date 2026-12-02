import SwiftUI
import Photos

extension MemoryStore {
    /// Photos IDs kept as a child's best of a year, with the reason each was picked.
    func keptBest(childID: String, year: Int) throws -> [(photoID: String, reason: String)] {
        try rows("""
            SELECT item.photo_id, best.reason FROM best JOIN item ON item.id = best.item_id
            WHERE best.child_id=? AND best.year=? AND best.status='kept' AND item.photo_id IS NOT NULL ORDER BY item.taken
            """, [.text(childID), .int(Int64(year))]) { (Self.text($0, 0) ?? "", Self.text($0, 1) ?? "") }
    }

    /// Keeps these as the best of a year: each is protected (spec 5.1). One that was kept before and is now
    /// left out stops being protected, unless it is protected for another reason (a milestone, a tap).
    func keepBest(_ picks: [BestPick], childID: String, year: Int) throws {
        let reason = "best-\(year)"
        let before = Set(try keptBest(childID: childID, year: year).map(\.photoID))
        let now = Set(picks.map(\.photoID))
        let found = try items(forPhotos: picks.map { (photoID: $0.photoID, taken: nil as Date?, media: PHAssetMediaType.image.rawValue) })
        try run("DELETE FROM best WHERE child_id=? AND year=?", [.text(childID), .int(Int64(year))])
        for pick in picks {
            guard let item = found[pick.photoID] else { continue }
            try run("INSERT OR REPLACE INTO best(child_id,year,item_id,status,score,reason) VALUES(?,?,?,'kept',?,?)",
                    [.text(childID), .int(Int64(year)), .text(item.id), .real(pick.score), .text(pick.reason)])
            try setProtected(itemID: item.id, true, by: reason)
        }
        for photo in before.subtracting(now) {
            if let item = try item(photoID: photo), item.protectedBy == reason { try setProtected(itemID: item.id, false, by: nil) }
        }
    }
}

/// "Abby's best of 2026" (owner-approved design, 2026-12-01): the picks with their reasons, tap one to swap
/// it for a look-alike or leave it out, then keep them all, which protects them.
struct MemoryBestPage: View {
    let child: MemoryChild
    let year: Int
    let records: [AssetRecord]
    @ObservedObject var memories: MemoriesModel
    @State private var picks: [BestPick] = []
    @State private var alternates: [String: [String]] = [:]
    @State private var swapping: BestPick?
    @State private var loading = true
    @State private var kept = false

    private var thisYear: Int { Calendar.current.component(.year, from: .now) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(child.name)'s best of \(String(year))").font(.largeTitle.weight(.bold)).foregroundStyle(Brand.ink)
                    Text(loading ? "Picking…" : "\(picks.count) picked · tap to swap").font(.subheadline).foregroundStyle(Brand.muted)
                }
                .padding(.horizontal, 20)
                if kept {
                    MemoryInfoCard(symbol: "checkmark.shield", title: "Kept and protected",
                                   text: "They stay on your phone in full quality and are never suggested for deleting.", green: true)
                        .padding(.horizontal, 20)
                }
                if !loading && picks.isEmpty {
                    Text("No pictures to pick from in \(String(year)) yet.").font(.footnote).foregroundStyle(Brand.muted).padding(.horizontal, 20)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                    ForEach(picks, id: \.photoID) { pick in
                        Button { swapping = pick } label: {
                            MemoryPhoto(photoID: pick.photoID)
                                .aspectRatio(1, contentMode: .fill)
                                .clipped()
                                .overlay(alignment: .bottomLeading) {
                                    Text(pick.reason)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Brand.onPhotoGlass)
                                        .padding(.horizontal, 6).padding(.vertical, 3)
                                        .background(Brand.photoGlass.opacity(0.5), in: Capsule())
                                        .padding(5)
                                }
                                .memoryMarks(memories.statusByPhoto[pick.photoID] ?? .onPhone,
                                             protected: kept || memories.protectedPhotos.contains(pick.photoID))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Picture, \(pick.reason). Tap to swap.")
                    }
                }
            }
            .padding(.vertical, 8)
        }
        .accessibilityIdentifier("best-review")
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 6) {
                MemoryPrimaryButton(title: "Keep these \(picks.count)", systemImage: "checkmark.shield", enabled: !picks.isEmpty && !loading) { keep() }
                    .accessibilityIdentifier("best-keep")
                Text("They stay on your phone in full quality and are never suggested for deleting.")
                    .font(.footnote).foregroundStyle(Brand.muted).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
            .background(Brand.backdrop)
        }
        .background(Brand.backdrop.ignoresSafeArea())
        .navigationTitle("Best of \(String(year))")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(item: Binding(get: { swapping.map { SwapRequest(pick: $0) } }, set: { swapping = $0?.pick })) { request in
            MemoryBestSwap(pick: request.pick, alternates: alternates[request.pick.photoID] ?? [],
                           taken: Set(picks.map(\.photoID))) { replacement in
                if let index = picks.firstIndex(where: { $0.photoID == request.pick.photoID }) {
                    if let replacement {
                        picks[index] = BestPick(photoID: replacement, score: request.pick.score, reason: "your pick")
                    } else {
                        picks.remove(at: index)
                    }
                    kept = false
                }
            }
            .presentationDetents([.medium])
        }
    }

    private struct SwapRequest: Identifiable {
        let pick: BestPick
        var id: String { pick.photoID }
    }

    private func load() async {
        let records = self.records
        let insights = memories.insightsForBest
        let childID = child.id
        let demo = memories.demo
        let events = memories.events
        let childPhotos = Set(records.map(\.id))
        let year = self.year
        let result = await Task.detached(priority: .userInitiated) { () -> (picks: [BestPick], alternates: [String: [String]], kept: Bool) in
            var saved: [(photoID: String, reason: String)] = []
            var covers = Set<String>()
            if !demo, let store = try? MemoryStore.openDefault() {
                saved = (try? store.keptBest(childID: childID, year: year)) ?? []
                covers = Set(((try? store.keptMilestonePhotos(childID: childID)) ?? []).compactMap { $0.photoIDs.first })
            }
            let facts = AssetFacts.all(for: records)
            var eventOf: [String: String] = [:]
            for event in events { for id in event.photoIDs { eventOf[id] = event.id } }
            // Look-alike sets give each pick its alternates.
            var alternates: [String: [String]] = [:]
            for series in SmartGrouper.series(in: records, insights: insights) {
                let ids = series.map(\.id)
                for id in ids { alternates[id] = Array(ids.filter { $0 != id }.prefix(3)) }
            }
            if !saved.isEmpty {
                return (saved.map { BestPick(photoID: $0.photoID, score: 0, reason: $0.reason) }, alternates, true)
            }
            let picks = BestOf.pick(BestOf.Input(records: records, insights: insights, facts: facts, milestoneCovers: covers,
                                                 childPhotos: childPhotos, eventOf: eventOf))
            return (picks, alternates, false)
        }.value
        picks = result.picks
        alternates = result.alternates
        kept = result.kept
        loading = false
    }

    private func keep() {
        let chosen = picks
        if !memories.demo {
            let childID = child.id
            let year = self.year
            Task.detached(priority: .userInitiated) {
                guard let store = try? MemoryStore.openDefault() else { return }
                try? store.keepBest(chosen, childID: childID, year: year)
                try? Protection.reload(from: store)
            }
        }
        kept = true
        Task { await memories.reloadKeepingInsights() }
    }
}

/// Swap one pick for a look-alike, or leave it out.
struct MemoryBestSwap: View {
    let pick: BestPick
    let alternates: [String]
    let taken: Set<String>
    let choose: (String?) -> Void
    @Environment(\.dismiss) private var dismiss

    private var offered: [String] { alternates.filter { !taken.contains($0) } }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text(offered.isEmpty ? "No look-alikes for this one." : "Tap one to use it instead.")
                    .font(.callout).foregroundStyle(Brand.muted)
                HStack(spacing: 8) {
                    ForEach(offered, id: \.self) { id in
                        Button { choose(id); dismiss() } label: {
                            MemoryPhoto(photoID: id)
                                .aspectRatio(1, contentMode: .fill)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Use this look-alike")
                    }
                }
                Spacer()
                MemorySoftButton(title: "Leave it out") { choose(nil); dismiss() }
                    .accessibilityIdentifier("best-leave-out")
            }
            .padding(20)
            .background(Brand.backdrop.ignoresSafeArea())
            .navigationTitle("Swap this picture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                }
            }
        }
    }
}
