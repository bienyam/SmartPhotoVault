import SwiftUI
import Photos

/// More types › Live Photos › Make stills. Each Live Photo keeps a short video next to the photo;
/// a still keeps the photo and drops the video. Biggest saving first, nothing pre-selected.
/// Free: pick any number one by one. Pro: one tap picks them all. Every batch has the usual sign-off,
/// then TidyAway adds the stills, checks them, and Apple confirms deleting the Live Photos.
struct LiveStillsView: View {
    @ObservedObject var model: DashboardModel
    @EnvironmentObject private var pro: ProStore
    @State private var shared: Set<String> = []
    @State private var made: [String: String] = MadeStills.all()
    @State private var picked: Set<String> = []
    @State private var agreed = false
    @State private var working = false
    @State private var done = 0
    @State private var total = 0
    @State private var message: String?
    @State private var notes: [String] = []
    @State private var result: RemovedResult?
    @State private var offer: ProOffer?
    @State private var preview: PreviewRequest?
    @State private var task: Task<Void, Never>?
    @State private var ratingTrigger = 0
    /// Worked out when the results, the Shared Library check or the made stills change, not on every redraw.
    @State private var summary = LiveStillSummary(candidates: [])

    static let source = "Live Photos made into stills"

    /// The last check, kept current as items are deleted.
    private var records: [AssetRecord] { model.rescue?.snapshot.assets ?? [] }
    private var ready: [LiveStillCandidate] { summary.ready }
    private var staying: [LiveStillCandidate] { summary.candidates.filter { !$0.ready && $0.skip != .stillMade } }
    /// Stills already made whose Live Photo is still here: removal was cancelled or didn't finish.
    private var waiting: [LiveStillCandidate] { summary.candidates.filter { $0.skip == .stillMade } }
    private var chosen: [LiveStillCandidate] { ready.filter { picked.contains($0.id) } }
    private var chosenBytes: Int64 { LiveStillSummary.saving(of: chosen) }
    private var waitingBytes: Int64 { LiveStillSummary.saving(of: waiting) }
    private var allPicked: Bool { !ready.isEmpty && chosen.count == ready.count }
    private var canPickAll: Bool { LiveStillRules.canPickAll(pro: pro.allows(.allLiveStills)) }

    private let columns = [GridItem(.adaptive(minimum: 76), spacing: 8)]

    var body: some View {
        List {
            Group {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(summary.readyCount.formatted()) · \(summary.readyBytes.fileSize)")
                            .font(.title2.bold()).monospacedDigit()
                            .accessibilityIdentifier("live-total")
                        ShortLine(text: "Keep the photo. Drop the video.",
                                  info: "Each Live Photo keeps a short video next to the photo. A still keeps the photo, with its date, place and albums, and drops the video.",
                                  font: .subheadline, color: .secondary)
                    }
                    if ready.count > 1 { pickAllRow }
                }
                if !waiting.isEmpty {
                    Section("Stills made") {
                        Text(waitingLine)
                            .font(.subheadline)
                            .accessibilityIdentifier("live-waiting")
                    }
                }
                if working {
                    Section {
                        ProgressView(value: Double(done), total: Double(max(total, 1))) {
                            Text("Making stills: \(done) of \(total)")
                        }
                        Button("Stop") { task?.cancel() }
                            .accessibilityIdentifier("live-stop")
                    }
                }
                if !notes.isEmpty {
                    Section { ForEach(notes, id: \.self) { Text($0).font(.footnote) } }
                }
                if ready.isEmpty && waiting.isEmpty {
                    Text(summary.candidates.isEmpty ? "No Live Photos in the last check." : "Nothing to turn into a still right now.")
                        .foregroundStyle(.secondary)
                } else if !ready.isEmpty {
                    Section {
                        Label("Tap to pick. Hold to look.", systemImage: "hand.tap")
                            .font(.footnote).foregroundStyle(.secondary)
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(ready) { tile($0) }
                        }
                        .padding(.vertical, 4)
                    } header: {
                        Text("Biggest saving first")
                    }
                }
                if !staying.isEmpty {
                    Section {
                        ForEach(staying) { item in
                            HStack(spacing: 12) {
                                AssetThumbnail(assetID: item.id)
                                Text(item.skip?.reason ?? "").font(.subheadline).foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    } header: {
                        Text("Staying as they are")
                    } footer: {
                        ShortLine(text: "Favorites and shared ones stay.", info: "Favorites and protected photos always stay. Live Photos in an iCloud Shared Library stay too, because deleting one removes it for everyone; check those yourself in Photos.")
                    }
                }
            }
            .hiddenBehindPreview(preview != nil)
        }
        .navigationTitle("Live Photos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                InfoButton(title: "Live Photos", text: "PhotoKit can't take the video out of a Live Photo. So TidyAway adds a new still photo made from it, with the same date, place, albums and hidden setting, checks it is in Photos, and then asks Photos to delete the Live Photo. An edited Live Photo keeps its edited look. Live Photos whose original is only in iCloud need to be downloaded in Photos first. The Live Photos wait in Recently Deleted for 30 days.")
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !chosen.isEmpty || (!waiting.isEmpty && !working) {
                bar.hiddenBehindPreview(preview != nil)
            }
        }
        .fullScreenCover(item: $preview) { request in
            PhotoPreview(title: "Live Photos", items: ready.map(\.record), request: request,
                         selectable: Set(ready.map(\.id)), notes: [:],
                         selected: $picked, changed: { agreed = false })
        }
        .sheet(item: $result, onDismiss: { ratingTrigger += 1 }) { RescueResultView(result: $0) }
        .proSheet($offer, pro: pro)
        .asksForRating(when: ratingTrigger)
        .onAppear(perform: load)
        .onDisappear { task?.cancel() }
        .onChange(of: picked) { message = nil }
        .onChange(of: records.count) { refresh() }
        .onChange(of: shared) { refresh() }
        .onChange(of: made) { refresh() }
    }

    /// Pro: one tap picks every Live Photo. Free: the same row with the PRO badge opens the half sheet.
    private var pickAllRow: some View {
        Button {
            if canPickAll {
                picked = allPicked ? [] : Set(ready.map(\.id))
                agreed = false
            } else {
                offer = ProOffer(id: "live-stills", title: "Turn all Live Photos into stills",
                                 what: "turns every Live Photo into a still in one tap, keeping each photo and dropping its short video.",
                                 found: "\(ready.count.formatted()) Live Photos could save \(summary.readyBytes.fileSize). Choosing them one at a time stays free.",
                                 symbol: "livephoto.slash")
            }
        } label: {
            HStack {
                Text(allPicked ? "Deselect all" : "Turn all \(ready.count.formatted()) into stills")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if !canPickAll { ProBadge() }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .tint(Brand.primary)
        .disabled(working)
        .accessibilityIdentifier("live-all")
    }

    private func tile(_ item: LiveStillCandidate) -> some View {
        let on = picked.contains(item.id)
        return VStack(spacing: 4) {
            ZStack(alignment: .topLeading) {
                AssetThumbnail(assetID: item.id)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(on ? Brand.primary : Color.clear, lineWidth: 3))
                Image(systemName: "livephoto")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.5), radius: 2)
                    .padding(4)
                    .accessibilityHidden(true)
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(on ? Brand.primary : .white)
                    .shadow(color: .black.opacity(0.4), radius: 2)
                    .frame(width: 64, height: 64, alignment: .bottomTrailing)
                    .padding(-2)
                    .accessibilityHidden(true)
            }
            Text(item.edited ? "\(item.savingBytes.fileSize) · edited" : item.savingBytes.fileSize)
                .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
        .onTapGesture { toggle(item.id) }
        .onLongPressGesture { preview = PreviewRequest(assetID: item.id) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.edited ? "Live Photo, edited, saves " + item.savingBytes.fileSize : "Live Photo, saves " + item.savingBytes.fileSize)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : [.isButton])
        .accessibilityAction(named: "Look at it") { preview = PreviewRequest(assetID: item.id) }
        .accessibilityIdentifier("live-\(item.id)")
    }

    /// What's chosen, the sign-off, and the one button. With nothing chosen, it finishes stills
    /// already made by deleting their Live Photos.
    private var bar: some View {
        let finishing = chosen.isEmpty
        let count = finishing ? waiting.count : chosen.count
        let bytes = finishing ? waitingBytes : chosenBytes
        return VStack(alignment: .leading, spacing: 10) {
            if let message {
                Text(message).font(.subheadline).foregroundStyle(Brand.caution)
                    .accessibilityIdentifier("removal-message")
            }
            Text(Self.barLine(finishing: finishing, count: count, bytes: bytes))
                .font(.subheadline.weight(.semibold))
            HStack(alignment: .center, spacing: 4) {
                Button { agreed.toggle() } label: {
                    Label(RemovalDisclosure.shortLine, systemImage: agreed ? "checkmark.square.fill" : "square")
                        .font(.footnote)
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(.borderless)
                .accessibilityAddTraits(agreed ? .isSelected : [])
                .accessibilityIdentifier("signoff")
                InfoButton(title: "What you're agreeing to", text: LiveStillDisclosure.full(count: count))
            }
            Button {
                if finishing { removeWaiting() } else { makeStills() }
            } label: {
                Group {
                    if working { ProgressView() } else {
                        Text(Self.buttonTitle(finishing: finishing, count: count, bytes: bytes))
                    }
                }
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .tint(Brand.primary)
            .disabled(!agreed || working)
            .accessibilityIdentifier("live-make")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial)
    }

    private var waitingLine: String {
        let count: Int = waiting.count
        let stills: String = count == 1 ? "still is" : "stills are"
        let photos: String = count == 1 ? "Photo" : "Photos"
        return "\(count.formatted()) \(stills) in Photos. Delete the Live \(photos) to get \(waitingBytes.fileSize) back."
    }

    static func barLine(finishing: Bool, count: Int, bytes: Int64) -> String {
        let number: String = count.formatted()
        if finishing {
            let stills: String = count == 1 ? "still" : "stills"
            return "\(number) \(stills) made · \(bytes.fileSize) to get back"
        }
        return "\(number) selected · saves \(bytes.fileSize)"
    }

    static func buttonTitle(finishing: Bool, count: Int, bytes: Int64) -> String {
        let number: String = count.formatted()
        if finishing {
            let photos: String = count == 1 ? "Photo" : "Photos"
            return "Delete \(number) Live \(photos)"
        }
        let stills: String = count == 1 ? "still" : "stills"
        return "Make \(number) \(stills) · saves \(bytes.fileSize)"
    }

    private func toggle(_ id: String) {
        guard !working else { return }
        if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
        agreed = false
    }

    private func refresh() {
        summary = LiveStillRules.summary(records, shared: shared, made: made)
        picked = picked.intersection(Set(summary.ready.map(\.id)))
    }

    private func load() {
        // Forget stills for Live Photos that are gone.
        MadeStills.keep(only: Set(records.map(\.id)))
        made = MadeStills.all()
        refresh()
        guard !model.isDemo else { return }
        let ids = records.filter(LiveStillRules.isLive).map(\.id)
        Task {
            shared = await Task.detached(priority: .userInitiated) { LiveStillMaker.sharedLibraryIDs(ids) }.value
            picked = picked.subtracting(shared)
        }
    }

    /// Adds a still for each chosen Live Photo and checks it, then asks Photos to delete the Live
    /// Photos whose still is in place. A Live Photo whose still couldn't be made stays.
    private func makeStills() {
        let batch = chosen
        guard agreed, !working, !batch.isEmpty else { return }
        if model.isDemo {
            message = "Sample data. Nothing was changed."
            return
        }
        working = true
        done = 0
        total = batch.count
        notes = []
        message = nil
        let log = try? InventoryStore.openDefault()
        try? log?.log("Authorized turning \(batch.count) Live Photo(s) into stills. Disclosure v2.")
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task {
            defer { UIApplication.shared.isIdleTimerDisabled = false }
            var madeIDs: [String] = []
            var left = 0
            for item in batch {
                if Task.isCancelled { break }
                do {
                    let still = try await LiveStillMaker.makeStill(item.id)
                    MadeStills.add(original: item.id, still: still)
                    madeIDs.append(item.id)
                } catch {
                    left += 1
                    notes.append(error.localizedDescription)
                }
                done += 1
            }
            notes = Array(Set(notes)).sorted()
            let madeBytes = LiveStillSummary.saving(of: batch.filter { madeIDs.contains($0.id) })
            try? log?.log("Made \(madeIDs.count) still(s) from Live Photos (\(madeBytes.fileSize) of video); \(left) left as they were.")
            made = MadeStills.all()
            picked = []
            working = false
            if !madeIDs.isEmpty { await remove(madeIDs, bytes: madeBytes) }
        }
    }

    /// Stills already made; their Live Photos are still here.
    private func removeWaiting() {
        guard agreed, !working, !waiting.isEmpty else { return }
        let ids = waiting.map(\.id)
        let bytes = waitingBytes
        Task { await remove(ids, bytes: bytes) }
    }

    /// Every still is checked again first: a Live Photo is deleted only while its still is in Photos.
    private func remove(_ ids: [String], bytes: Int64) async {
        let stills = MadeStills.all()
        let present = ids.filter { id in
            guard let still = stills[id] else { return false }
            return (try? LiveStillMaker.verify(still)) != nil
        }
        guard !present.isEmpty else {
            message = "The stills couldn't be found in Photos, so the Live Photos stay."
            return
        }
        let presentBytes = present.count == ids.count ? bytes
            : LiveStillSummary.saving(of: summary.candidates.filter { present.contains($0.id) })
        working = true
        let outcome = await model.removeItems(present, bytes: presentBytes, from: Self.source)
        working = false
        agreed = false
        switch outcome {
        case let .removed(count, removed):
            MadeStills.keep(only: Set(records.map(\.id)).subtracting(present))
            made = MadeStills.all()
            result = RemovedResult(count: count, bytes: removed)
        case .cancelled:
            message = "Cancelled. The stills are in Photos and the Live Photos stay until you delete them."
        case .sample:
            message = "Sample data. Nothing was removed."
        case .blocked(let reason):
            message = reason
        }
    }
}
