import SwiftUI
import Photos

/// Bring back (mockup screen 8, with the approved sign-off of 2026-12-01): items that are only on the
/// person's drive come back to Apple Photos in full quality, each checked against its fingerprint, and
/// rejoin their child, events, milestones and protection.
struct MemoryBringBackPage: View {
    enum Phase { case ready, running, done }

    let title: String
    let items: [MemoryItem]
    @ObservedObject var memories: MemoriesModel
    @State private var records: [String: ArchivedRecord] = [:]
    @State private var phase = Phase.ready
    @State private var consent = false
    @State private var done = 0
    @State private var back: Set<String> = []
    @State private var problems: [String] = []
    @State private var freeBytes: Int64?
    @State private var wifi = ArchiveWiFi()

    private var bytes: Int64 { items.reduce(0) { $0 + (records[$1.id]?.totalBytes ?? $1.bytes ?? 0) } }
    private var fits: Bool { freeBytes.map { $0 > bytes + 500_000_000 } ?? true }
    private var places: String {
        let names = Set(records.values.map { $0.cloud?.name ?? ($0.driveFileID != nil ? "Google Drive" : $0.folderName) })
        return names.sorted().joined(separator: ", ")
    }
    private var photos: Int { items.filter { $0.media != PHAssetMediaType.video.rawValue }.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.largeTitle.weight(.bold)).foregroundStyle(Brand.ink)
                    Text("\(photos.formatted()) photos · \((items.count - photos).formatted()) videos").font(.subheadline).foregroundStyle(Brand.muted)
                }
                switch phase {
                case .ready, .running:
                    HStack(alignment: .top) {
                        MemoryInfoCard(symbol: "checkmark.circle", title: "Saved in \(places.isEmpty ? "your drive" : places)",
                                       text: "Small previews stay here so you can still look through them. The full-quality photos are safe on your drive.",
                                       green: true)
                        Spacer(minLength: 0)
                        MemoryStatusChip(status: .saved)
                    }
                case .done:
                    HStack(alignment: .top) {
                        MemoryInfoCard(symbol: "checkmark", title: done > 0 ? "They're back" : "Nothing came back",
                                       text: done > 0 ? "\(done.formatted()) \(done == 1 ? "item is" : "items are") on your phone again in full quality. The copies stay in \(places.isEmpty ? "your drive" : places)."
                                                      : "The copies are still safe where they were saved.",
                                       green: done > 0)
                        Spacer(minLength: 0)
                        if done > 0 { MemoryStatusChip(status: .onPhoneAndSaved) }
                    }
                    ForEach(problems, id: \.self) { Text($0).font(.footnote).foregroundStyle(Brand.muted) }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                    ForEach(items, id: \.id) { item in
                        MemoryPhoto(photoID: nil, preview: memories.previewOf[item.id])
                            .aspectRatio(1, contentMode: .fill)
                            .clipped()
                            .memoryMarks(back.contains(item.id) ? .onPhoneAndSaved : .saved, protected: item.isProtected,
                                         video: item.media == PHAssetMediaType.video.rawValue)
                            .animation(.easeInOut(duration: 0.4), value: back.contains(item.id))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .padding(20)
        }
        .accessibilityIdentifier("memory-bring-back")
        .safeAreaInset(edge: .bottom) { footer.padding(.horizontal, 20).padding(.vertical, 10).background(Brand.backdrop) }
        .background(Brand.backdrop.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(phase == .running)
        .task { await load() }
    }

    @ViewBuilder private var footer: some View {
        switch phase {
        case .ready:
            VStack(spacing: 8) {
                Button { consent.toggle() } label: {
                    Label(Self.consentText, systemImage: consent ? "checkmark.square.fill" : "square")
                        .font(.footnote).foregroundStyle(Brand.ink).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(consent ? .isSelected : [])
                .accessibilityIdentifier("bring-back-consent")
                MemoryPrimaryButton(title: fits ? "Bring back" : "Not enough room on this \(Device.name)", systemImage: "arrow.down",
                                    detail: detailLine, enabled: consent && fits && !records.isEmpty) { start() }
                    .accessibilityIdentifier("bring-back-go")
            }
        case .running:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Bringing back").font(.headline)
                    Spacer()
                    Text("\(done.formatted()) of \(items.count.formatted())").font(.system(.headline, design: .rounded))
                }
                ProgressView(value: Double(done), total: Double(max(items.count, 1))).tint(Brand.primary)
                Text("Full quality, from \(places.isEmpty ? "your drive" : places). Keep TidyAway open.")
                    .font(.footnote).foregroundStyle(Brand.muted)
            }
            .padding(16)
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        case .done:
            Label(done > 0 ? "Done" : "Close", systemImage: "checkmark")
                .font(.headline).foregroundStyle(Brand.safe)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Brand.safeTile, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    /// Get back's own sign-off for putting items back in Apple Photos, word for word.
    static let consentText = "I authorize adding these items back to Apple Photos. They use space on this \(Device.name), and the archive copies stay in place."

    private var detailLine: String {
        let free = freeBytes.map { " · you have \($0.fileSize) free" } ?? ""
        return "Full quality · needs \(bytes.fileSize)\(free)"
    }

    private func load() async {
        let wanted = Set(items.compactMap { $0.digest?.lowercased() })
        let found = await Task.detached(priority: .userInitiated) { () -> [String: ArchivedRecord] in
            var newest: [String: ArchivedRecord] = [:]
            for record in (try? InventoryStore.openDefault().archived()) ?? [] where wanted.contains(record.digest.lowercased()) {
                // Newest first already: keep the first seen for each fingerprint.
                if newest[record.digest.lowercased()] == nil { newest[record.digest.lowercased()] = record }
            }
            return newest
        }.value
        var byItem: [String: ArchivedRecord] = [:]
        for item in items { if let digest = item.digest?.lowercased(), let record = found[digest] { byItem[item.id] = record } }
        records = byItem
        let home = URL(fileURLWithPath: NSHomeDirectory())
        freeBytes = (try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
    }

    private func start() {
        guard consent, fits else { return }
        consent = false
        let operation = UUID()
        try? InventoryStore.openDefault().log("Authorized putting back \(records.count) archived item(s) to Apple Photos from Memories (\(operation)), disclosure v1.")
        phase = .running
        UIApplication.shared.isIdleTimerDisabled = true
        let wifiCheck = wifi
        let ordered = items.compactMap { item in records[item.id].map { (item, $0) } }
        Task {
            if PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined {
                _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            }
            var problems: [String] = []
            for (item, record) in ordered {
                do {
                    if let newID = try await ArchiveRestore.toPhotos(record, wifi: wifiCheck) {
                        let store = memories.demo ? nil : try? MemoryStore.openDefault()
                        if let store { _ = try? BringBack.relink(record, newPhotoID: newID, in: store) }
                    }
                    back.insert(item.id)
                    done += 1
                } catch {
                    problems.append(error.localizedDescription)
                }
            }
            try? InventoryStore.openDefault().log("Put back \(operation) finished: \(done) of \(ordered.count) verified.")
            UIApplication.shared.isIdleTimerDisabled = false
            // Each problem once, without file names.
            self.problems = Array(Set(problems)).sorted()
            phase = .done
            await memories.reloadKeepingInsights()
        }
    }
}
