import Photos
import CryptoKit
import Foundation

/// Scans the library. Fast: a metadata pass first, then only items that could be exact duplicates
/// (or match an archived copy) are read in full; the rest are only checked to be on this iPhone.
/// Several items are read at once; Photos delivers streamed resource bytes.
actor DuplicateScanner {
    /// Albums found by the last completed scan (your own, shared and synced), for the Archive album filter.
    private(set) var lastAlbums: [AlbumInfo] = []
    /// Counts and durations of the last completed scan, for the Activity log.
    private(set) var lastStats = ScanStats()

    /// Items read or checked at the same time.
    static let itemsAtOnce = 5

    func scan(progress: @escaping @Sendable (Int, Int) async -> Void) async throws -> [AssetRecord] {
        try await scanProgressively(progress: progress, partial: nil)
    }

    /// Reads the biggest things first and hands back what it has found every couple of seconds, so
    /// the Free up tab fills in within moments instead of waiting for the whole library.
    /// `previous` is the last saved scan: an unchanged item keeps its fingerprints instead of being
    /// read again. `archivedSizes` are the sizes of files TidyAway has archived.
    func scanProgressively(progress: @escaping @Sendable (Int, Int) async -> Void,
                           partial: (@Sendable ([AssetRecord]) async -> Void)?,
                           previous: [AssetRecord] = [],
                           archivedSizes: Set<Int64> = []) async throws -> [AssetRecord] {
        try Task.checkCancellation()
        let started = Date()
        var stats = ScanStats()
        let fetched = PHAsset.fetchAssets(with: nil)
        var assets: [PHAsset] = []
        assets.reserveCapacity(fetched.count)
        fetched.enumerateObjects { asset, _, _ in assets.append(asset) }
        var burstFrameCounts: [String: Int] = [:]
        var albums: [AlbumInfo] = []
        var albumsByAsset: [String: [String]] = [:]
        lastAlbums = []
        let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        for index in 0..<collections.count {
            try Task.checkCancellation()
            let collection = collections.object(at: index)
            albums.append(AlbumInfo(id: collection.localIdentifier, title: collection.localizedTitle ?? "Untitled album"))
            PHAsset.fetchAssets(in: collection, options: nil).enumerateObjects { asset, _, _ in
                albumsByAsset[asset.localIdentifier, default: []].append(collection.localIdentifier)
            }
        }
        let sortedAlbums = albums.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }

        // 1. Metadata only: files, the sizes Photos reports, subtypes, bursts, albums. No file is read.
        var entries: [ScanEntry] = []
        entries.reserveCapacity(assets.count)
        for asset in assets {
            try Task.checkCancellation()
            let resources = PHAssetResource.assetResources(for: asset)
            let files = resources.map { ScanMetadata.File(type: $0.type.rawValue, size: Self.reportedSize(of: [$0])) }
            var frames: Int?
            if let burst = asset.burstIdentifier {
                if let known = burstFrameCounts[burst] {
                    frames = known
                } else {
                    // The default fetch returns one photo per burst; count the hidden frames too.
                    let options = PHFetchOptions()
                    options.includeAllBurstAssets = true
                    let count = PHAsset.fetchAssets(withBurstIdentifier: burst, options: options).count
                    burstFrameCounts[burst] = count
                    frames = count
                }
            }
            var record = AssetRecord(id: asset.localIdentifier,
                                     filename: resources.first?.originalFilename ?? "Untitled asset",
                                     mediaType: asset.mediaType.rawValue,
                                     favorite: asset.isFavorite,
                                     createdAt: asset.creationDate,
                                     resources: [],
                                     issue: nil,
                                     isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                                     subtypes: asset.mediaSubtypes.rawValue,
                                     animated: asset.playbackStyle == .imageAnimated,
                                     burstID: asset.burstIdentifier,
                                     burstFrames: frames,
                                     pixelWidth: asset.pixelWidth,
                                     pixelHeight: asset.pixelHeight,
                                     hasLocation: asset.location != nil,
                                     albumIDs: albumsByAsset[asset.localIdentifier] ?? [],
                                     latitude: asset.location.map { PlaceArea.rounded($0.coordinate.latitude) },
                                     longitude: asset.location.map { PlaceArea.rounded($0.coordinate.longitude) })
            record.modifiedAt = asset.modificationDate
            let metadata = ScanMetadata(id: asset.localIdentifier, mediaType: asset.mediaType.rawValue,
                                        modifiedAt: asset.modificationDate, files: files)
            entries.append(ScanEntry(record: record, metadata: metadata, resources: resources,
                                     videoSeconds: asset.mediaType == .video ? asset.duration : 0,
                                     pixels: asset.pixelWidth * asset.pixelHeight))
        }
        // Biggest first, now that sizes are known; the old guess (longest video, most pixels) breaks ties.
        entries.sort(by: ScanEntry.biggestFirst)

        // 2. Decide what to read in full.
        let toRead = FastScanPlan.itemsToRead(entries.map(\.metadata), archivedSizes: archivedSizes)
        let before = Dictionary(previous.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let jobs: [ScanJob] = entries.map { entry in
            if entry.resources.isEmpty { return .noFiles }
            guard toRead.contains(entry.metadata.id) else { return .check }
            if let kept = FastScanPlan.reusable(before[entry.metadata.id], for: entry.metadata) { return .reuse(kept) }
            return .read
        }
        stats.items = entries.count
        stats.listSeconds = Date().timeIntervalSince(started)
        let reading = Date()

        // 3. Read or check several items at once; report progress a few times a second.
        var found = [AssetRecord?](repeating: nil, count: entries.count)
        var done = 0
        var throttle = ProgressThrottle()
        var lastPartial = Date()
        await progress(0, entries.count)
        try await withThrowingTaskGroup(of: (Int, AssetRecord).self) { group in
            var next = 0
            while next < min(Self.itemsAtOnce, entries.count) {
                let index = next, entry = entries[index], job = jobs[index]
                next += 1
                group.addTask {
                    let record = try await Self.finish(entry, job)
                    return (index, record)
                }
            }
            while let result = try await group.next() {
                found[result.0] = result.1
                done += 1
                switch jobs[result.0] {
                case .read: stats.read += 1
                case .reuse: stats.reused += 1
                case .check: stats.checked += 1
                case .noFiles: break
                }
                if next < entries.count {
                    let index = next, entry = entries[index], job = jobs[index]
                    next += 1
                    group.addTask {
                        let record = try await Self.finish(entry, job)
                        return (index, record)
                    }
                }
                if throttle.shouldReport(done: done, total: entries.count) { await progress(done, entries.count) }
                if let partial, Date().timeIntervalSince(lastPartial) > 1.5 {
                    lastPartial = Date()
                    await partial(found.compactMap { $0 })
                }
            }
        }
        try Task.checkCancellation()
        stats.readSeconds = Date().timeIntervalSince(reading)
        lastStats = stats
        lastAlbums = sortedAlbums
        return found.compactMap { $0 }
    }

    /// One item's files: read in full (SHA-256), kept from last time, or only checked to be on this
    /// iPhone. With Optimize iPhone Storage on, originals often live only in iCloud and can't be read
    /// without downloading; their size is recorded so they still show up, marked "in iCloud".
    private static func finish(_ entry: ScanEntry, _ job: ScanJob) async throws -> AssetRecord {
        var fingerprints: [ResourceFingerprint] = []
        var issue: String?
        do {
            switch job {
            case .noFiles:
                issue = "No accessible resources."
            case .read:
                for resource in entry.resources {
                    try Task.checkCancellation()
                    fingerprints.append(try await hash(resource))
                }
            case .reuse(let kept):
                for resource in entry.resources { try await checkOnThisPhone(resource) }
                fingerprints = kept
            case .check:
                for resource in entry.resources { try await checkOnThisPhone(resource) }
                fingerprints = FastScanPlan.unread(entry.metadata)
            }
        } catch is CancellationError { throw CancellationError() }
        catch {
            issue = error.localizedDescription
            if case .read = job {} else { fingerprints = [] }
        }
        let cloudBytes = issue == nil ? nil : Self.reportedSize(of: entry.resources)
        return entry.record.reading(fingerprints, issue: issue, cloudBytes: cloudBytes)
    }

    /// The size Photos reports for an item's original files, without reading or downloading them.
    /// PhotoKit has no public size property, so this reads the `fileSize` value Photos keeps on each
    /// resource, checking first that it exists. Nil if Photos doesn't report one.
    static func reportedSize(of resources: [PHAssetResource]) -> Int64? {
        var total: Int64 = 0
        for resource in resources {
            guard resource.responds(to: NSSelectorFromString("fileSize")),
                  let size = (resource.value(forKey: "fileSize") as? NSNumber)?.int64Value, size > 0 else { continue }
            total += size
        }
        return total > 0 ? total : nil
    }

    /// Re-reads every resource of one asset so a removal can be checked against the scan.
    /// Returns nil when the asset is gone or has no readable resources.
    func fingerprint(for id: String) async throws -> String? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        let resources = PHAssetResource.assetResources(for: asset)
        guard !resources.isEmpty else { return nil }
        var fingerprints: [ResourceFingerprint] = []
        for resource in resources { fingerprints.append(try await Self.hash(resource)) }
        return AssetRecord(id: id, filename: "", mediaType: asset.mediaType.rawValue, favorite: asset.isFavorite,
                           createdAt: nil, resources: fingerprints, issue: nil).fingerprint
    }

    func archiveFingerprint(for id: String) async throws -> ResourceFingerprint {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject,
              let resource = VerifiedArchive.original(for: asset) else { throw ArchiveError.unsupportedPhoto }
        return try await Self.hash(resource)
    }

    /// The fingerprint of every file that would be archived for an item, the one that names it first:
    /// one for a single-file photo or video, several for a Live Photo or an edited photo.
    func archiveFingerprints(for id: String) async throws -> [ResourceFingerprint] {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
            throw ArchiveError.unsupportedPhoto
        }
        if let single = VerifiedArchive.original(for: asset) { return [try await Self.hash(single)] }
        guard let files = VerifiedArchive.plan(for: asset) else { throw ArchiveError.unsupportedPhoto }
        var fingerprints: [ResourceFingerprint] = []
        for file in files { fingerprints.append(try await Self.hash(file)) }
        return fingerprints
    }

    private static func hash(_ resource: PHAssetResource) async throws -> ResourceFingerprint {
        let state = ResourceHashState()
        let manager = PHAssetResourceManager.default()
        return try await withCheckedThrowingContinuation { continuation in
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = false
            manager.requestData(for: resource, options: options) { data in
                state.append(data)
            } completionHandler: { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: state.finish(type: resource.type.rawValue)) }
            }
        }
    }

    /// Checks a file is on this iPhone without reading it: starts reading with network access off
    /// and stops at the first piece. An original kept only in iCloud fails straight away, with the
    /// same error a full read would give.
    private static func checkOnThisPhone(_ resource: PHAssetResource) async throws {
        let state = ResourceProbeState()
        let manager = PHAssetResourceManager.default()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            state.continuation = continuation
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = false
            let request = manager.requestData(for: resource, options: options) { _ in
                if state.firstPiece() { manager.cancelDataRequest(state.request) }
                state.finish(nil)
            } completionHandler: { error in
                state.finish(error)
            }
            if state.started(request) { manager.cancelDataRequest(request) }
        }
    }
}


private final class ResourceHashState: @unchecked Sendable {
    private let lock = NSLock()
    private var hasher = SHA256()
    private var bytes: Int64 = 0
    func append(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        hasher.update(data: data)
        bytes += Int64(data.count)
    }
    func finish(type: Int) -> ResourceFingerprint {
        lock.lock()
        defer { lock.unlock() }
        return ResourceFingerprint(type: type, digest: hasher.finalize().map { String(format: "%02x", $0) }.joined(), bytes: bytes)
    }
}

/// One probe: resumes once, on the first piece (the file is here) or on the end of the request.
private final class ResourceProbeState: @unchecked Sendable {
    private let lock = NSLock()
    var continuation: CheckedContinuation<Void, Error>?
    private var gotPiece = false
    private var requestID: PHAssetResourceDataRequestID?
    private var cancelWhenStarted = false

    var request: PHAssetResourceDataRequestID {
        lock.lock(); defer { lock.unlock() }
        return requestID ?? 0
    }

    /// True for the first piece, when the request may be cancelled now. If the request's ID isn't
    /// known yet, it is cancelled as soon as it is (`started`).
    func firstPiece() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !gotPiece else { return false }
        gotPiece = true
        if requestID == nil { cancelWhenStarted = true; return false }
        return true
    }

    /// Records the request's ID; true when a piece already arrived and the request should stop.
    func started(_ id: PHAssetResourceDataRequestID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        requestID = id
        return cancelWhenStarted
    }

    /// A piece arrived (error nil) or the request ended. Cancelling after a piece ends with an
    /// error, which is ignored: the file is on this iPhone.
    func finish(_ error: Error?) {
        lock.lock()
        let waiting = continuation
        continuation = nil
        let here = gotPiece
        lock.unlock()
        guard let waiting else { return }
        if here || error == nil { waiting.resume() } else { waiting.resume(throwing: error!) }
    }
}

/// One item in the scan, between the metadata pass and reading.
private struct ScanEntry: @unchecked Sendable {
    let record: AssetRecord
    let metadata: ScanMetadata
    let resources: [PHAssetResource]
    let videoSeconds: Double
    let pixels: Int

    /// Biggest reported size first; unknown sizes after, then longer videos, more pixels, and the ID.
    static func biggestFirst(_ lhs: ScanEntry, _ rhs: ScanEntry) -> Bool {
        let left = lhs.metadata.reportedBytes, right = rhs.metadata.reportedBytes
        if left != right { return left > right }
        if lhs.videoSeconds != rhs.videoSeconds { return lhs.videoSeconds > rhs.videoSeconds }
        if lhs.pixels != rhs.pixels { return lhs.pixels > rhs.pixels }
        return lhs.metadata.id < rhs.metadata.id
    }
}

private enum ScanJob: Sendable {
    case noFiles
    case read
    case reuse([ResourceFingerprint])
    case check
}
