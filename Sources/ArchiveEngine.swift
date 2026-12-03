import Foundation

/// The three verified-copy loops (a Files folder or drive, Google Drive, OneDrive or Dropbox), shared by
/// the Archive tab and, later, Memories. Lifted out of `PhotoArchiveView` with no change in behaviour:
/// the same six copies at once, a record saved as each item finishes, one flush for a drive at the end,
/// and the same progress on `ArchiveRun`. The caller asks for the sign-off, starts the run and shows the result.
@MainActor
enum ArchiveEngine {
    /// Items copied side by side. Photos may be downloading from iCloud while others are written.
    static let copiesAtOnce = 6

    /// What an online copy produced, for the caller to show.
    struct OnlineResult {
        var records: [ArchivedRecord] = []
        /// Item ID to its saved record: only these may be offered for removal.
        var copies: [String: ArchivedRecord] = [:]
        var problems: [String] = []
        var copiedItems: [ArchiveItem] = []
        /// Google Drive only: the folder the files went into.
        var driveFolder: String?
    }

    /// What a copy to a Files folder or drive produced.
    struct FolderResult {
        var successes: [ArchiveReceipt] = []
        /// Every file of every item, so a Live Photo's video and an edit count toward the total.
        var copiedBytes: Int64 = 0
        var problems: [String] = []
        var copies: [String: ArchivedRecord] = [:]
    }

    /// Uploads each item to OneDrive or Dropbox and matches the service's own fingerprint of what it stored.
    /// `subpath` (Memories) places an item in folders inside `folder`, such as "Abby/2026"; both services
    /// address folders by path. With none, every item goes into `folder` as on the Archive tab.
    static func copyToCloud(_ selection: [ArchiveItem], service: CloudService, folder: OnlineFolder,
                            accessToken: @escaping @MainActor () async throws -> String, run: ArchiveRun,
                            subpath: (ArchiveItem) -> String? = { _ in nil }) async -> OnlineResult {
        var result = OnlineResult()
        var pathOf: [String: String] = [:]
        for item in selection { if let path = subpath(item) { pathOf[item.id] = path } }
        func target(_ item: ArchiveItem) -> OnlineFolder {
            guard let path = pathOf[item.id] else { return folder }
            let joined = OnlineFolders.joined(folder, path)
            return OnlineFolder(id: joined, path: joined)
        }
        if service == .oneDrive, !pathOf.isEmpty, let token = try? await accessToken() {
            // OneDrive gets each folder made first, as the Archive tab does for its chosen folder.
            for path in Set(pathOf.values) {
                let joined = OnlineFolders.joined(folder, path)
                try? await OnlineFolders.prepareOneDrive(OnlineFolder(id: joined, path: joined), token: token)
            }
        }
        await withTaskGroup(of: (ArchiveItem, Result<(upload: CloudUpload, parts: [ArchivedPart]), Error>).self) { group in
            var waiting = selection[...]
            var running = 0
            while true {
                while running < copiesAtOnce, !run.stopping, let item = waiting.popFirst() {
                    run.currentID = photoID(item)
                    running += 1
                    let token = try? await accessToken()
                    let place = target(item)
                    group.addTask {
                        guard let token else { return (item, .failure(CloudError.notConnected(service.name))) }
                        return (item, await Result(awaiting: { try await CloudArchive.uploadEvery(item, to: service, token: token, folder: place) }))
                    }
                }
                guard let next = await group.next() else { break }
                let (item, outcome) = next
                running -= 1
                switch outcome {
                case .success(let stored):
                    let uploaded = stored.upload
                    let record = ArchivedRecord(id: UUID().uuidString, name: uploaded.name, folderName: target(item).label(in: OnlinePlace(service)),
                                                bytes: uploaded.fingerprint.bytes, digest: uploaded.fingerprint.digest, date: Date(),
                                                viaHomeServer: false, folderBookmark: nil, driveFileID: uploaded.fileID,
                                                photoID: photoID(item), cloud: service, cloudHash: uploaded.serviceHash,
                                                parts: stored.parts.isEmpty ? nil : stored.parts, subpath: pathOf[item.id])
                    result.records.append(record)
                    result.copiedItems.append(item)
                    run.copied += 1
                    run.bytes += record.totalBytes
                    // Saved as each item finishes, so an interrupted run keeps what it already copied.
                    if saveToStore(record) { result.copies[item.id] = record } else { result.problems.append(notSaved(item)) }
                case .failure(let error):
                    result.problems.append("\(item.name) — \(error.localizedDescription)")
                    run.failed(error)
                }
                run.tried += 1
            }
        }
        return result
    }

    /// Streams each item to Google Drive and checks Drive's own checksum against the original.
    /// `subpath` (Memories) places an item in folders inside the chosen one; each path is looked up or made
    /// once (an existing folder of that name is reused). With none, as on the Archive tab.
    static func copyToGoogleDrive(_ selection: [ArchiveItem], accessToken: @escaping @MainActor () async throws -> String,
                                  run: ArchiveRun, subpath: (ArchiveItem) -> String? = { _ in nil }) async -> OnlineResult {
        var result = OnlineResult()
        do {
            let chosen = OnlineFolders.chosen(.google)
            let folderID = chosen.isRoot ? try await GoogleDriveClient.archiveFolder(token: try await accessToken()) : chosen.id
            result.driveFolder = folderID
            var pathOf: [String: String] = [:]
            for item in selection { if let path = subpath(item) { pathOf[item.id] = path } }
            var folders: [String: OnlineFolder] = [:]
            for path in Set(pathOf.values).sorted() {
                var parent = chosen
                for part in path.split(separator: "/").map(String.init) {
                    parent = try await OnlineFolders.create(part, in: parent, place: .google, token: try await accessToken())
                }
                folders[path] = parent
            }
            await withTaskGroup(of: (ArchiveItem, Result<(fileID: String, fingerprint: ArchiveFingerprint, parts: [ArchivedPart]), Error>).self) { group in
                var waiting = selection[...]
                var running = 0
                while true {
                    while running < copiesAtOnce, !run.stopping, let item = waiting.popFirst() {
                        run.currentID = photoID(item)
                        running += 1
                        // A fresh token per item; each item streams straight from Photos or Files to
                        // Drive in small pieces, so no full copy needs room on this iPhone.
                        let token = try? await accessToken()
                        let target = pathOf[item.id].flatMap { folders[$0]?.id } ?? folderID
                        group.addTask {
                            guard let token else { return (item, .failure(GoogleDriveError.notConnected)) }
                            return (item, Result { try GoogleDriveClient.streamUploadEvery(item, folderID: target, token: token) })
                        }
                    }
                    guard let next = await group.next() else { break }
                    let (item, outcome) = next
                    running -= 1
                    do {
                        let uploaded = try outcome.get()
                        let place = pathOf[item.id].flatMap { folders[$0] } ?? chosen
                        let record = ArchivedRecord(id: UUID().uuidString, name: item.name,
                                                    folderName: place.label(in: .google), bytes: uploaded.fingerprint.bytes,
                                                    digest: uploaded.fingerprint.digest, date: Date(),
                                                    viaHomeServer: false, folderBookmark: nil, driveFileID: uploaded.fileID,
                                                    photoID: photoID(item), parts: uploaded.parts.isEmpty ? nil : uploaded.parts,
                                                    subpath: pathOf[item.id])
                        result.records.append(record)
                        result.copiedItems.append(item)
                        run.copied += 1
                        run.bytes += record.totalBytes
                        // Saved as each item finishes, so an interrupted run keeps what it already copied.
                        if saveToStore(record) { result.copies[item.id] = record } else { result.problems.append(notSaved(item)) }
                    } catch {
                        result.problems.append("\(item.name) — \(error.localizedDescription)")
                        run.failed(error)
                    }
                    run.tried += 1
                }
            }
        } catch {
            result.problems.append(error.localizedDescription)
        }
        return result
    }

    /// Copies each item into a Files folder, a drive or a home server, reads it back, then flushes the drive once.
    /// `saveRecord` is the archive list; tests pass their own so nothing reaches the app's store.
    /// `subpath` (Memories) places an item in folders inside the picked one, such as "TidyAway/Abby/2026".
    /// The record keeps the bookmark of the picked folder plus that path (owner, 2026-12-01: "Picked folder
    /// plus path"). The Archive tab passes none, so its copies go straight into the picked folder as before.
    /// `flush` is the drive's write-out at the end; tests pass one that fails to prove nothing becomes deletable.
    static func copyToFolder(_ selection: [ArchiveItem], destination: URL, home: Bool, wifi: ArchiveWiFi?,
                             run: ArchiveRun, subpath: (ArchiveItem) -> String? = { _ in nil },
                             saveRecord: (ArchivedRecord) -> Bool = saveToStore,
                             flush: @escaping @Sendable (URL, URL) throws -> Void = { try VerifiedArchive.flushDrive($0, in: $1) }) async -> FolderResult {
        var result = FolderResult()
        let bookmark = bookmark(for: destination)
        let check: ArchiveWiFi? = home ? wifi : nil
        var pathOf: [String: String] = [:]
        for item in selection { if let path = subpath(item) { pathOf[item.id] = path } }
        // The picked folder's access covers every folder inside it, so it is held for the whole run.
        let holdsScope = !pathOf.isEmpty && destination.startAccessingSecurityScopedResource()
        defer { if holdsScope { destination.stopAccessingSecurityScopedResource() } }
        // Each folder is made once, before any copy starts, so copies side by side never race to make it.
        var folders: [String: Result<URL, Error>] = [:]
        for path in Set(pathOf.values) { folders[path] = Result { try subfolder(path, in: destination) } }
        await withTaskGroup(of: (ArchiveItem, Result<(receipt: ArchiveReceipt, parts: [ArchivedPart]), Error>).self) { group in
            var waiting = selection[...]
            var running = 0
            while true {
                while running < copiesAtOnce, !run.stopping, let item = waiting.popFirst() {
                    run.currentID = photoID(item)
                    running += 1
                    let target: Result<URL, Error> = pathOf[item.id].map { folders[$0] ?? .failure(ArchiveError.unavailable) } ?? .success(destination)
                    group.addTask { (item, Result { try VerifiedArchive.copyEvery(item, to: try target.get(), wifi: check, flush: false) }) }
                }
                guard let next = await group.next() else { break }
                let (item, outcome) = next
                running -= 1
                switch outcome {
                case let .success(stored):
                    let receipt = stored.receipt
                    result.successes.append(receipt)
                    let record = ArchivedRecord(id: UUID().uuidString, name: receipt.url.lastPathComponent,
                                                folderName: destination.lastPathComponent, bytes: receipt.fingerprint.bytes,
                                                digest: receipt.fingerprint.digest, date: Date(),
                                                viaHomeServer: home, folderBookmark: bookmark, photoID: photoID(item),
                                                parts: stored.parts.isEmpty ? nil : stored.parts, subpath: pathOf[item.id])
                    run.copied += 1
                    run.bytes += record.totalBytes
                    result.copiedBytes += record.totalBytes
                    // Saved as each item finishes, so an interrupted run keeps what it already copied.
                    if saveRecord(record) { result.copies[item.id] = record } else { result.problems.append(notSaved(item)) }
                case let .failure(error):
                    result.problems.append("\(item.name) — \(error.localizedDescription)")
                    run.failed(error)
                }
                run.tried += 1
            }
        }
        // One flush for the whole batch. Until the drive confirms it, nothing may be deleted.
        if let last = result.successes.last {
            // Shown on the copy screen, since a large drive can take a while to finish writing.
            run.phase = "Making sure the drive saved everything…"
            let flushed = await Task.detached(priority: .userInitiated) {
                (try? flush(last.url, destination)) != nil
            }.value
            if !flushed {
                result.copies = [:]
                result.problems.append("The drive didn't confirm it saved everything, so nothing can be deleted yet. The copies are on the drive; check them from the drive panel.")
            }
        }
        return result
    }

    /// Makes the folders of `path` inside `root` (already being accessed). Each part must be a plain name:
    /// nothing empty, hidden, "." or "..", so a copy can never land outside the picked folder.
    static func subfolder(_ path: String, in root: URL) throws -> URL {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains(":") }) else {
            throw ArchiveError.missingFile
        }
        let folder = parts.reduce(root) { $0.appendingPathComponent($1, isDirectory: true) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func photoID(_ item: ArchiveItem) -> String? {
        if case let .photo(id, _) = item.source { return id }
        return nil
    }

    /// Adds the record to the archive list (Get back) and keeps a thumbnail of the photo.
    static func saveToStore(_ record: ArchivedRecord) -> Bool {
        let saved = (try? InventoryStore.openDefault().saveArchived([record])) != nil
        if saved, let id = record.photoID { ArchiveThumbnails.rememberSoon([id]) }
        return saved
    }

    private static func notSaved(_ item: ArchiveItem) -> String {
        "\(item.name) — Copied, but it couldn't be added to Get back, so its original stays on this \(Device.name)."
    }

    /// Lets the Archived tab reopen the folder later without asking the user to pick it again.
    private static func bookmark(for folder: URL) -> Data? {
        let active = folder.startAccessingSecurityScopedResource()
        defer { if active { folder.stopAccessingSecurityScopedResource() } }
        return try? folder.bookmarkData()
    }
}
