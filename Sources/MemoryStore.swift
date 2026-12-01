import Foundation
import SQLite3

/// Where a memory lives right now (spec 2.3). Two stored flags, three states shown; the fourth is hidden.
enum MemoryStatus: String, Equatable, Sendable {
    /// In Apple Photos on this iPhone, with no checked copy.
    case onPhone
    /// In Apple Photos, and a copy was made and checked on the person's storage.
    case onPhoneAndSaved
    /// No longer in Apple Photos; its checked copy is on the person's storage. Bring back works from here.
    case saved
    /// Deleted outside TidyAway with no copy. Not shown; the row is kept 30 days, then pruned.
    case gone

    init(onPhone: Bool, saved: Bool) {
        switch (onPhone, saved) {
        case (true, false): self = .onPhone
        case (true, true): self = .onPhoneAndSaved
        case (false, true): self = .saved
        case (false, false): self = .gone
        }
    }

    var isShown: Bool { self != .gone }
}

/// One photo or video that Memories has touched. Children, events, milestones, best-of and protection
/// hang off `id`, never off the Photos ID, so they survive delete and bring back (spec 2.4).
struct MemoryItem: Equatable, Sendable {
    let id: String
    /// The current Photos `localIdentifier`. Nil once the item has left the phone.
    var photoID: String?
    var cloudID: String? = nil
    /// The SHA-256 the archive recorded (`ArchivedRecord.digest`), filled when the item is saved.
    var digest: String? = nil
    var bytes: Int64? = nil
    var taken: Date?
    /// `PHAssetMediaType` raw value.
    var media: Int
    /// Capture year in the phone's calendar. Nil = undated.
    var year: Int?
    var lat: Double? = nil
    var lon: Double? = nil
    var onPhone: Bool
    var saved: Bool = false
    /// When the saved copy was last checked.
    var savedChecked: Date? = nil
    var isProtected: Bool = false
    var protectedBy: String? = nil
    /// When the item was found missing from Photos. Used to prune items that left with no copy.
    var leftPhone: Date? = nil

    var status: MemoryStatus { MemoryStatus(onPhone: onPhone, saved: saved) }

    /// A new memory item for a photo that is on the phone now.
    static func onPhone(photoID: String, taken: Date?, media: Int, calendar: Calendar = .current,
                        id: String = UUID().uuidString) -> MemoryItem {
        MemoryItem(id: id, photoID: photoID, taken: taken, media: media,
                   year: taken.map { calendar.component(.year, from: $0) }, onPhone: true)
    }
}

/// A child set up by the parent. Birth date is a date only; `source` says how their photos are found.
struct MemoryChild: Equatable, Sendable {
    enum Source: String, Sendable { case album, picked, matched }
    let id: String
    var name: String
    var birthDate: Date
    var coverItem: String? = nil
    var source: Source
    var albumID: String? = nil
    var sort: Int = 0
    var created: Date = Date()
}

/// An event, trip, year or custom group. A confirmed group is frozen: its members are stored, not recomputed.
struct MemoryGroup: Equatable, Sendable {
    enum Kind: String, Sendable { case event, trip, year, custom }
    enum Status: String, Sendable { case suggested, confirmed, skipped }
    let id: String
    var kind: Kind
    var title: String
    /// "suggested" or "parent": who named it.
    var titleSource: String
    var starts: Date
    var ends: Date
    var status: Status
    var folderName: String? = nil
}

/// Whether a child link, milestone or best-of pick was suggested, confirmed or turned down.
enum MemoryDecision: String, Sendable { case suggested, confirmed, rejected }

/// The on-device Memories database, `memories.sqlite`, beside `inventory.sqlite`. A separate file so that
/// erasing Memories is deleting one file, and a fault here can never touch the archive list (spec 2.1).
/// Same style as `InventoryStore`: one connection, a recursive lock, `CREATE TABLE IF NOT EXISTS`.
final class MemoryStore: @unchecked Sendable {
    static let schemaVersion = 1
    static let fileName = "memories.sqlite"
    /// Items that left the phone with no copy are kept this long, then pruned.
    static let goneKeptFor: TimeInterval = 30 * 24 * 60 * 60

    let url: URL
    private var database: OpaquePointer?
    private let lock = NSRecursiveLock()
    private static let sharedLock = NSLock()
    private static var shared: MemoryStore?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(url: URL) throws {
        self.url = url
        guard sqlite3_open(url.path, &database) == SQLITE_OK else {
            let failure = error()
            sqlite3_close(database)
            database = nil
            throw failure
        }
        // Background indexing may write while the phone is locked after the first unlock.
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                                               ofItemAtPath: url.path)
        try execute("CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT)")
        try execute("""
            CREATE TABLE IF NOT EXISTS child (id TEXT PRIMARY KEY, name TEXT NOT NULL, birth_date REAL NOT NULL, cover_item TEXT,
            source TEXT NOT NULL, album_id TEXT, sort INTEGER NOT NULL DEFAULT 0, created REAL NOT NULL)
            """)
        try execute("""
            CREATE TABLE IF NOT EXISTS item (id TEXT PRIMARY KEY, photo_id TEXT, cloud_id TEXT, digest TEXT, bytes INTEGER, taken REAL,
            media INTEGER NOT NULL, year INTEGER, lat REAL, lon REAL, on_phone INTEGER NOT NULL, saved INTEGER NOT NULL DEFAULT 0,
            saved_checked REAL, protected INTEGER NOT NULL DEFAULT 0, protected_by TEXT, left_phone REAL)
            """)
        // One Photos item belongs to at most one memory item.
        try execute("CREATE UNIQUE INDEX IF NOT EXISTS item_photo ON item(photo_id) WHERE photo_id IS NOT NULL")
        try execute("CREATE INDEX IF NOT EXISTS item_digest ON item(digest)")
        try execute("CREATE INDEX IF NOT EXISTS item_year ON item(year)")
        try execute("""
            CREATE TABLE IF NOT EXISTS item_child (item_id TEXT NOT NULL, child_id TEXT NOT NULL, status TEXT NOT NULL, score REAL,
            decided REAL, PRIMARY KEY (item_id, child_id))
            """)
        try execute("""
            CREATE TABLE IF NOT EXISTS grp (id TEXT PRIMARY KEY, kind TEXT NOT NULL, title TEXT NOT NULL, title_source TEXT NOT NULL,
            starts REAL NOT NULL, ends REAL NOT NULL, lat REAL, lon REAL, status TEXT NOT NULL, folder_name TEXT)
            """)
        try execute("CREATE TABLE IF NOT EXISTS grp_item (grp_id TEXT NOT NULL, item_id TEXT NOT NULL, PRIMARY KEY (grp_id, item_id))")
        try execute("""
            CREATE TABLE IF NOT EXISTS milestone (id TEXT PRIMARY KEY, child_id TEXT NOT NULL, rule TEXT, title TEXT NOT NULL, date REAL,
            status TEXT NOT NULL, cover_item TEXT, created REAL NOT NULL, decided REAL, reason TEXT)
            """)
        try execute("CREATE TABLE IF NOT EXISTS milestone_item (milestone_id TEXT NOT NULL, item_id TEXT NOT NULL, PRIMARY KEY (milestone_id, item_id))")
        // child_id '' = the family's best of the year (works with no child set up).
        try execute("""
            CREATE TABLE IF NOT EXISTS best (child_id TEXT NOT NULL DEFAULT '', year INTEGER NOT NULL, item_id TEXT NOT NULL,
            status TEXT NOT NULL, score REAL, reason TEXT, PRIMARY KEY (child_id, year, item_id))
            """)
        try execute("CREATE TABLE IF NOT EXISTS suggestion_seen (key TEXT PRIMARY KEY, decided REAL NOT NULL, outcome TEXT NOT NULL)")
        if try meta("schema_version") == nil { try setMeta("schema_version", String(Self.schemaVersion)) }
    }

    deinit { sqlite3_close(database) }

    // MARK: - The app's own file

    /// `Application Support/SmartPhotoVault/`, the folder `inventory.sqlite` lives in.
    static func defaultDirectory() throws -> URL {
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("SmartPhotoVault", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// The app's Memories database, opened once and reused. Created empty the first time.
    static func openDefault() throws -> MemoryStore {
        sharedLock.lock()
        defer { sharedLock.unlock() }
        if let shared { return shared }
        let store = try MemoryStore(url: defaultDirectory().appendingPathComponent(fileName))
        shared = store
        return store
    }

    /// "Erase all Memories data": deletes the database and its side files. Photos and saved copies are untouched.
    static func eraseDefault() throws {
        sharedLock.lock()
        defer { sharedLock.unlock() }
        shared = nil
        try erase(at: defaultDirectory().appendingPathComponent(fileName))
    }

    /// Deletes a Memories database file and the SQLite files beside it. The store must be closed.
    static func erase(at url: URL) throws {
        for suffix in ["", "-wal", "-shm", "-journal"] {
            let file = URL(fileURLWithPath: url.path + suffix)
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        }
    }

    // MARK: - Meta

    func meta(_ key: String) throws -> String? {
        try rows("SELECT value FROM meta WHERE key=?", [.text(key)]) { Self.text($0, 0) }.first ?? nil
    }

    func setMeta(_ key: String, _ value: String) throws {
        try run("INSERT OR REPLACE INTO meta(key,value) VALUES(?,?)", [.text(key), .text(value)])
    }

    // MARK: - Items

    func save(_ item: MemoryItem) throws {
        try run("""
            INSERT OR REPLACE INTO item(id,photo_id,cloud_id,digest,bytes,taken,media,year,lat,lon,on_phone,saved,saved_checked,
            protected,protected_by,left_phone) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
            """, [.text(item.id), .text(item.photoID), .text(item.cloudID), .text(item.digest), .int(item.bytes),
                  .real(item.taken?.timeIntervalSince1970), .int(Int64(item.media)), .int(item.year.map(Int64.init)),
                  .real(item.lat), .real(item.lon), .bool(item.onPhone), .bool(item.saved),
                  .real(item.savedChecked?.timeIntervalSince1970), .bool(item.isProtected), .text(item.protectedBy),
                  .real(item.leftPhone?.timeIntervalSince1970)])
    }

    func item(id: String) throws -> MemoryItem? {
        try rows("SELECT \(Self.itemColumns) FROM item WHERE id=?", [.text(id)], Self.readItem).first
    }

    func item(photoID: String) throws -> MemoryItem? {
        try rows("SELECT \(Self.itemColumns) FROM item WHERE photo_id=?", [.text(photoID)], Self.readItem).first
    }

    func items(digest: String) throws -> [MemoryItem] {
        try rows("SELECT \(Self.itemColumns) FROM item WHERE digest=? ORDER BY id", [.text(digest)], Self.readItem)
    }

    /// Every item, shown or not. For refreshes and tests; screens read by year or group.
    func allItems() throws -> [MemoryItem] {
        try rows("SELECT \(Self.itemColumns) FROM item ORDER BY taken, id", [], Self.readItem)
    }

    /// The memory item for each Photos item, making one for any photo seen for the first time.
    func items(forPhotos photos: [(photoID: String, taken: Date?, media: Int)], calendar: Calendar = .current) throws -> [String: MemoryItem] {
        lock.lock()
        defer { lock.unlock() }
        try execute("BEGIN IMMEDIATE")
        do {
            var found: [String: MemoryItem] = [:]
            for photo in photos {
                if let existing = try item(photoID: photo.photoID) {
                    found[photo.photoID] = existing
                } else {
                    let new = MemoryItem.onPhone(photoID: photo.photoID, taken: photo.taken, media: photo.media, calendar: calendar)
                    try save(new)
                    found[photo.photoID] = new
                }
            }
            try execute("COMMIT")
            return found
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    /// These Photos items are gone from the phone (TidyAway's own delete, or found missing on a refresh).
    /// The memory items stay, with every child, group, milestone, best-of and protected row, because those
    /// hang off the item's own ID.
    func photosLeft(_ photoIDs: [String], at date: Date = Date()) throws {
        lock.lock()
        defer { lock.unlock() }
        try execute("BEGIN IMMEDIATE")
        do {
            for id in photoIDs {
                try run("UPDATE item SET photo_id=NULL, on_phone=0, left_phone=? WHERE photo_id=?", [.real(date.timeIntervalSince1970), .text(id)])
            }
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    /// Keeps `on_phone` honest: every linked item whose Photos item is not in `present` has left the phone.
    func reconcile(presentPhotoIDs present: Set<String>, at date: Date = Date()) throws {
        let linked = try rows("SELECT photo_id FROM item WHERE photo_id IS NOT NULL", []) { Self.text($0, 0) }.compactMap { $0 }
        let missing = linked.filter { !present.contains($0) }
        if !missing.isEmpty { try photosLeft(missing, at: date) }
    }

    /// Bring back made a new Photos item for this memory: link it, so the photo rejoins its child, events,
    /// milestones and protected state. Refuses a Photos item already linked to another memory item.
    @discardableResult
    func relink(itemID: String, toPhotoID photoID: String) throws -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if let holder = try item(photoID: photoID) { return holder.id == itemID }
        guard try item(id: itemID) != nil else { return false }
        try run("UPDATE item SET photo_id=?, on_phone=1, left_phone=NULL WHERE id=?", [.text(photoID), .text(itemID)])
        return true
    }

    /// A checked copy exists: the item shows as saved, and its fingerprint is kept for bring back.
    func markSaved(itemID: String, digest: String, bytes: Int64, checked: Date) throws {
        try run("UPDATE item SET saved=1, digest=?, bytes=?, saved_checked=? WHERE id=?",
                [.text(digest), .int(bytes), .real(checked.timeIntervalSince1970), .text(itemID)])
    }

    /// Items that left with no copy, after `goneKeptFor`, are removed with their links.
    func pruneGone(now: Date = Date()) throws {
        lock.lock()
        defer { lock.unlock() }
        let cutoff = now.timeIntervalSince1970 - Self.goneKeptFor
        let ids = try rows("SELECT id FROM item WHERE on_phone=0 AND saved=0 AND left_phone IS NOT NULL AND left_phone<?",
                           [.real(cutoff)]) { Self.text($0, 0) }.compactMap { $0 }
        guard !ids.isEmpty else { return }
        try execute("BEGIN IMMEDIATE")
        do {
            for id in ids {
                for sql in ["DELETE FROM item_child WHERE item_id=?", "DELETE FROM grp_item WHERE item_id=?",
                            "DELETE FROM milestone_item WHERE item_id=?", "DELETE FROM best WHERE item_id=?",
                            "DELETE FROM item WHERE id=?"] {
                    try run(sql, [.text(id)])
                }
            }
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    // MARK: - Children

    func save(_ child: MemoryChild) throws {
        try run("INSERT OR REPLACE INTO child(id,name,birth_date,cover_item,source,album_id,sort,created) VALUES(?,?,?,?,?,?,?,?)",
                [.text(child.id), .text(child.name), .real(child.birthDate.timeIntervalSince1970), .text(child.coverItem),
                 .text(child.source.rawValue), .text(child.albumID), .int(Int64(child.sort)), .real(child.created.timeIntervalSince1970)])
    }

    func children() throws -> [MemoryChild] {
        try rows("SELECT id,name,birth_date,cover_item,source,album_id,sort,created FROM child ORDER BY sort, created", []) { s in
            MemoryChild(id: Self.text(s, 0) ?? "", name: Self.text(s, 1) ?? "", birthDate: Date(timeIntervalSince1970: sqlite3_column_double(s, 2)),
                        coverItem: Self.text(s, 3), source: MemoryChild.Source(rawValue: Self.text(s, 4) ?? "") ?? .picked,
                        albumID: Self.text(s, 5), sort: Int(sqlite3_column_int64(s, 6)),
                        created: Date(timeIntervalSince1970: sqlite3_column_double(s, 7)))
        }
    }

    /// Deletes a child and, in the same transaction, every row about them. Their photos stay.
    func deleteChild(_ id: String) throws {
        lock.lock()
        defer { lock.unlock() }
        try execute("BEGIN IMMEDIATE")
        do {
            try run("DELETE FROM milestone_item WHERE milestone_id IN (SELECT id FROM milestone WHERE child_id=?)", [.text(id)])
            for sql in ["DELETE FROM milestone WHERE child_id=?", "DELETE FROM item_child WHERE child_id=?",
                        "DELETE FROM best WHERE child_id=?", "DELETE FROM child WHERE id=?"] {
                try run(sql, [.text(id)])
            }
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    func link(itemID: String, childID: String, status: MemoryDecision, score: Double? = nil, decided: Date? = nil) throws {
        try run("INSERT OR REPLACE INTO item_child(item_id,child_id,status,score,decided) VALUES(?,?,?,?,?)",
                [.text(itemID), .text(childID), .text(status.rawValue), .real(score), .real(decided?.timeIntervalSince1970)])
    }

    /// Children confirmed in this item.
    func confirmedChildren(of itemID: String) throws -> [String] {
        try rows("SELECT child_id FROM item_child WHERE item_id=? AND status='confirmed' ORDER BY child_id", [.text(itemID)]) { Self.text($0, 0) }
            .compactMap { $0 }
    }

    // MARK: - Groups

    func save(_ group: MemoryGroup) throws {
        try run("INSERT OR REPLACE INTO grp(id,kind,title,title_source,starts,ends,status,folder_name) VALUES(?,?,?,?,?,?,?,?)",
                [.text(group.id), .text(group.kind.rawValue), .text(group.title), .text(group.titleSource),
                 .real(group.starts.timeIntervalSince1970), .real(group.ends.timeIntervalSince1970), .text(group.status.rawValue),
                 .text(group.folderName)])
    }

    func add(itemIDs: [String], toGroup groupID: String) throws {
        for id in itemIDs { try run("INSERT OR IGNORE INTO grp_item(grp_id,item_id) VALUES(?,?)", [.text(groupID), .text(id)]) }
    }

    func groupIDs(of itemID: String) throws -> [String] {
        try rows("SELECT grp_id FROM grp_item WHERE item_id=? ORDER BY grp_id", [.text(itemID)]) { Self.text($0, 0) }.compactMap { $0 }
    }

    func itemIDs(inGroup groupID: String) throws -> [String] {
        try rows("SELECT item_id FROM grp_item WHERE grp_id=? ORDER BY item_id", [.text(groupID)]) { Self.text($0, 0) }.compactMap { $0 }
    }

    // MARK: - Milestones (rows only; rules come in Phase 1)

    func addMilestone(id: String, childID: String, title: String, status: MemoryDecision, itemIDs: [String], created: Date = Date()) throws {
        lock.lock()
        defer { lock.unlock() }
        try run("INSERT OR REPLACE INTO milestone(id,child_id,title,status,created) VALUES(?,?,?,?,?)",
                [.text(id), .text(childID), .text(title), .text(status.rawValue), .real(created.timeIntervalSince1970)])
        for item in itemIDs { try run("INSERT OR IGNORE INTO milestone_item(milestone_id,item_id) VALUES(?,?)", [.text(id), .text(item)]) }
    }

    func milestoneIDs(of itemID: String) throws -> [String] {
        try rows("SELECT milestone_id FROM milestone_item WHERE item_id=? ORDER BY milestone_id", [.text(itemID)]) { Self.text($0, 0) }
            .compactMap { $0 }
    }

    func milestoneCount(childID: String) throws -> Int {
        try rows("SELECT COUNT(*) FROM milestone WHERE child_id=?", [.text(childID)]) { Int(sqlite3_column_int64($0, 0)) }.first ?? 0
    }

    // MARK: - SQL

    enum Value {
        case text(String?), int(Int64?), real(Double?)
        static func bool(_ value: Bool) -> Value { .int(value ? 1 : 0) }
    }

    private static let itemColumns = "id,photo_id,cloud_id,digest,bytes,taken,media,year,lat,lon,on_phone,saved,saved_checked,protected,protected_by,left_phone"
    /// The same columns qualified with the table name, for joins.
    static var itemColumnList: String { itemColumns.split(separator: ",").map { "item.\($0)" }.joined(separator: ",") }
    static func readItemRow(_ s: OpaquePointer) -> MemoryItem { readItem(s) }

    private static func readItem(_ s: OpaquePointer) -> MemoryItem {
        MemoryItem(id: text(s, 0) ?? "", photoID: text(s, 1), cloudID: text(s, 2), digest: text(s, 3), bytes: int(s, 4),
                   taken: date(s, 5), media: Int(sqlite3_column_int64(s, 6)), year: int(s, 7).map(Int.init), lat: real(s, 8),
                   lon: real(s, 9), onPhone: sqlite3_column_int64(s, 10) != 0, saved: sqlite3_column_int64(s, 11) != 0,
                   savedChecked: date(s, 12), isProtected: sqlite3_column_int64(s, 13) != 0, protectedBy: text(s, 14),
                   leftPhone: date(s, 15))
    }

    static func text(_ s: OpaquePointer, _ column: Int32) -> String? {
        guard sqlite3_column_type(s, column) != SQLITE_NULL, let value = sqlite3_column_text(s, column) else { return nil }
        return String(cString: value)
    }

    static func int(_ s: OpaquePointer, _ column: Int32) -> Int64? {
        sqlite3_column_type(s, column) == SQLITE_NULL ? nil : sqlite3_column_int64(s, column)
    }

    static func real(_ s: OpaquePointer, _ column: Int32) -> Double? {
        sqlite3_column_type(s, column) == SQLITE_NULL ? nil : sqlite3_column_double(s, column)
    }

    static func date(_ s: OpaquePointer, _ column: Int32) -> Date? {
        real(s, column).map(Date.init(timeIntervalSince1970:))
    }

    func run(_ sql: String, _ values: [Value]) throws {
        lock.lock()
        defer { lock.unlock() }
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        bind(values, to: statement)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw error() }
    }

    func rows<T>(_ sql: String, _ values: [Value], _ read: (OpaquePointer) -> T) throws -> [T] {
        lock.lock()
        defer { lock.unlock() }
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        bind(values, to: statement)
        var result: [T] = []
        while true {
            let status = sqlite3_step(statement)
            if status == SQLITE_DONE { return result }
            guard status == SQLITE_ROW else { throw error() }
            result.append(read(statement))
        }
    }

    private func bind(_ values: [Value], to statement: OpaquePointer) {
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            switch value {
            case .text(let text?): sqlite3_bind_text(statement, index, text, -1, transient)
            case .int(let number?): sqlite3_bind_int64(statement, index, number)
            case .real(let number?): sqlite3_bind_double(statement, index, number)
            case .text(nil), .int(nil), .real(nil): sqlite3_bind_null(statement, index)
            }
        }
    }

    private func execute(_ sql: String) throws {
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else { throw error() }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw error() }
        return statement
    }

    private func error() -> NSError {
        NSError(domain: "MemoryStore", code: Int(sqlite3_errcode(database)), userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(database))])
    }
}

extension MemoryStore {
    /// Marks items saved from the archive list: a record whose Photos ID or fingerprint matches the item.
    /// Copies made by 1.0.x count too, where they already are; nothing is moved or copied again.
    func syncSaved(from records: [ArchivedRecord]) throws {
        for record in records {
            var targets: [MemoryItem] = []
            if let photoID = record.photoID, let item = try item(photoID: photoID) { targets.append(item) }
            for found in try items(digest: record.digest) where !targets.contains(where: { $0.id == found.id }) {
                targets.append(found)
            }
            for item in targets where !item.saved || (item.savedChecked ?? .distantPast) < record.date {
                try markSaved(itemID: item.id, digest: record.digest, bytes: record.bytes, checked: record.date)
            }
        }
    }
}
