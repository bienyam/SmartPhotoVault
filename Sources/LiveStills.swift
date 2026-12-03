import Foundation
import Photos

// Live Photo to still (dev round item 6). PhotoKit can't strip the video from a Live Photo in place,
// so TidyAway adds a new photo-only item made from the Live Photo's still (the edited look for an
// edited one), with the same date, place, hidden flag and albums, checks it is in Photos, and only
// then asks Photos to delete the Live Photo, with the usual sign-off and Apple's confirmation.

/// Why a Live Photo isn't offered for turning into a still.
enum LiveStillSkip: Equatable {
    /// Favorites and protected items are never removed.
    case kept
    /// In an iCloud Shared Library: deleting it removes it for everyone in the library.
    case sharedLibrary
    /// The full-size original is only in iCloud, so it can't be read on this iPhone.
    case inICloud
    /// A still was already made; the Live Photo is waiting to be removed.
    case stillMade

    var reason: String {
        switch self {
        case .kept: "\(Protection.keptLabel)"
        case .sharedLibrary: "In a Shared Library, so it stays"
        case .inICloud: "In iCloud: open it in Photos to download it first"
        case .stillMade: "Still made, waiting to be removed"
        }
    }
}

/// One Live Photo, with what turning it into a still would save.
struct LiveStillCandidate: Identifiable, Equatable {
    let record: AssetRecord
    /// The short video and the other files that go with the Live Photo. An estimate: Photos may store
    /// the new still a little differently.
    let savingBytes: Int64
    /// Edited Live Photos keep their edited look; the unedited original goes with the Live Photo.
    let edited: Bool
    let skip: LiveStillSkip?

    var id: String { record.id }
    var ready: Bool { skip == nil }

    static func == (lhs: LiveStillCandidate, rhs: LiveStillCandidate) -> Bool {
        lhs.id == rhs.id && lhs.savingBytes == rhs.savingBytes && lhs.edited == rhs.edited && lhs.skip == rhs.skip
    }
}

/// Every Live Photo in the last check, biggest saving first.
struct LiveStillSummary {
    let candidates: [LiveStillCandidate]

    var ready: [LiveStillCandidate] { candidates.filter(\.ready) }
    var readyCount: Int { ready.count }
    /// What turning every ready Live Photo into a still would save on this iPhone.
    var readyBytes: Int64 { ready.reduce(0) { $0 + $1.savingBytes } }
    /// Count and size for a Free up tile: the ones TidyAway can turn into stills now.
    var tileDetail: String { "\(readyCount.formatted()) · \(readyBytes.fileSize)" }

    static func saving(of picked: [LiveStillCandidate]) -> Int64 { picked.reduce(0) { $0 + $1.savingBytes } }
}

/// The selection rules, kept apart from PhotoKit so they can be tested.
enum LiveStillRules {
    static let photoType = PHAssetResourceType.photo.rawValue
    static let fullSizePhotoType = PHAssetResourceType.fullSizePhoto.rawValue
    static let pairedVideoType = PHAssetResourceType.pairedVideo.rawValue
    static let adjustmentType = PHAssetResourceType.adjustmentData.rawValue

    /// A Live Photo, by Photos' own label or by its paired video.
    static func isLive(_ record: AssetRecord) -> Bool {
        guard record.mediaType == PHAssetMediaType.image.rawValue else { return false }
        if PHAssetMediaSubtype(rawValue: record.subtypes ?? 0).contains(.photoLive) { return true }
        return record.resources.contains { $0.type == pairedVideoType }
    }

    /// Edited in Photos: an edit is stored beside the original.
    static func isEdited(_ record: AssetRecord) -> Bool {
        record.resources.contains { $0.type == adjustmentType || $0.type == fullSizePhotoType }
    }

    /// The file the new still is made from: the edited photo for an edited Live Photo, else the original still.
    static func stillType(edited: Bool) -> Int { edited ? fullSizePhotoType : photoType }

    /// Everything except the file that becomes the new still. Zero when the files weren't read.
    static func saving(_ record: AssetRecord) -> Int64 {
        guard record.fingerprint != nil else { return 0 }
        let edited = isEdited(record)
        let still = record.resources.first { $0.type == stillType(edited: edited) }
            ?? record.resources.first { $0.type == photoType }
        let kept = still?.bytes ?? 0
        return max(0, record.bytes - kept)
    }

    static func skip(_ record: AssetRecord, shared: Set<String>, made: [String: String]) -> LiveStillSkip? {
        if record.keptForGood { return .kept }
        if shared.contains(record.id) { return .sharedLibrary }
        if made[record.id] != nil { return .stillMade }
        if record.fingerprint == nil { return .inICloud }
        return nil
    }

    /// Every Live Photo, biggest saving first; stills TidyAway made itself are never offered again.
    static func summary(_ records: [AssetRecord], shared: Set<String> = [], made: [String: String] = [:]) -> LiveStillSummary {
        let ours: Set<String> = Set(made.values)
        var candidates: [LiveStillCandidate] = []
        for record in records where isLive(record) && !ours.contains(record.id) {
            let reason: LiveStillSkip? = skip(record, shared: shared, made: made)
            let bytes: Int64 = saving(record)
            candidates.append(LiveStillCandidate(record: record, savingBytes: bytes, edited: isEdited(record), skip: reason))
        }
        candidates.sort(by: biggestSavingFirst)
        return LiveStillSummary(candidates: candidates)
    }

    private static func biggestSavingFirst(_ lhs: LiveStillCandidate, _ rhs: LiveStillCandidate) -> Bool {
        if lhs.savingBytes != rhs.savingBytes { return lhs.savingBytes > rhs.savingBytes }
        return lhs.id < rhs.id
    }

    /// Free picks Live Photos one by one; Pro can turn them all into stills in one tap.
    static func canPickAll(pro: Bool) -> Bool { pro }
}

extension ScanSnapshot {
    /// Live Photos that could become stills, for a Free up tile (count and size) and the Live Photos screen.
    var liveStills: LiveStillSummary { LiveStillRules.summary(assets, made: MadeStills.all()) }
}

extension RescueSummary {
    /// The hook for Free up: count and size of the Live Photos that can be turned into stills.
    var liveStills: LiveStillSummary { snapshot.liveStills }
}

/// Live Photos turned into stills whose Live Photo hasn't been removed yet: original ID → new still ID.
/// So a cancelled removal can be tried again without making a second still.
enum MadeStills {
    private static let key = "madeStills"

    static func all(_ store: UserDefaults = .standard) -> [String: String] {
        store.dictionary(forKey: key) as? [String: String] ?? [:]
    }

    static func add(original: String, still: String, store: UserDefaults = .standard) {
        var map = all(store)
        map[original] = still
        store.set(map, forKey: key)
    }

    /// Forgets Live Photos that are gone (removed, or deleted elsewhere).
    static func keep(only originals: Set<String>, store: UserDefaults = .standard) {
        store.set(all(store).filter { originals.contains($0.key) }, forKey: key)
    }
}

/// The wording people sign off on. The checkbox is the approved short line; this is the full text
/// behind (i). Source: ACTION_AUTHORIZATION.md, "Turn Live Photos into stills" (pending counsel).
enum LiveStillDisclosure {
    static func full(count: Int) -> String {
        let photos = count == 1 ? "1 Live Photo" : "\(count.formatted()) Live Photos"
        return "I authorize TidyAway to turn \(photos) I selected into still photos. For each one, TidyAway adds a new still photo to Apple Photos with the same date, place and albums, checks that it is there, and then deletes the Live Photo, including its short video. An edited Live Photo keeps its edited look; the unedited original goes with the Live Photo. If iCloud Photos is on, the Live Photos will also be deleted from iCloud Photos and synced devices. Apple normally keeps deleted items in Recently Deleted for up to 30 days unless they're permanently deleted sooner; after that the videos can't be recovered."
    }
}

/// Makes the still in Photos. Never deletes anything.
enum LiveStillMaker {
    enum Failure: LocalizedError, Equatable {
        case gone, notLive, kept, shared, inICloud, notCreated, notVerified

        var errorDescription: String? {
            switch self {
            case .gone: "It is no longer in Photos."
            case .notLive: "It is no longer a Live Photo."
            case .kept: "It is a favorite or protected, so it stays."
            case .shared: "It is in a Shared Library, so it stays."
            case .inICloud: "Its original is in iCloud. Open it in Photos to download it, then try again."
            case .notCreated: "Photos didn't add the still, so the Live Photo stays."
            case .notVerified: "The new still couldn't be checked in Photos, so the Live Photo stays."
            }
        }
    }

    /// Items in an iCloud Shared Library, as far as this iPhone can tell. Photos has no documented
    /// way to ask, so this reads Photos' own flag where this iOS has one, and items from shared
    /// albums. Unknown counts as not shared; the screen also says so.
    static func sharedLibraryIDs(_ ids: [String]) -> Set<String> {
        guard !ids.isEmpty else { return [] }
        var shared = Set<String>()
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { asset, _, _ in
            if inSharedLibrary(asset) { shared.insert(asset.localIdentifier) }
        }
        return shared
    }

    static func inSharedLibrary(_ asset: PHAsset) -> Bool {
        if asset.sourceType.contains(.typeCloudShared) { return true }
        for name in ["isInSharedLibrary", "libraryScopeShareState"] {
            let selector = NSSelectorFromString(name)
            guard asset.responds(to: selector) else { continue }
            if let value = asset.value(forKey: name) as? NSNumber, value.intValue != 0 { return true }
        }
        return false
    }

    /// Adds the still and returns its Photos ID once it is checked. The Live Photo is untouched.
    static func makeStill(_ id: String) async throws -> String {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { throw Failure.gone }
        guard asset.mediaType == .image, asset.mediaSubtypes.contains(.photoLive) else { throw Failure.notLive }
        guard !asset.keptForGood else { throw Failure.kept }
        guard !inSharedLibrary(asset) else { throw Failure.shared }

        let resources = PHAssetResource.assetResources(for: asset)
        let edited = resources.contains { $0.type == .adjustmentData || $0.type == .fullSizePhoto }
        guard let source = resources.first(where: { $0.type == (edited ? .fullSizePhoto : .photo) })
                ?? resources.first(where: { $0.type == .photo }) else { throw Failure.inICloud }
        let data = try await read(source)

        let albums = PHAssetCollection.fetchAssetCollectionsContaining(asset, with: .album, options: nil)
        var placeholder: String?
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = source.originalFilename
                options.uniformTypeIdentifier = source.uniformTypeIdentifier
                request.addResource(with: .photo, data: data, options: options)
                request.creationDate = asset.creationDate
                request.location = asset.location
                request.isHidden = asset.isHidden
                request.isFavorite = asset.isFavorite
                guard let created = request.placeholderForCreatedAsset else { return }
                placeholder = created.localIdentifier
                albums.enumerateObjects { album, _, _ in
                    guard album.canPerform(.addContent) else { return }
                    PHAssetCollectionChangeRequest(for: album)?.addAssets([created] as NSArray)
                }
            }
        } catch {
            throw Failure.notCreated
        }
        guard let placeholder else { throw Failure.notCreated }
        try verify(placeholder)
        return placeholder
    }

    /// The new item is in Photos, is a photo, isn't a Live Photo, and has its photo file.
    static func verify(_ id: String) throws {
        guard let still = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject,
              still.mediaType == .image, !still.mediaSubtypes.contains(.photoLive),
              PHAssetResource.assetResources(for: still).contains(where: { $0.type == .photo }) else {
            throw Failure.notVerified
        }
    }

    /// Reads one file of the Live Photo on this iPhone only. An original kept in iCloud is not downloaded.
    private static func read(_ resource: PHAssetResource) async throws -> Data {
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = false
        return try await withCheckedThrowingContinuation { continuation in
            let buffer = ReadBuffer()
            PHAssetResourceManager.default().requestData(for: resource, options: options) { chunk in
                buffer.data.append(chunk)
            } completionHandler: { error in
                if error != nil || buffer.data.isEmpty {
                    continuation.resume(throwing: Failure.inICloud)
                } else {
                    continuation.resume(returning: buffer.data)
                }
            }
        }
    }
}

/// Photos hands a file over in pieces, one after another; this collects them.
private final class ReadBuffer: @unchecked Sendable {
    var data = Data()
}
