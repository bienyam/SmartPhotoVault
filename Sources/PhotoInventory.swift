import Photos
import Foundation
import Combine

struct PhotoInventory: Equatable {
    var photos = 0
    var videos = 0
    var favorites = 0
    var screenshots: Int?
    var total: Int { photos + videos }
}

enum PhotoLibraryService {
    static func inventory() async -> PhotoInventory {
        await Task.detached(priority: .userInitiated) {
            let assets = PHAsset.fetchAssets(with: nil)
            var result = PhotoInventory(screenshots: 0)
            assets.enumerateObjects { asset, _, _ in
                switch asset.mediaType {
                case .image: result.photos += 1
                case .video: result.videos += 1
                default: break
                }
                if asset.isFavorite { result.favorites += 1 }
                if asset.mediaSubtypes.contains(.photoScreenshot) { result.screenshots? += 1 }
            }
            return result
        }.value
    }
}

@MainActor
final class DashboardModel: ObservableObject {
    @Published var inventory: PhotoInventory?
    @Published var authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published var isScanning = false
    @Published var snapshot: ScanSnapshot? {
        didSet { rescue = snapshot.map(RescueSummary.init) }
    }
    /// The Free up tab's rows, worked out once per scan rather than on every redraw.
    @Published private(set) var rescue: RescueSummary?
    @Published var activity: [ActivityEntry] = []
    @Published var errorMessage: String?
    @Published private(set) var duplicateScanStatus: String?
    @Published var completed = 0
    @Published var total = 0
    @Published var isDemo = false
    /// True when Photos changed outside TidyAway since the last scan. Results stay usable;
    /// every removal re-checks its items, and the user can refresh when they like.
    @Published private(set) var libraryChanged = false
    private var store: InventoryStore?
    private let scanner = DuplicateScanner()
    private var scanTask: Task<Void, Never>?
    private var changeObserver: LibraryChangeObserver?
    /// Items TidyAway deleted itself, until Photos' change notice for them arrives. Only used to tell
    /// the Activity log apart from items deleted elsewhere; the results drop both the same way.
    private var ownDeletions: Set<String> = []
    /// Items deleted while a check is still running, left out of its final results.
    private var deletedDuringScan: Set<String> = []
    private var partialDate = Date()

    init() {
        do {
            store = try InventoryStore.openDefault()
            if authorization == .authorized || authorization == .limited {
                snapshot = try store?.load()
                // didSet doesn't run during init, so fill the rows here.
                rescue = snapshot.map(RescueSummary.init)
            }
            activity = try store?.activity() ?? []
        } catch { errorMessage = "Could not open local inventory: \(error.localizedDescription)" }
        if authorization == .authorized || authorization == .limited { startObserving() }
    }

    private func startObserving() {
        guard changeObserver == nil else { return }
        changeObserver = LibraryChangeObserver { [weak self] removed, otherChanges in
            Task { @MainActor [weak self] in self?.libraryDidChange(removed: removed, otherChanges: otherChanges) }
        }
    }

    /// Photos' own change notice is the one source of truth for what left the library: deleted by
    /// TidyAway, in the Photos app, or on another device through iCloud Photos. Every list reads the
    /// saved results, so dropping the items here updates Free up, Duplicates and Archive together.
    func libraryDidChange(removed: Set<String>, otherChanges: Bool) {
        guard !isDemo else { return }
        if !removed.isEmpty {
            let elsewhere = removed.subtracting(ownDeletions)
            ownDeletions.subtract(removed)
            let dropped = forget(removed)
            let outside = dropped.intersection(elsewhere).count
            if outside > 0 {
                try? store?.log("\(outside) item(s) were deleted outside TidyAway and were taken out of the results.")
                activity = (try? store?.activity()) ?? activity
            }
        }
        // New or edited items: keep the results (wiping them forced a full rescan after every edit in
        // Photos) and offer a fresh check.
        if otherChanges, snapshot != nil { libraryChanged = true }
    }

    /// Takes items out of the results and saves them. Returns the ones the results held.
    @discardableResult
    private func forget(_ ids: Set<String>) -> Set<String> {
        if isScanning {
            // People can act on early results; the rest of the check keeps going and leaves these out.
            deletedDuringScan.formUnion(ids)
            if let rescue {
                let held = ids.intersection(rescue.snapshot.assets.map(\.id))
                if !held.isEmpty { self.rescue = rescue.removing(held) }
                return held
            }
            return []
        }
        guard let current = snapshot else { return [] }
        let held = ids.intersection(current.assets.map(\.id))
        guard !held.isEmpty else { return [] }
        let updated = current.removing(held)
        snapshot = updated
        try? store?.save(updated)
        return held
    }

    func startDuplicateScan() {
        guard !isScanning else { return }
        isScanning = true
        duplicateScanStatus = nil
        scanTask = Task { await scanDuplicates() }
    }

    func cancel() { scanTask?.cancel() }

    /// Other screens write to the activity log directly, so the Ledger reloads it when shown.
    func reloadActivity() {
        if let latest = try? store?.activity() { activity = latest }
    }

    /// Removes the extra copies in one exact-duplicate group after the user has signed off.
    func removeDuplicates(_ plan: DuplicateRemovalPlan) async -> DuplicateRemovalOutcome {
        await removeDuplicates([plan])
    }

    /// Removes extra copies across any number of exact-duplicate groups under one sign-off and one
    /// Apple confirmation. Every copy to keep and every copy to remove is re-read and compared with
    /// the scan first; if anything changed, nothing is removed. Deleted items go to Recently Deleted.
    func removeDuplicates(_ plans: [DuplicateRemovalPlan]) async -> DuplicateRemovalOutcome {
        if isDemo { return .sample }
        let ids = plans.flatMap(\.removeIDs)
        guard !ids.isEmpty else { return .blocked("Select at least one extra copy.") }
        let operation = String(UUID().uuidString.prefix(8))
        try? store?.log("Authorized deleting \(ids.count) exact duplicate item(s) from \(plans.count) group(s) in Apple Photos. Disclosure v2. Operation \(operation).")
        defer { activity = (try? store?.activity()) ?? [] }
        do {
            for plan in plans {
                guard try await scanner.fingerprint(for: plan.keepID) == plan.fingerprint else {
                    return blocked(operation, "A copy to keep could not be checked, so nothing was removed. Refresh and try again.")
                }
                for id in plan.removeIDs {
                    guard try await scanner.fingerprint(for: id) == plan.fingerprint else {
                        return blocked(operation, "An item changed since the scan, so nothing was removed. Refresh and try again.")
                    }
                }
            }
        } catch {
            return blocked(operation, "An item couldn't be checked, so nothing was removed. Refresh and try again.")
        }
        return await delete(ids, bytes: plans.reduce(0) { $0 + $1.removeBytes }, operation: operation)
    }

    /// Deletes items the user picked from a Clean category, after they signed off.
    /// These are not duplicates, so every item is re-checked first: still present, still not a favorite.
    /// Apple Photos then shows its own confirmation, and deleted items go to Recently Deleted.
    func removeItems(_ ids: [String], bytes: Int64, from category: String) async -> DuplicateRemovalOutcome {
        if isDemo { return .sample }
        guard !ids.isEmpty else { return .blocked("Select at least one item.") }
        let operation = String(UUID().uuidString.prefix(8))
        try? store?.log("Authorized deleting \(ids.count) item(s) from \(category) in Apple Photos. Disclosure v2. Operation \(operation).")
        defer { activity = (try? store?.activity()) ?? [] }
        return await delete(ids, bytes: bytes, operation: operation)
    }

    private func blocked(_ operation: String, _ reason: String) -> DuplicateRemovalOutcome {
        try? store?.log("Operation \(operation) blocked. Nothing was removed.")
        return .blocked(reason)
    }

    /// The one place that asks Photos to delete. Re-checks presence and favorites, then drops the
    /// deleted items from the saved results so the lists stay usable without a rescan.
    private func delete(_ ids: [String], bytes: Int64, operation: String) async -> DuplicateRemovalOutcome {
        let targets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var includesFavorite = false
        // Protected photos are refused here too: the backstop if one slipped into a list.
        targets.enumerateObjects { asset, _, _ in if asset.keptForGood { includesFavorite = true } }
        guard targets.count == ids.count, !includesFavorite else {
            return blocked(operation, "An item changed since the scan, so nothing was removed. Refresh and try again.")
        }
        do {
            ownDeletions.formUnion(ids)
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(targets)
            }
            try? store?.log("Operation \(operation) finished: \(ids.count) item(s) moved to Recently Deleted.")
            RecentRemovals.add(bytes, count: ids.count)
            RatingPrompt.noteCompletion()
            // Right away, not waiting for Photos' notice; when it arrives it finds nothing left to drop.
            forget(Set(ids))
            return .removed(count: ids.count, bytes: bytes)
        } catch {
            ownDeletions.subtract(ids)
            if (error as NSError).code == PHPhotosError.userCancelled.rawValue {
                try? store?.log("Operation \(operation) cancelled at Apple's confirmation. Nothing was removed.")
                return .cancelled
            }
            try? store?.log("Operation \(operation) failed. Nothing was removed.")
            return .blocked("Apple Photos did not remove the items: \(error.localizedDescription)")
        }
    }

    func startMetadataScan() {
        guard !isScanning else { return }
        isScanning = true
        scanTask = Task { await scan() }
    }

    private func scanDuplicates() async {
        isScanning = true
        isDemo = false
        inventory = nil
        completed = 0
        total = 0
        errorMessage = nil
        defer { isScanning = false; scanTask = nil }
        do {
            try Task.checkCancellation()
            authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            if authorization == .notDetermined {
                authorization = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            }
            guard authorization == .authorized || authorization == .limited else {
                errorMessage = "Scan couldn’t start because Photos access is unavailable."
                try? store?.log("Scan not started: photo access unavailable.")
                activity = (try? store?.activity()) ?? []
                return
            }
            startObserving()
            try Task.checkCancellation()
            try? store?.log("Local duplicate scan started.")
            deletedDuringScan = []
            partialDate = Date()
            // Unchanged items keep last time's fingerprints; archived sizes keep "already archived" finding repeats.
            let previous = snapshot?.assets ?? []
            let archivedSizes = await Self.archivedSizes(store)
            let found = try await scanner.scanProgressively(progress: { [weak self] done, count in
                await self?.setProgress(done, count)
            }, partial: { [weak self] records in
                await self?.showPartial(records)
            }, previous: previous, archivedSizes: archivedSizes)
            let records = found.filter { !deletedDuringScan.contains($0.id) }
            deletedDuringScan = []
            try Task.checkCancellation()
            let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            guard current == authorization else {
                throw NSError(domain: "PhotoAccess", code: 1, userInfo: [NSLocalizedDescriptionKey: "Photo access changed during the scan. Please scan again."])
            }
            let result = ScanSnapshot(date: Date(), limitedAccess: authorization == .limited, includedCloudDownloads: false, assets: records,
                                      albums: await scanner.lastAlbums)
            snapshot = result
            libraryChanged = false
            inventory = counts(for: records)
            duplicateScanStatus = "Scan complete."
            do {
                if let store {
                    try store.save(result)
                } else {
                    duplicateScanStatus = "Scan complete. Results are available for this session only."
                }
            } catch {
                duplicateScanStatus = "Scan complete. Results couldn’t be saved and are available for this session only."
            }
            let timings = await scanner.lastStats
            try? store?.log(timings.summary)
            activity = (try? store?.activity()) ?? []
        } catch is CancellationError {
            restoreAfterIncompleteScan()
            if errorMessage == nil { duplicateScanStatus = "Check stopped. Your earlier results are still here." }
            try? store?.log("Scan cancelled; incomplete results were not saved.")
            activity = (try? store?.activity()) ?? []
        } catch {
            restoreAfterIncompleteScan()
            errorMessage = error.localizedDescription
            try? store?.log("Scan failed: \(error.localizedDescription)")
            activity = (try? store?.activity()) ?? []
        }
    }

    /// A stopped or failed check falls back to the last complete one, minus anything deleted meanwhile.
    private func restoreAfterIncompleteScan() {
        if !deletedDuringScan.isEmpty, let current = snapshot {
            let updated = current.removing(deletedDuringScan)
            snapshot = updated
            try? store?.save(updated)
        } else {
            rescue = snapshot.map(RescueSummary.init)
        }
        deletedDuringScan = []
    }

    private func setProgress(_ done: Int, _ count: Int) { completed = done; total = count }

    /// Early results while the check continues, biggest items first. Worked out off the main thread
    /// so the screen stays smooth during a long check.
    private func showPartial(_ records: [AssetRecord]) async {
        guard isScanning else { return }
        let skipped = deletedDuringScan
        let date = partialDate, limited = authorization == .limited
        let summary = await Task.detached(priority: .userInitiated) {
            RescueSummary(snapshot: ScanSnapshot(date: date, limitedAccess: limited, includedCloudDownloads: false,
                                                 assets: records.filter { !skipped.contains($0.id) }))
        }.value
        guard isScanning else { return }
        // Anything deleted while the rows were being worked out stays out too.
        let deletedMeanwhile = deletedDuringScan.subtracting(skipped)
        rescue = deletedMeanwhile.isEmpty ? summary : summary.removing(deletedMeanwhile)
    }

    /// The size of every file TidyAway has archived, read off the main thread.
    private static func archivedSizes(_ store: InventoryStore?) async -> Set<Int64> {
        guard let store else { return [] }
        return await Task.detached(priority: .userInitiated) {
            var sizes: Set<Int64> = []
            for record in (try? store.archived()) ?? [] {
                sizes.insert(record.bytes)
                for part in record.parts ?? [] { sizes.insert(part.bytes) }
            }
            return sizes
        }.value
    }

    func showDemo() {
        guard !isScanning else { return }
        isDemo = true
        duplicateScanStatus = nil
        errorMessage = nil
        snapshot = DemoLibrary.snapshot
        inventory = counts(for: DemoLibrary.snapshot.assets)
    }

    private func counts(for records: [AssetRecord]) -> PhotoInventory {
        let photos = records.filter { $0.mediaType == PHAssetMediaType.image.rawValue }
        return PhotoInventory(photos: photos.count,
                       videos: records.filter { $0.mediaType == PHAssetMediaType.video.rawValue }.count,
                       favorites: records.filter(\.favorite).count,
                       screenshots: photos.allSatisfy { $0.isScreenshot != nil } ? photos.filter { $0.isScreenshot == true }.count : nil)
    }

    private func scan() async {
        isDemo = false
        duplicateScanStatus = nil
        isScanning = true
        defer { isScanning = false; scanTask = nil }
        inventory = nil
        guard !Task.isCancelled else { return }
        authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if authorization == .notDetermined {
            authorization = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        guard authorization == .authorized || authorization == .limited else { return }
        startObserving()
        let result = await PhotoLibraryService.inventory()
        guard !Task.isCancelled else { return }
        inventory = result
    }

    func refreshAuthorization() {
        let previous = authorization
        authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard !isDemo else { return }
        // Keep completed results when access is unchanged. In particular, returning from Apple's
        // delete confirmation or the permission dialog must not erase a just-finished scan.
        // Changes to a Limited selection arrive through the library change notice instead.
        if previous != authorization {
            inventory = nil
            if previous != .notDetermined && isScanning {
                errorMessage = "Photos access changed. Run a new scan with your current access."
                cancel()
            }
            duplicateScanStatus = nil
            snapshot = nil
            isDemo = false
        }
    }
}

/// Watches the whole library and reports which items left it, whoever removed them, plus whether
/// anything else changed (new items, edits). Photos calls it on a background queue.
private final class LibraryChangeObserver: NSObject, PHPhotoLibraryChangeObserver {
    let changed: (_ removed: Set<String>, _ otherChanges: Bool) -> Void
    private let lock = NSLock()
    private var watched: PHFetchResult<PHAsset>

    init(changed: @escaping (_ removed: Set<String>, _ otherChanges: Bool) -> Void) {
        self.changed = changed
        watched = PHAsset.fetchAssets(with: nil)
        super.init()
        PHPhotoLibrary.shared().register(self)
    }
    deinit { PHPhotoLibrary.shared().unregisterChangeObserver(self) }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        lock.lock()
        defer { lock.unlock() }
        guard let details = changeInstance.changeDetails(for: watched) else { return }
        let before = watched
        watched = details.fetchResultAfterChanges
        let removed: Set<String>
        if details.hasIncrementalChanges {
            removed = Set(details.removedObjects.map(\.localIdentifier))
        } else {
            // Photos sometimes reports a change without the list of what went: compare both sides.
            removed = LibraryDiff.removed(before: Self.ids(before), after: Self.ids(watched))
        }
        let other = !details.hasIncrementalChanges || !details.insertedObjects.isEmpty || !details.changedObjects.isEmpty
        changed(removed, other)
    }

    private static func ids(_ result: PHFetchResult<PHAsset>) -> [String] {
        var ids: [String] = []
        ids.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in ids.append(asset.localIdentifier) }
        return ids
    }
}

/// What left the library between two looks at it.
enum LibraryDiff {
    static func removed(before: [String], after: [String]) -> Set<String> {
        Set(before).subtracting(after)
    }
}
