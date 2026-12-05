import SwiftUI
import Photos

/// One choice under "What to save" (mockup Save sheet): this event, this year, or a child's every year.
struct MemorySaveScope: Identifiable, Equatable {
    let id: String
    let symbol: String
    let title: String
    /// "Lake weekend", "All of 2026", "Abby, every year".
    let detail: String
    let photoIDs: [String]
}

/// Save to my drive (mockup screen 7, with the approved changes of 2026-12-01): what, where (every existing
/// destination), the exact folders, the unchecked sign-off, then the shipped copy-and-check run.
struct MemorySaveSheet: View {
    typealias Destination = PhotoArchiveView.Destination
    enum Phase { case choosing, copying, done }

    let scopes: [MemorySaveScope]
    let snapshot: ScanSnapshot?
    @ObservedObject var memories: MemoriesModel
    var onMakeRoom: (() -> Void)? = nil
    @EnvironmentObject private var pro: ProStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var run = ArchiveRun()
    @ObservedObject private var google = GoogleDriveAccount.shared
    @ObservedObject private var oneDrive = CloudAccount.oneDrive
    @ObservedObject private var dropbox = CloudAccount.dropbox
    @State private var scopeID: String?
    @State private var kind: Destination?
    @State private var folder: URL?
    @State private var check: FolderCheck?
    @State private var picking = false
    @State private var consent = false
    @State private var showFullText = false
    @State private var phase = Phase.choosing
    @State private var archivedBytes: Int64 = 0
    @State private var prepared: Prepared?
    @State private var preparing = false
    @State private var copied = 0
    @State private var problems: [String] = []
    @State private var offer: ProOffer?
    @State private var wifi = ArchiveWiFi()

    /// The items ready to copy, their folders, and what was left out and why.
    struct Prepared {
        let items: [ArchiveItem]
        let paths: [String: String]
        let bytes: Int64
        let alreadySaved: Int
        let notYet: Int
    }

    private var scope: MemorySaveScope? { scopes.first { $0.id == scopeID } ?? scopes.first }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch phase {
                    case .choosing: choosing
                    case .copying: ArchiveProgressView(run: run, usesDrive: kind == .drive)
                    case .done: done
                    }
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) { footer.padding(.horizontal, 20).padding(.top, 10).background(Brand.backdrop) }
            .background(Brand.backdrop.ignoresSafeArea())
            .navigationTitle("Save to my drive")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if phase != .copying {
                        Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                    }
                }
            }
        }
        .interactiveDismissDisabled(phase == .copying)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { use(url) }
        }
        .task { await refresh() }
        .onChange(of: scopeID) { _, _ in Task { await prepare() } }
        .onChange(of: kind) { _, _ in Task { await prepare() } }
        .proSheet($offer, pro: pro)
        .accessibilityIdentifier("memory-save")
    }

    // MARK: Choosing

    @ViewBuilder private var choosing: some View {
        label("What to save")
        VStack(spacing: 0) {
            ForEach(Array(scopes.enumerated()), id: \.element.id) { index, option in
                if index > 0 { Divider().overlay(Brand.hairline) }
                Button { scopeID = option.id; consent = false } label: {
                    MemoryOption(symbol: option.symbol, title: option.title, subtitle: subtitle(option), selected: scope?.id == option.id)
                }
                .buttonStyle(.plain)
            }
        }
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

        label("Where")
        VStack(spacing: 0) {
            ForEach(Array(Destination.offered.enumerated()), id: \.element) { index, place in
                if index > 0 { Divider().overlay(Brand.hairline) }
                Button { choose(place) } label: {
                    MemoryOption(symbol: place.icon, title: place.title, subtitle: status(of: place), selected: kind == place)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("save-where-\(String(describing: place))")
            }
        }
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        if let kind, needsSignIn(kind) {
            MemorySoftButton(title: "Connect \(kind.title)", systemImage: "person.badge.key") { Task { await connect(kind) } }
        }
        if let problem = check?.problem {
            MemoryInfoCard(symbol: "exclamationmark.circle", title: "This folder can't be used", text: problem)
        }

        if let prepared, !prepared.paths.isEmpty, ready { folderCard(prepared) }
        if let prepared {
            if prepared.alreadySaved > 0 {
                Text("\(prepared.alreadySaved.formatted()) already saved, so they're skipped.").font(.footnote).foregroundStyle(Brand.muted)
            }
            if prepared.notYet > 0 {
                Text("\(prepared.notYet.formatted()) can't be saved yet (slo-mo, edited videos or RAW).").font(.footnote).foregroundStyle(Brand.muted)
            }
            allowanceLine(prepared)
        } else if preparing {
            ProgressView().frame(maxWidth: .infinity)
        }
        if ready, let prepared, !prepared.items.isEmpty { signOff(prepared) }
    }

    private func folderCard(_ prepared: Prepared) -> some View {
        let paths = Array(Set(prepared.paths.values)).sorted()
        return VStack(alignment: .leading, spacing: 8) {
            Label("You will find them here in \(placeName)", systemImage: "folder")
                .font(.caption).foregroundStyle(Brand.onNavy.opacity(0.75))
            ForEach(paths.prefix(4), id: \.self) { path in
                Text(path + "/").font(.system(.subheadline, design: .monospaced).weight(.semibold)).foregroundStyle(Brand.navyAccent)
            }
            if paths.count > 4 {
                Text("and \(paths.count - 4) more folders").font(.caption).foregroundStyle(Brand.onNavy.opacity(0.75))
            }
            Text(explanation(paths) + " Plain folders you can open without TidyAway.")
                .font(.caption).foregroundStyle(Brand.onNavy.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.navy, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func allowanceLine(_ prepared: Prepared) -> some View {
        switch ProStore.archiveAllowance(used: archivedBytes, selection: prepared.bytes, unlocked: pro.allows(.unlimitedArchive)) {
        case .unlimited:
            EmptyView()
        case .fits(let left):
            Text("On the free plan, this uses \(prepared.bytes.fileSize) of your first 5 GB (\(left.fileSize) left).")
                .font(.footnote).foregroundStyle(Brand.muted)
        case .over:
            Button { offer = .archive(.unlimitedArchive) } label: {
                HStack(spacing: 6) {
                    Text("The first 5 GB are free. Saving more than that is part of").font(.footnote).foregroundStyle(Brand.muted)
                    ProBadge()
                }
            }
            .buttonStyle(.plain)
        }
    }

    /// The Archive tab's own sign-off, word for word (ACTION_AUTHORIZATION.md, Copy to cloud storage).
    private func signOff(_ prepared: Prepared) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Button { consent.toggle() } label: {
                Label(consentLine(prepared.items.count), systemImage: consent ? "checkmark.square.fill" : "square")
                    .font(.footnote)
                    .foregroundStyle(Brand.ink)
                    .multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(consent ? .isSelected : [])
            .accessibilityIdentifier("save-consent")
            Button { showFullText = true } label: { Image(systemName: "info.circle").foregroundStyle(Brand.primary) }
                .accessibilityLabel("Full wording")
                .popover(isPresented: $showFullText) {
                    Text(consentText).font(.footnote).padding().presentationCompactAdaptation(.popover)
                }
        }
        .padding(14)
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(consent ? Brand.primary : Brand.cardEdge, lineWidth: 1.5))
    }

    // MARK: Done

    @ViewBuilder private var done: some View {
        VStack(spacing: 12) {
            MemoryDoneMark().padding(.top, 20)
            Text(copied > 0 ? "Saved, and every copy checked" : "Nothing was saved")
                .font(.title2.weight(.bold)).foregroundStyle(Brand.ink)
            if copied > 0 {
                Text("\(copied.formatted()) \(copied == 1 ? "item is" : "items are") now in \(placeName) and still on your phone.")
                    .font(.callout).foregroundStyle(Brand.muted)
                MemoryStatusChip(status: .onPhoneAndSaved)
            }
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
        if let prepared, copied > 0 { folderCard(prepared) }
        ForEach(problems, id: \.self) { Text($0).font(.footnote).foregroundStyle(Brand.muted) }
    }

    // MARK: Footer

    @ViewBuilder private var footer: some View {
        VStack(spacing: 4) {
            switch phase {
            case .choosing:
                let count = prepared?.items.count ?? 0
                MemoryPrimaryButton(title: count == 0 ? "Nothing to save" : "Save \(count.formatted()) \(count == 1 ? "item" : "items")",
                                    systemImage: "arrow.up", enabled: canSave) { start() }
                    .accessibilityIdentifier("save-go")
                Text("Just a copy. Your phone keeps it all.")
                    .font(.footnote).foregroundStyle(Brand.muted).frame(maxWidth: .infinity)
            case .copying:
                Text("Keep TidyAway open. Your photos stay on your phone.")
                    .font(.footnote).foregroundStyle(Brand.muted).frame(maxWidth: .infinity, minHeight: 44)
            case .done:
                MemoryPrimaryButton(title: "Done") { dismiss() }
                if copied > 0, let onMakeRoom {
                    Button("Make room now") { dismiss(); onMakeRoom() }
                        .font(.callout.weight(.semibold)).foregroundStyle(Brand.primary).frame(maxWidth: .infinity, minHeight: 46)
                }
            }
        }
        .padding(.bottom, 10)
    }

    // MARK: State

    private var ready: Bool {
        guard let kind else { return false }
        switch kind {
        case .google: return google.connected
        case .oneDrive: return oneDrive.connected
        case .dropbox: return dropbox.connected
        default: return folder != nil && check?.problem == nil
        }
    }

    private var canSave: Bool {
        guard consent, ready, let prepared, !prepared.items.isEmpty else { return false }
        if case .over = ProStore.archiveAllowance(used: archivedBytes, selection: prepared.bytes, unlocked: pro.allows(.unlimitedArchive)) {
            return false
        }
        return true
    }

    private var placeName: String {
        switch kind {
        case .google: "Google Drive"
        case .oneDrive: "OneDrive"
        case .dropbox: "Dropbox"
        default: folder?.lastPathComponent ?? "your folder"
        }
    }

    private func subtitle(_ option: MemorySaveScope) -> String {
        let waiting = option.photoIDs.filter { (memories.statusByPhoto[$0] ?? .onPhone) == .onPhone }.count
        let left = "\(waiting.formatted()) to go"
        return option.detail.isEmpty ? left : "\(option.detail) · \(left)"
    }

    private func status(of place: Destination) -> String {
        switch place {
        case .google: return google.connected ? "Connected" + (google.email.map { " · \($0)" } ?? "") : "Not set up yet"
        case .oneDrive: return oneDrive.connected ? "Connected" : "Not set up yet"
        case .dropbox: return dropbox.connected ? "Connected" : "Not set up yet"
        case .drive: return kind == .drive && folder != nil ? folder!.lastPathComponent : (SavedDrive.load()?.name ?? "Pick it in Files")
        default: return kind == place && folder != nil ? folder!.lastPathComponent : "Pick a folder"
        }
    }

    private func needsSignIn(_ place: Destination) -> Bool {
        switch place {
        case .google: !google.connected
        case .oneDrive: !oneDrive.connected
        case .dropbox: !dropbox.connected
        default: false
        }
    }

    private func label(_ text: String) -> some View {
        Text(text.uppercased()).font(.caption.weight(.bold)).tracking(0.6).foregroundStyle(Brand.muted).padding(.top, 6)
    }

    private func explanation(_ paths: [String]) -> String {
        let family = paths.contains { $0.contains("/\(ArchiveLayout.family)/") || $0.hasPrefix("\(ArchiveLayout.family)/") }
        if paths.count == 1 {
            return family ? "Photos with more than one child, or none, are saved once, in Family." : "One folder for this year."
        }
        return "Each child gets a folder, and each event or milestone a folder inside its year." + (family ? " Photos with more than one child are saved once, in Family." : "")
    }

    private func consentLine(_ count: Int) -> String {
        let items = "\(count.formatted()) \(count == 1 ? "item" : "items")"
        switch kind {
        case .google: return "I authorize copying \(items) to Google Drive (\(google.email ?? ""))."
        case .oneDrive: return "I authorize copying \(items) to OneDrive (\(oneDrive.name ?? "OneDrive"))."
        case .dropbox: return "I authorize copying \(items) to Dropbox (\(dropbox.name ?? "Dropbox"))."
        default: return "I authorize copying \(items) to \(folder?.lastPathComponent ?? "this folder")."
        }
    }

    private var consentText: String {
        switch kind {
        case .google: "I authorize copying these items to Google Drive (\(google.email ?? "")), in \(OnlineFolders.chosen(.google).shown(in: .google)). Source items stay where they are and this step frees no space."
        case .oneDrive: "I authorize copying these items to OneDrive (\(oneDrive.name ?? "OneDrive")), in \(OnlineFolders.chosen(.oneDrive).shown(in: .oneDrive)). Source items stay where they are and this step frees no space."
        case .dropbox: "I authorize copying these items to Dropbox (\(dropbox.name ?? "Dropbox")), in \(OnlineFolders.chosen(.dropbox).shown(in: .dropbox)). Source items stay where they are and this step frees no space."
        default: "I authorize copying these items to this folder. Files providers may download selected files and sync these copies. Source items stay where they are and this step frees no space."
        }
    }

    // MARK: Actions

    private func choose(_ place: Destination) {
        consent = false
        kind = place
        folder = nil
        check = nil
        switch place {
        case .google, .oneDrive, .dropbox:
            break
        case .drive:
            if let saved = SavedDrive.load(), let status = DriveStatus.read(saved) { use(status.url) } else { picking = true }
        default:
            picking = true
        }
    }

    private func use(_ url: URL) {
        folder = url
        check = nil
        if kind == .drive { SavedDrive.remember(url) }
        Task {
            check = await Task.detached(priority: .userInitiated) { FolderCheck.run(on: url) }.value
            await prepare()
        }
    }

    private func connect(_ place: Destination) async {
        switch place {
        case .google: await google.connect()
        case .oneDrive: await oneDrive.connect()
        case .dropbox: await dropbox.connect()
        default: break
        }
        await prepare()
    }

    private func refresh() async {
        archivedBytes = await Task.detached(priority: .userInitiated) { (try? InventoryStore.openDefault().archivedBytes()) ?? 0 }.value
        await prepare()
    }

    /// Works out the items, their folders and what is skipped, off the main thread.
    private func prepare() async {
        guard let scope, let snapshot else { return }
        preparing = true
        defer { preparing = false }
        let statuses = memories.statusByPhoto
        let inTidyAway: Bool = {
            switch kind {
            case .google, .oneDrive, .dropbox: return false
            default: return folder.map { $0.lastPathComponent.caseInsensitiveCompare(ArchiveLayout.root) != .orderedSame } ?? true
            }
        }()
        let placements = await memories.placements(for: scope.photoIDs)
        let records = snapshot.assets.filter { Set(scope.photoIDs).contains($0.id) }
        prepared = await Task.detached(priority: .userInitiated) { () -> Prepared in
            let saved = records.filter { (statuses[$0.id] ?? .onPhone) != .onPhone }
            let waiting = records.filter { (statuses[$0.id] ?? .onPhone) == .onPhone }
            let ready = waiting.filter(SmartGrouper.canArchive)
            var names: [String: String] = [:]
            PHAsset.fetchAssets(withLocalIdentifiers: ready.map(\.id), options: nil).enumerateObjects { asset, _, _ in
                names[asset.localIdentifier] = VerifiedArchive.primary(for: asset)?.originalFilename
            }
            let items = ready.compactMap { record -> ArchiveItem? in
                guard let name = names[record.id] else { return nil }
                return ArchiveItem(id: record.id, name: name, source: .photo(record.id, expected: ArchivePlan.primaryFingerprint(of: record)),
                                   size: record.displayBytes > 0 ? record.displayBytes : nil,
                                   expectedParts: ArchivePlan.partFingerprints(of: record))
            }
            let paths = ArchiveLayout.paths(for: placements.filter { id, _ in items.contains { $0.id == id } }, inTidyAway: inTidyAway)
            return Prepared(items: items, paths: paths, bytes: ready.reduce(0) { $0 + $1.displayBytes },
                            alreadySaved: saved.count, notYet: waiting.count - items.count)
        }.value
    }

    private func start() {
        guard canSave, let prepared, let kind else { return }
        consent = false
        let operation = UUID()
        guard (try? InventoryStore.openDefault().log("Authorized archive copy (\(operation)) from Memories, disclosure v1, \(prepared.items.count) items.")) != nil else {
            problems = ["The app could not save your authorization. Try again."]
            return
        }
        phase = .copying
        run.start(prepared.items.count)
        UIApplication.shared.isIdleTimerDisabled = true
        let paths = prepared.paths
        Task {
            let started = Date()
            var problems: [String] = []
            var copiedCount = 0
            switch kind {
            case .google:
                let result = await ArchiveEngine.copyToGoogleDrive(prepared.items, accessToken: { try await google.accessToken() }, run: run,
                                                                   subpath: { paths[$0.id] })
                problems = result.problems
                copiedCount = result.records.count
            case .oneDrive, .dropbox:
                let service: CloudService = kind == .oneDrive ? .oneDrive : .dropbox
                let account = CloudAccount.shared(service)
                let result = await ArchiveEngine.copyToCloud(prepared.items, service: service, folder: OnlineFolders.chosen(OnlinePlace(service)),
                                                             accessToken: { try await account.accessToken() }, run: run, subpath: { paths[$0.id] })
                problems = result.problems
                copiedCount = result.records.count
            default:
                guard let folder else { break }
                let result = await ArchiveEngine.copyToFolder(prepared.items, destination: folder, home: kind == .home, wifi: wifi, run: run,
                                                              subpath: { paths[$0.id] })
                problems = result.problems
                copiedCount = result.successes.count
            }
            try? InventoryStore.openDefault().log("Archive copy (\(operation)) from Memories completed. Verified \(copiedCount) of \(prepared.items.count) items in \(PhotoArchiveView.seconds(since: started)).")
            UIApplication.shared.isIdleTimerDisabled = false
            self.problems = problems
            copied = copiedCount
            phase = .done
            await memories.reloadKeepingInsights()
        }
    }
}
