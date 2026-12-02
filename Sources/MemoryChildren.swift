import Foundation
import SQLite3

/// A child's age in words, as the mockup writes it ("2 yrs 3 mos"). Birth dates are dates only, read in
/// the phone's calendar.
enum ChildAge {
    /// Whole years and months from `birth` to `date`, and the days left over. Nil before birth.
    static func parts(born birth: Date, at date: Date, calendar: Calendar = .current) -> (years: Int, months: Int, days: Int)? {
        let start = calendar.startOfDay(for: birth), end = calendar.startOfDay(for: date)
        guard end >= start else { return nil }
        let parts = calendar.dateComponents([.year, .month, .day], from: start, to: end)
        return (parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// The long form on Set up a child: "2 years, 3 months". Nil before birth.
    static func long(born birth: Date, at date: Date, calendar: Calendar = .current) -> String? {
        guard let age = parts(born: birth, at: date, calendar: calendar) else { return nil }
        var words: [String] = []
        if age.years > 0 { words.append("\(age.years) \(age.years == 1 ? "year" : "years")") }
        if age.months > 0 { words.append("\(age.months) \(age.months == 1 ? "month" : "months")") }
        if words.isEmpty { return "\(age.days) \(age.days == 1 ? "day" : "days")" }
        return words.joined(separator: ", ")
    }

    /// "2 yrs 3 mos", "1 yr", "5 mos", "12 days", "Newborn". Nil before birth.
    static func text(born birth: Date, at date: Date, calendar: Calendar = .current) -> String? {
        guard let age = parts(born: birth, at: date, calendar: calendar) else { return nil }
        var words: [String] = []
        if age.years > 0 { words.append("\(age.years) \(age.years == 1 ? "yr" : "yrs")") }
        if age.months > 0 { words.append("\(age.months) \(age.months == 1 ? "mo" : "mos")") }
        if words.isEmpty { return age.days == 0 ? "Newborn" : "\(age.days) \(age.days == 1 ? "day" : "days")" }
        return words.joined(separator: " ")
    }

    /// The child page's year line (mockup): "Age 1 to 2", "Age 4 months to 1", and "Newborn" for the birth
    /// year. From the age on Jan 1 (months while under one) to the age reached by Dec 31.
    static func yearSpan(born birth: Date, year: Int, calendar: Calendar = .current) -> String? {
        let bornYear = calendar.component(.year, from: birth)
        guard year >= bornYear else { return nil }
        if year == bornYear { return "Newborn" }
        guard let newYear = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
              let start = parts(born: birth, at: newYear, calendar: calendar) else { return nil }
        let from = start.years > 0 || start.months == 0 ? "\(start.years)" : "\(start.months) \(start.months == 1 ? "month" : "months")"
        return "Age \(from) to \(year - bornYear)"
    }
}

/// Which photos belong to which child (spec 3.2, ways 1 and 2; no face matching in 2.0).
enum MemoryChildren {
    /// A child's photos on the phone now: everything in their album (it keeps feeding the page as the parent
    /// adds to it), plus photos picked by hand, minus any the parent took out.
    static func photoIDs(of child: MemoryChild, assets: [AssetRecord], picked: Set<String>, removed: Set<String>) -> Set<String> {
        var result = picked
        if let album = child.albumID {
            for asset in assets where asset.albumIDs?.contains(album) == true { result.insert(asset.id) }
        }
        return result.subtracting(removed)
    }

    /// The folder a saved photo goes in (★ decision: a photo with two children is saved once, under Family).
    static func folderOwner(of photoID: String, membership: [String: Set<String>], children: [MemoryChild]) -> MemoryChild? {
        let holders = children.filter { membership[$0.id]?.contains(photoID) == true }
        return holders.count == 1 ? holders[0] : nil
    }

    /// Free covers one child; more need Pro (★ decision 7). Children already made are never hidden.
    static func canAdd(existing: Int, pro: Bool) -> Bool { existing == 0 || pro }
}

extension MemoryStore {
    /// Photos IDs (on the phone now) linked to a child with the given decision.
    func photoIDs(childID: String, status: MemoryDecision) throws -> Set<String> {
        Set(try rows("""
            SELECT item.photo_id FROM item_child JOIN item ON item.id = item_child.item_id
            WHERE item_child.child_id=? AND item_child.status=? AND item.photo_id IS NOT NULL
            """, [.text(childID), .text(status.rawValue)]) { Self.text($0, 0) }.compactMap { $0 })
    }

    /// The parent picked these photos for a child (or took them out, with `.rejected`).
    func set(photoIDs: [String], childID: String, to status: MemoryDecision, at date: Date = Date()) throws {
        for photo in photoIDs {
            guard let item = try item(photoID: photo) else { continue }
            try link(itemID: item.id, childID: childID, status: status, decided: date)
        }
    }

    func child(id: String) throws -> MemoryChild? { try children().first { $0.id == id } }

    /// Remembers that these photos are a child's (from their album), so they stay on the child's page after
    /// they leave the phone and the album. Never overrides the parent's own "not this child".
    func remember(photoIDs: Set<String>, childID: String) throws {
        let ids = Array(photoIDs)
        var start = 0
        while start < ids.count {
            let chunk = Array(ids[start..<min(start + 400, ids.count)])
            start += chunk.count
            let marks = Array(repeating: "?", count: chunk.count).joined(separator: ",")
            try run("""
                INSERT OR IGNORE INTO item_child(item_id,child_id,status) SELECT id, ?, 'confirmed' FROM item WHERE photo_id IN (\(marks))
                """, [MemoryStore.Value.text(childID)] + chunk.map { MemoryStore.Value.text($0) })
        }
    }

    /// A child's items that are only on the person's drive now.
    func awayItems(childID: String) throws -> [MemoryItem] {
        try rows("""
            SELECT \(Self.itemColumnList) FROM item_child JOIN item ON item.id = item_child.item_id
            WHERE item_child.child_id=? AND item_child.status='confirmed' AND item.photo_id IS NULL AND item.saved=1
            """, [.text(childID)], Self.readItemRow)
    }

    func milestoneCount(childID: String, status: MemoryDecision) throws -> Int {
        try rows("SELECT COUNT(*) FROM milestone WHERE child_id=? AND status=?", [.text(childID), .text(status.rawValue)]) {
            Int(sqlite3_column_int64($0, 0))
        }.first ?? 0
    }
}
