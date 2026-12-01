import Foundation
import SQLite3
import Photos

/// An event or trip TidyAway suggests in Memories. Nothing is kept until the parent taps Keep; a kept one is
/// frozen in `memories.sqlite` (spec 3.3) and never recomputed.
struct MemoryEventSuggestion: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable { case event, trip }
    /// Stable for the same pictures: the kind and the first and last capture times. Used to remember a Skip.
    let id: String
    let kind: Kind
    var title: String
    let starts: Date
    let ends: Date
    let photoIDs: [String]
    /// Why it was suggested, in plain words ("Looks like a birthday cake").
    var reason: String
}

/// Finds events and trips for Memories (spec 3.3). Reuses the Archive tab's grouping with a lower floor,
/// names by moment or date, never by place (★ decision: no place names).
enum MemoryEvents {
    /// Memories' own floor; the Archive tab keeps `SmartGrouper.eventMinimum`.
    static let minimum = 8
    /// A child's birthday counts within this many days of the event.
    static let birthdayWindow = 3

    static func suggestions(assets: [AssetRecord], insights: [String: PhotoInsight], children: [MemoryChild] = [],
                            excluding kept: Set<String> = [], skipped: Set<String> = [],
                            calendar: Calendar = .current) -> [MemoryEventSuggestion] {
        let free = assets.filter { !kept.contains($0.id) }
        let segments = SmartGrouper.segments(in: free)
        let trips = SmartGrouper.trips(from: segments, calendar: calendar, minimum: minimum)
        let inTrips = Set(trips.flatMap(\.segmentIDs))
        var result: [MemoryEventSuggestion] = []
        for trip in trips {
            if let found = suggestion(.trip, trip.items, insights: insights, children: children, calendar: calendar) { result.append(found) }
        }
        for (index, segment) in segments.enumerated() where !inTrips.contains(index) && segment.count >= minimum {
            if let found = suggestion(.event, segment, insights: insights, children: children, calendar: calendar) { result.append(found) }
        }
        return result.filter { !skipped.contains($0.id) }.sorted { $0.starts > $1.starts }
    }

    private static func suggestion(_ kind: MemoryEventSuggestion.Kind, _ items: [AssetRecord], insights: [String: PhotoInsight],
                                   children: [MemoryChild], calendar: Calendar) -> MemoryEventSuggestion? {
        guard let first = items.first?.createdAt, let last = items.last?.createdAt else { return nil }
        let id = "\(kind.rawValue)-\(Int(first.timeIntervalSince1970))-\(Int(last.timeIntervalSince1970))"
        let moment = Recognition.moment(for: items, insights: insights)
        let cake = items.contains { insights[$0.id]?.labels.contains("birthday_cake") == true }
        var title: String
        var reason: String
        if cake, let child = children.first(where: { birthday(of: $0, near: first, calendar: calendar) != nil }),
           let age = birthday(of: child, near: first, calendar: calendar) {
            title = "\(child.name)'s \(ordinal(age)) birthday"
            reason = "Close to \(child.name)'s birthday, with a birthday cake"
        } else if let moment {
            title = (kind == .trip ? moment.moment.tripName : nil) ?? moment.moment.name
            reason = "Looks like \(moment.moment.words)"
        } else {
            title = kind == .trip ? "Trip, \(dates(first, last, calendar: calendar))" : day(first, calendar: calendar)
            reason = kind == .trip ? "Several days away from where you take most photos" : "Taken together on one day"
        }
        return MemoryEventSuggestion(id: id, kind: kind, title: title, starts: first, ends: last, photoIDs: items.map(\.id), reason: reason)
    }

    /// The age the child turns on a birthday within `birthdayWindow` days of `date`, or nil.
    static func birthday(of child: MemoryChild, near date: Date, calendar: Calendar) -> Int? {
        let born = calendar.dateComponents([.year, .month, .day], from: child.birthDate)
        let year = calendar.component(.year, from: date)
        for candidate in [year - 1, year, year + 1] {
            guard let birthday = calendar.date(from: DateComponents(year: candidate, month: born.month, day: born.day)),
                  let age = born.year.map({ candidate - $0 }), age >= 1 else { continue }
            let days = abs(calendar.dateComponents([.day], from: calendar.startOfDay(for: birthday), to: calendar.startOfDay(for: date)).day ?? 99)
            if days <= birthdayWindow { return age }
        }
        return nil
    }

    static func ordinal(_ number: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        return formatter.string(from: NSNumber(value: number)) ?? "\(number)"
    }

    /// "Saturday, March 14" (spec 3.3: a date name until renamed).
    static func day(_ date: Date, calendar: Calendar) -> String {
        format(date, calendar, "EEEEMMMMd")
    }

    /// The small line under an event: "Aug 28, 2026", or "Aug 14 to 16" for several days this year (mockup).
    static func dates(_ start: Date, _ end: Date, calendar: Calendar, now: Date = .now) -> String {
        if calendar.isDate(start, inSameDayAs: end) { return format(start, calendar, "MMMdyyyy") }
        let thisYear = calendar.component(.year, from: start) == calendar.component(.year, from: now)
        let sameMonth = calendar.isDate(start, equalTo: end, toGranularity: .month)
        let tail = sameMonth ? format(end, calendar, "d") : format(end, calendar, "MMMd")
        let range = "\(format(start, calendar, "MMMd")) to \(tail)"
        return thisYear ? range : "\(range), \(calendar.component(.year, from: end))"
    }

    private static func format(_ date: Date, _ calendar: Calendar, _ template: String) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? .current
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }
}

extension MemoryStore {
    /// Keeps a suggested event: its title and members are written once and never recomputed.
    func keep(_ suggestion: MemoryEventSuggestion, title: String? = nil, itemIDs: [String]) throws {
        let group = MemoryGroup(id: suggestion.id, kind: suggestion.kind == .trip ? .trip : .event,
                                title: title ?? suggestion.title, titleSource: title == nil ? "suggested" : "parent",
                                starts: suggestion.starts, ends: suggestion.ends, status: .confirmed)
        try save(group)
        try add(itemIDs: itemIDs, toGroup: group.id)
        try markSeen(suggestion.id, outcome: "kept")
    }

    func rename(groupID: String, to title: String) throws {
        try run("UPDATE grp SET title=?, title_source='parent' WHERE id=?", [.text(title), .text(groupID)])
    }

    /// A skipped suggestion stays skipped.
    func markSeen(_ key: String, outcome: String, at date: Date = Date()) throws {
        try run("INSERT OR REPLACE INTO suggestion_seen(key,decided,outcome) VALUES(?,?,?)",
                [.text(key), .real(date.timeIntervalSince1970), .text(outcome)])
    }

    func seenKeys() throws -> Set<String> {
        Set(try rows("SELECT key FROM suggestion_seen", []) { Self.text($0, 0) }.compactMap { $0 })
    }

    /// Kept events and trips, newest first.
    func keptGroups() throws -> [MemoryGroup] {
        try rows("""
            SELECT id,kind,title,title_source,starts,ends,status,folder_name FROM grp
            WHERE status='confirmed' AND kind IN ('event','trip') ORDER BY starts DESC
            """, []) { s in
            MemoryGroup(id: Self.text(s, 0) ?? "", kind: MemoryGroup.Kind(rawValue: Self.text(s, 1) ?? "") ?? .event,
                        title: Self.text(s, 2) ?? "", titleSource: Self.text(s, 3) ?? "suggested",
                        starts: Date(timeIntervalSince1970: sqlite3_column_double(s, 4)),
                        ends: Date(timeIntervalSince1970: sqlite3_column_double(s, 5)),
                        status: MemoryGroup.Status(rawValue: Self.text(s, 6) ?? "") ?? .confirmed, folderName: Self.text(s, 7))
        }
    }

    /// Items of a kept group that are only on the person's drive now.
    func awayItems(inGroup groupID: String) throws -> [MemoryItem] {
        try rows("""
            SELECT \(Self.itemColumnList) FROM grp_item JOIN item ON item.id = grp_item.item_id
            WHERE grp_item.grp_id=? AND item.photo_id IS NULL AND item.saved=1
            """, [.text(groupID)], Self.readItemRow)
    }

    /// Photos IDs of the items in a kept group that are on the phone now.
    func photoIDs(inGroup groupID: String) throws -> [String] {
        try rows("SELECT item.photo_id FROM grp_item JOIN item ON item.id = grp_item.item_id WHERE grp_item.grp_id=? AND item.photo_id IS NOT NULL",
                 [.text(groupID)]) { Self.text($0, 0) }.compactMap { $0 }
    }
}
