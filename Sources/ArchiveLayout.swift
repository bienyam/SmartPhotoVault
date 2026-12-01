import Foundation

/// Where a saved memory goes on the person's own storage (spec 4.1, mockup Save sheet):
/// `TidyAway/Abby/2026/First steps/IMG_4812.MOV`. A pure function, so every rule is tested directly.
enum ArchiveLayout {
    /// What decides one item's folder.
    struct Placement: Equatable, Sendable {
        /// Children confirmed in the photo. None or two or more → Family (★ decision: saved once, under Family).
        var childNames: [String]
        /// Capture date; nil → Undated.
        var taken: Date?
        /// A kept milestone of the child it belongs to; it gets its own folder inside the year (mockup:
        /// `TidyAway/Abby/2025/First word/`). Only used when the photo has one child.
        var milestone: String? = nil
        /// A kept event or trip, with its first day, for the folder inside the year. Suggested events don't count.
        var event: (title: String, starts: Date)? = nil

        static func == (a: Self, b: Self) -> Bool {
            a.childNames == b.childNames && a.taken == b.taken && a.milestone == b.milestone
                && a.event?.title == b.event?.title && a.event?.starts == b.event?.starts
        }
    }

    static let root = "TidyAway"
    static let family = "Family"
    static let undated = "Undated"

    /// The folder path for each item, relative to the folder the person picked. `inTidyAway` is false when
    /// that folder is already TidyAway's own (Google Drive's "TidyAway Archive", or a folder named TidyAway),
    /// so no second TidyAway folder is made inside it.
    static func paths(for placements: [String: Placement], inTidyAway: Bool = true, calendar: Calendar = .current) -> [String: String] {
        // Two different events with the same title in one year get their date added (★ decision 4).
        var titlesByYear: [String: Set<Date>] = [:]
        for placement in placements.values {
            guard let event = placement.event, let name = OnlineFolders.cleanName(event.title) else { continue }
            titlesByYear["\(year(placement.taken, calendar))/\(owner(placement))/\(name)", default: []].insert(event.starts)
        }
        var result: [String: String] = [:]
        for (id, placement) in placements {
            var parts = inTidyAway ? [root] : []
            parts.append(owner(placement))
            let yearName = year(placement.taken, calendar)
            parts.append(yearName)
            if placement.childNames.count == 1, let milestone = placement.milestone.flatMap(OnlineFolders.cleanName) {
                parts.append(milestone)
            } else if let event = placement.event, let name = OnlineFolders.cleanName(event.title) {
                let clash = (titlesByYear["\(yearName)/\(owner(placement))/\(name)"]?.count ?? 0) > 1
                parts.append(clash ? "\(name) (\(day(event.starts, calendar)))" : name)
            }
            result[id] = parts.joined(separator: "/")
        }
        return result
    }

    /// The child's folder name, or Family.
    static func owner(_ placement: Placement) -> String {
        guard placement.childNames.count == 1, let name = OnlineFolders.cleanName(placement.childNames[0]) else { return family }
        return name
    }

    private static func year(_ date: Date?, _ calendar: Calendar) -> String {
        date.map { String(calendar.component(.year, from: $0)) } ?? undated
    }

    /// "Jul 12", added only when two events share a name.
    private static func day(_ date: Date, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }
}
