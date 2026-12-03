import Foundation

/// Links a photo that came back to Apple Photos to its memory item again (spec 2.4, 4.4). Bring back makes
/// a new Photos item with a new ID; the memory item, with its child, events, milestones and protection,
/// is found by the fingerprint the archive recorded and pointed at the new ID.
enum BringBack {
    /// The memory item a copy belongs to: its fingerprint first, then the Photos ID the copy was made from.
    static func item(for record: ArchivedRecord, in store: MemoryStore) throws -> MemoryItem? {
        let byDigest = try store.items(digest: record.digest)
        if let away = byDigest.first(where: { $0.photoID == nil }) { return away }
        if let first = byDigest.first { return first }
        if let photoID = record.photoID { return try store.item(photoID: photoID) }
        return nil
    }

    /// Links the new Photos item to its memory and refreshes the protected set. False when there was no
    /// memory to link, or the new photo already belongs to another memory item.
    @discardableResult
    static func relink(_ record: ArchivedRecord, newPhotoID: String, in store: MemoryStore) throws -> Bool {
        guard let item = try item(for: record, in: store) else { return false }
        guard try store.relink(itemID: item.id, toPhotoID: newPhotoID) else { return false }
        try store.markSaved(itemID: item.id, digest: record.digest, bytes: record.bytes,
                            checked: max(record.date, item.savedChecked ?? .distantPast))
        if item.isProtected { try Protection.reload(from: store) }
        return true
    }

    /// From Get back on the Archive tab: links only if Memories has ever been used on this iPhone, so the
    /// Memories file is never created by a bring back.
    static func relinkIfKnown(_ record: ArchivedRecord, newPhotoID: String) {
        guard let directory = try? MemoryStore.defaultDirectory(),
              FileManager.default.fileExists(atPath: directory.appendingPathComponent(MemoryStore.fileName).path),
              let store = try? MemoryStore.openDefault() else { return }
        _ = try? relink(record, newPhotoID: newPhotoID, in: store)
    }
}

/// Repairs links after the app was closed between a bring back and the link being saved (spec 2.4).
/// A saved item with no Photos ID is matched to a library item taken at the same moment with the same
/// size, then confirmed by fingerprint. Only a single, confirmed candidate is linked.
enum BringBackRepair {
    struct Candidate: Equatable, Sendable {
        let photoID: String
        let taken: Date?
        let bytes: Int64
    }

    /// Capture times written back by Photos may lose sub-second precision.
    static let timeTolerance: TimeInterval = 1

    /// Pairs of (memory item ID, Photos ID) to link. `digest` reads a candidate's fingerprint (slow, so it
    /// is asked only for the few candidates that already match on time and size); nil means unreadable.
    static func matches(unlinked: [MemoryItem], candidates: [Candidate], linkedPhotoIDs: Set<String>,
                        digest: (String) -> String?) -> [(itemID: String, photoID: String)] {
        var used = linkedPhotoIDs
        var result: [(itemID: String, photoID: String)] = []
        for item in unlinked where item.photoID == nil && item.saved {
            guard let taken = item.taken, let bytes = item.bytes, let wanted = item.digest else { continue }
            let near = candidates.filter { candidate in
                !used.contains(candidate.photoID) && candidate.bytes == bytes
                    && candidate.taken.map { abs($0.timeIntervalSince(taken)) <= timeTolerance } == true
            }
            let confirmed = near.filter { digest($0.photoID)?.lowercased() == wanted.lowercased() }
            guard confirmed.count == 1, let match = confirmed.first else { continue }
            used.insert(match.photoID)
            result.append((item.id, match.photoID))
        }
        return result
    }

    /// Runs the matches against the store. Returns how many items were linked again.
    @discardableResult
    static func run(in store: MemoryStore, candidates: [Candidate], digest: (String) -> String?) throws -> Int {
        let all = try store.allItems()
        let linked = Set(all.compactMap(\.photoID))
        var count = 0
        for pair in matches(unlinked: all, candidates: candidates, linkedPhotoIDs: linked, digest: digest) {
            if try store.relink(itemID: pair.itemID, toPhotoID: pair.photoID) { count += 1 }
        }
        if count > 0 { try Protection.reload(from: store) }
        return count
    }
}
