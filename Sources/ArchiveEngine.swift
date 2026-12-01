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
    static func copyToCloud(_ selection: [ArchiveItem], service: CloudService, folder: OnlineFolder,
                            accessToken: @escaping @MainActor () async throws -> String, run: ArchiveRun) async -> OnlineResult {
        var result = OnlineResult()
        await withTaskGroup(of: (ArchiveItem, Result<(upload: CloudUpload, parts: [ArchivedPart]), Error>).self) { group in
            var waiting = selection[...]
            var running = 0
            while true {
                while running < copiesAtOnce, !run.stopping, let item = waiting.popFirst() {
                    run.currentID = photoID(item)
                    running += 1
                    let token = try? await accessToken()
                    group.addTask {
                        guard let token else { return (item, .failure(CloudError.notConnected(service.name))) }
                        return (item, await Result(awaiting: { try await CloudArchive.uploadEvery(item, to: service, token: token, folder: folder) }))
                    }
                }
                guard let next = await group.next() else { break }
                let (item, outcome) = next
                running -= 1
                switch outcome {
                case .success(let stored):
                    let uploaded = stored.upload
                    let record = ArchivedRecord(id: UUID().uuidString, name: uploaded.name, folderName: folder.label(in: OnlinePlace(service)),
                                                bytes: uploaded.fingerprint.bytes, digest: uploaded.fingerprint.digest, date: Date(),
                                                viaHomeServer: false, folderBookmark: nil, driveFileID: uploaded.fileID,
                                                photoID: photoID(item), cloud: service, cloudHash: uploaded.serviceHash,
                                                parts: stored.parts.isEmpty ? nil : stored.parts)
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
    static func copyToGoogleDrive(_ selection: [ArchiveItem], accessToken: @escaping @MainActor () async throws -> String,
                                  run: ArchiveRun) async -> OnlineResult {
        var result = OnlineResult()
        do {
            let chosen = OnlineFolders.chosen(.google)
            let folderID = chosen.isRoot ? try await GoogleDriveClient.archiveFolder(token: try await accessToken()) : chosen.id
            result.driveFolder = folderID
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
                        group.addTask {
                            guard let token else { return (item, .failure(GoogleDriveError.notConnected)) }
                            return (item, Result { try GoogleDriveClient.streamUploadEvery(item, folderID: folderID, token: token) })
                        }
                    }
                    guard let next = await group.next() else { break }
                    let (item, outcome) = next
                    running -= 1
                    do {
                        let uploaded = try outcome.get()
                        let record = ArchivedRecord(id: UUID().uuidString, name: item.name,
                                                    folderName: chosen.label(in: .google), bytes: uploaded.fingerprint.bytes,
                                                    digest: uploaded.fingerprint.digest, date: Date(),
                                                    viaHomeServer: false, folderBookmark: nil, driveFileID: uploaded.fileID,
                                                    photoID: photoID(item), parts: uploaded.parts.isEmpty ? nil : uploaded.parts)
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
    /// `flush` is the drive's write-out at the end; tests pass one that fails to prove nothing becomes deletable.
    static func copyToFolder(_ selection: [ArchiveItem], destination: URL, home: Bool, wifi: ArchiveWiFi?,
                             run: ArchiveRun, saveRecord: (ArchivedRecord) -> Bool = saveToStore,
                             flush: @escaping @Sendable (URL, URL) throws -> Void = { try VerifiedArchive.flushDrive($0, in: $1) }) async -> FolderResult {
        var result = FolderResult()
        let bookmark = bookmark(for: destination)
        let check: ArchiveWiFi? = home ? wifi : nil
        await withTaskGroup(of: (ArchiveItem, Result<(receipt: ArchiveReceipt, parts: [ArchivedPart]), Error>).self) { group in
            var waiting = selection[...]
            var running = 0
            while true {
                while running < copiesAtOnce, !run.stopping, let item = waiting.popFirst() {
                    run.currentID = photoID(item)
                    running += 1
                    group.addTask { (item, Result { try VerifiedArchive.copyEvery(item, to: destination, wifi: check, flush: false) }) }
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
                                                parts: stored.parts.isEmpty ? nil : stored.parts)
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
