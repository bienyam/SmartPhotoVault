import Foundation
import Photos

/// Photos the parent keeps for good in Memories: a Best of the year pick, a milestone cover, or a tap on
/// Protect. TidyAway never suggests or performs their removal. It is TidyAway's own flag: it does not touch
/// the Favorite heart or any album in Apple Photos, and it cannot stop a delete in Apple's Photos app.
///
/// One rule in one place (spec 5.1): `AssetRecord.keptForGood` and `PHAsset.keptForGood` sit beside every
/// favorites check, and `DashboardModel`'s delete refuses a batch that includes one.
enum Protection {
    /// Shown where a favorite says "Favorite, kept".
    static let keptLabel = "Protected, kept"
    /// Why a look-alike set keeps this photo.
    static let reason = "one you protected"
    static let symbol = "shield.fill"

    private static let lock = NSLock()
    private static var ids: Set<String> = []

    static func contains(_ photoID: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return ids.contains(photoID)
    }

    static var photoIDs: Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return ids
    }

    static func replace(with photoIDs: Set<String>) {
        lock.lock()
        defer { lock.unlock() }
        ids = photoIDs
    }

    /// Reads the protected set from the Memories database if it exists. Never creates the file, so people
    /// who haven't opened Memories get nothing new on their iPhone.
    static func loadAtLaunch() {
        guard let directory = try? MemoryStore.defaultDirectory() else { return }
        let file = directory.appendingPathComponent(MemoryStore.fileName)
        guard FileManager.default.fileExists(atPath: file.path),
              let found = try? MemoryStore.openDefault().protectedPhotoIDs() else { return }
        replace(with: found)
    }

    /// Re-reads the set after the parent protects or unprotects something.
    static func reload(from store: MemoryStore) throws {
        replace(with: try store.protectedPhotoIDs())
    }
}

extension AssetRecord {
    /// Never offered for removal: a favorite, or protected in Memories.
    var keptForGood: Bool { favorite || Protection.contains(id) }
}

extension PHAsset {
    /// Never removed: a favorite, or protected in Memories.
    var keptForGood: Bool { isFavorite || Protection.contains(localIdentifier) }
}

extension MemoryStore {
    /// Photos IDs of protected items that are on the phone now.
    func protectedPhotoIDs() throws -> Set<String> {
        Set(try rows("SELECT photo_id FROM item WHERE protected=1 AND photo_id IS NOT NULL", []) { Self.text($0, 0) }.compactMap { $0 })
    }

    /// Protects or unprotects one item. Unprotecting is always one item at a time, never a side effect.
    func setProtected(itemID: String, _ isProtected: Bool, by reason: String?) throws {
        try run("UPDATE item SET protected=?, protected_by=? WHERE id=?",
                [.bool(isProtected), .text(isProtected ? reason : nil), .text(itemID)])
    }
}
