import Foundation
import SwiftUI

/// Items in a new selection that TidyAway has already archived, so the same thing isn't copied twice
/// by accident. Matched by the Photos item, or by the original's fingerprint when the scan knows it
/// (the same photo saved twice in Photos counts too). Files picked in Files are never matched.
enum ArchiveRepeats {
    /// The earliest saved copy of each item that already has one, by item ID.
    static func find(_ items: [ArchiveItem], in records: [ArchivedRecord]) -> [String: ArchivedRecord] {
        var byPhoto: [String: ArchivedRecord] = [:]
        var byDigest: [String: ArchivedRecord] = [:]
        for record in records.sorted(by: DuplicateCopies.older) {
            if let photo = record.photoID, byPhoto[photo] == nil { byPhoto[photo] = record }
            let key = "\(record.bytes)|\(record.digest.lowercased())"
            if byDigest[key] == nil { byDigest[key] = record }
        }
        var found: [String: ArchivedRecord] = [:]
        for item in items {
            guard case let .photo(id, expected) = item.source else { continue }
            if let record = byPhoto[id] {
                found[item.id] = record
            } else if let expected, let record = byDigest["\(expected.bytes)|\(expected.digest.lowercased())"] {
                found[item.id] = record
            }
        }
        return found
    }

    /// "48 of these are already archived: Google Drive, Nov 22." Places and the latest date, briefly.
    static func summary(_ found: [String: ArchivedRecord]) -> String {
        let count = found.count
        let places = Array(Set(found.values.map(\.folderName))).sorted()
        let shown = places.count > 2 ? "\(places.prefix(2).joined(separator: ", ")) and \(places.count - 2) more" : places.joined(separator: " and ")
        let latest = found.values.map(\.date).max() ?? .now
        let verb = count == 1 ? "One of these is" : "\(count.formatted()) of these are"
        return "\(verb) already archived: \(shown), \(latest.formatted(.dateTime.month(.abbreviated).day()))."
    }
}

/// The same original saved more than once in the archive: one copy stays, the rest are extra.
struct CopyGroup: Identifiable, Equatable {
    /// The first copy made. It is never offered for deleting.
    let keep: ArchivedRecord
    let extras: [ArchivedRecord]
    var id: String { keep.id }
    var extraBytes: Int64 { extras.reduce(0) { $0 + $1.totalBytes } }
}

enum DuplicateCopies {
    /// Oldest first; the ID breaks ties so the copy that stays never changes between looks.
    static func older(_ a: ArchivedRecord, _ b: ArchivedRecord) -> Bool {
        a.date == b.date ? a.id < b.id : a.date < b.date
    }

    /// Two records are the same original when every one of their files has the same size and fingerprint.
    static func key(_ record: ArchivedRecord) -> String {
        record.files.map { "\($0.bytes)|\($0.digest.lowercased())" }.joined(separator: ";")
    }

    /// Every original saved more than once, biggest saving first.
    static func groups(_ records: [ArchivedRecord]) -> [CopyGroup] {
        Dictionary(grouping: records.filter { !$0.digest.isEmpty }, by: key)
            .values
            .filter { $0.count > 1 }
            .map { copies in
                let sorted = copies.sorted(by: older)
                return CopyGroup(keep: sorted[0], extras: Array(sorted.dropFirst()))
            }
            .sorted { $0.extraBytes == $1.extraBytes ? $0.id < $1.id : $0.extraBytes > $1.extraBytes }
    }
}

/// Deletes one archive copy, every file of it, where it is stored. Only for an extra copy the person
/// picked and signed off on, after the copy that stays was checked. Google Drive, OneDrive and Dropbox
/// keep deleted files in their bin for a while; a folder or a drive deletes them for good.
enum ArchiveCopyDeleter {
    static func delete(_ record: ArchivedRecord) async throws {
        for file in record.files {
            if let service = file.cloud, let fileID = file.driveFileID {
                let account = await CloudAccount.shared(service)
                let token = try await account.accessToken()
                switch service {
                case .oneDrive: try await OneDriveClient.delete(fileID, token: token)
                case .dropbox: try await DropboxClient.delete(fileID, token: token)
                }
            } else if let fileID = file.driveFileID {
                let token = try await GoogleDriveAccount.shared.accessToken()
                try await GoogleDriveClient.trash(fileID, token: token)
            } else {
                try await Task.detached(priority: .userInitiated) { try removeFromFolder(file) }.value
            }
        }
    }

    /// A copy in a Files folder or on a drive. Already gone counts as done.
    private static func removeFromFolder(_ file: ArchivedRecord) throws {
        var stale = false
        guard let bookmark = file.folderBookmark,
              let folder = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale) else {
            throw ArchiveProofError.copyMissing
        }
        let active = folder.startAccessingSecurityScopedResource()
        defer { if active { folder.stopAccessingSecurityScopedResource() } }
        let url = folder.appendingPathComponent(file.storedPath)
        var coordinationError: NSError?
        var failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &coordinationError) { target in
            do {
                if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
            } catch { failure = error }
        }
        if let error = coordinationError ?? failure { throw error }
    }
}

/// Get back › Duplicate copies: originals saved more than once, with the extra copies to delete.
struct DuplicateCopiesView: View {
    let reload: () -> Void
    @State private var groups: [CopyGroup] = []
    @State private var picked: Set<String> = []
    @State private var agreed = false
    @State private var working = false
    @State private var done = 0
    @State private var message: String?
    @State private var loaded = false

    private var extras: [ArchivedRecord] { groups.flatMap(\.extras) }
    private var pickedBytes: Int64 { extras.filter { picked.contains($0.id) }.reduce(0) { $0 + $1.totalBytes } }

    static func fullText(count: Int) -> String {
        "I authorize TidyAway to delete \(count.formatted()) extra \(count == 1 ? "copy" : "copies") from the places they are archived. One copy of each item always stays, and TidyAway checks that it is still there before each extra copy goes; if it can't, that extra copy stays too. Google Drive, OneDrive and Dropbox move deleted copies to their bin, where they can usually be restored for about 30 days. Copies in a Files folder, on a drive or on a home server are deleted for good. Nothing in Apple Photos changes."
    }

    var body: some View {
        List {
            if loaded, groups.isEmpty {
                Section {
                    if let message {
                        Text(message).font(.subheadline).accessibilityIdentifier("duplicate-copies-message")
                    }
                    Label("No duplicate copies. Each item is archived once.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Brand.safe)
                        .accessibilityIdentifier("duplicate-copies-none")
                }
            }
            if !groups.isEmpty {
                Section {
                    Text("\(extras.count.formatted()) extra \(extras.count == 1 ? "copy" : "copies") · \(groups.reduce(Int64(0)) { $0 + $1.extraBytes }.fileSize)")
                        .font(.title2.bold())
                        .accessibilityIdentifier("duplicate-copies-summary")
                    Text("These items were archived more than once. The first copy stays; pick the extras to delete.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button(picked.count == extras.count ? "Select none" : "Select all extra copies") {
                        picked = picked.count == extras.count ? [] : Set(extras.map(\.id))
                        agreed = false
                    }
                    .disabled(working)
                    .accessibilityIdentifier("duplicate-copies-select-all")
                }
            }
            ForEach(groups) { group in
                Section(group.keep.name) {
                    row(group.keep, keeping: true)
                    ForEach(group.extras) { extra in
                        Button { toggle(extra) } label: { row(extra, keeping: false) }
                            .buttonStyle(.plain)
                            .disabled(working)
                            .accessibilityAddTraits(picked.contains(extra.id) ? .isSelected : [])
                            .accessibilityIdentifier("duplicate-copy-extra")
                    }
                }
            }
        }
        .navigationTitle("Duplicate copies")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if !groups.isEmpty { bar }
        }
        .interactiveDismissDisabled(working)
        .navigationBarBackButtonHidden(working)
        .onAppear(perform: load)
    }

    private func row(_ record: ArchivedRecord, keeping: Bool) -> some View {
        HStack(spacing: 12) {
            ArchivedThumb(record: record, side: 120)
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(record.folderName).font(.subheadline.weight(.semibold))
                Text("\(record.date.formatted(date: .abbreviated, time: .shortened)) · \(record.totalBytes.fileSize)")
                    .font(.footnote).foregroundStyle(.secondary)
                if keeping {
                    Text("Keeping this one").font(.footnote.weight(.semibold)).foregroundStyle(Brand.safe)
                }
            }
            Spacer(minLength: 0)
            if keeping {
                Image(systemName: "lock.fill").foregroundStyle(Brand.safe).accessibilityLabel("Kept")
            } else {
                Image(systemName: picked.contains(record.id) ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(picked.contains(record.id) ? Brand.primary : Color.secondary)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var bar: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let message {
                Text(message).font(.subheadline).foregroundStyle(Brand.caution)
                    .accessibilityIdentifier("duplicate-copies-message")
            }
            if working {
                ProgressView(value: Double(done), total: Double(max(picked.count, 1))) {
                    Text("Deleting extra copies: \(done) of \(picked.count)")
                }
            } else {
                Text(picked.isEmpty ? "Tap extra copies to select them" : "\(picked.count.formatted()) selected · \(pickedBytes.fileSize)")
                    .font(.subheadline.weight(.semibold))
            }
            if !picked.isEmpty {
                HStack(spacing: 4) {
                    Button { agreed.toggle() } label: {
                        Label("I understand one copy of each stays and the extras are deleted where they're archived.",
                              systemImage: agreed ? "checkmark.square.fill" : "square")
                            .font(.footnote)
                            .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityAddTraits(agreed ? .isSelected : [])
                    .accessibilityIdentifier("duplicate-copies-signoff")
                    InfoButton(title: "What you're agreeing to", text: Self.fullText(count: picked.count))
                }
                Button { Task { await deletePicked() } } label: {
                    Text("Delete \(picked.count.formatted()) extra \(picked.count == 1 ? "copy" : "copies")")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .tint(Brand.primary)
                .disabled(!agreed || working)
                .accessibilityIdentifier("duplicate-copies-delete")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial)
    }

    private func toggle(_ record: ArchivedRecord) {
        if picked.contains(record.id) { picked.remove(record.id) } else { picked.insert(record.id) }
        agreed = false
    }

    private func load() {
        groups = DuplicateCopies.groups((try? InventoryStore.openDefault().archived()) ?? [])
        picked = picked.intersection(Set(extras.map(\.id)))
        loaded = true
    }

    /// For each picked extra: check the copy that stays is still there, then delete the extra and its
    /// record. Anything that can't be checked or deleted stays, with its record.
    private func deletePicked() async {
        guard agreed, !working, !picked.isEmpty else { return }
        working = true
        done = 0
        message = nil
        let store = try? InventoryStore.openDefault()
        let operation = String(UUID().uuidString.prefix(8))
        try? store?.log("Authorized deleting \(picked.count) extra archive copies. One copy of each stays. Operation \(operation).")
        var deleted = 0, keptMissing = 0, failed = 0
        var keeperOK: [String: Bool] = [:]
        for group in groups {
            for extra in group.extras where picked.contains(extra.id) {
                if keeperOK[group.keep.id] == nil {
                    keeperOK[group.keep.id] = await ArchiveProver.stillThere(group.keep)
                }
                if keeperOK[group.keep.id] != true {
                    keptMissing += 1
                } else {
                    do {
                        try await ArchiveCopyDeleter.delete(extra)
                        try? store?.deleteArchived([extra.id])
                        deleted += 1
                    } catch {
                        failed += 1
                    }
                }
                done += 1
            }
        }
        try? store?.log("Operation \(operation) finished: \(deleted) extra copies deleted, \(keptMissing + failed) kept.")
        var notes: [String] = []
        if keptMissing > 0 { notes.append("\(keptMissing) stayed because the copy that stays couldn't be checked.") }
        if failed > 0 { notes.append("\(failed) couldn't be deleted and stayed.") }
        message = deleted > 0 ? (["Deleted \(deleted) extra \(deleted == 1 ? "copy" : "copies")."] + notes).joined(separator: " ")
                              : (notes.isEmpty ? "Nothing was deleted." : notes.joined(separator: " "))
        working = false
        agreed = false
        picked = []
        load()
        reload()
    }
}
