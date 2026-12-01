import Foundation
import Photos

/// A milestone TidyAway may suggest: a rule, the child, the pictures that made it think so, and a plain reason.
/// Never kept until the parent says so (spec 3.4).
struct MilestoneSuggestion: Equatable, Sendable {
    /// One per rule and child, such as "first-steps" or "birthday-2". A turned-down rule is never offered again.
    let rule: String
    let title: String
    let date: Date
    let photoIDs: [String]
    /// The cover: the first picture that made the rule fire.
    var coverPhotoID: String? { photoIDs.first }
    /// "A 14-second video from when Abby was 11 months old."
    let reason: String
}

/// The rules table (spec 3.4). Each is a pure function of the child's pictures, so each is tested on made-up
/// records. Anything inferred from age and a video is worded as a question: TidyAway can't see a first step.
/// Labels used here are ones `Recognition.known` already keeps and `RecognitionTests` checks.
enum MilestoneRules {
    /// Rules that infer from age and a video or a time of day. Always asked as a question ("Looks like …"),
    /// and the reason ends "Only you know for sure."
    static let guesses: Set<String> = ["first-steps", "first-words", "first-school-day"]

    static func isGuess(_ rule: String?) -> Bool { rule.map(guesses.contains) ?? false }

    struct Input {
        let child: MemoryChild
        /// The child's pictures on the phone, any order.
        let records: [AssetRecord]
        let insights: [String: PhotoInsight]
        let facts: [String: AssetFacts]
        /// Trips found in the whole library, so the child's first trip can be named.
        var trips: [[String]] = []
        var calendar: Calendar = .current
    }

    static func suggestions(_ input: Input, decided: Set<String> = []) -> [MilestoneSuggestion] {
        let rules: [(Input) -> [MilestoneSuggestion]] = [firstDays, birthdays, firstSteps, firstWords, firstDayOfSchool, firstTimes, firstTrip]
        return rules.flatMap { $0(input) }.filter { !decided.contains($0.rule) }.sorted { $0.date < $1.date }
    }

    // MARK: Rules

    /// Birth and first days: any pictures in the first 14 days.
    static func firstDays(_ input: Input) -> [MilestoneSuggestion] {
        let found = dated(input).filter { age(input, $0.date).map { $0.days < 15 && $0.months == 0 && $0.years == 0 } == true }
        guard let first = found.first else { return [] }
        return [MilestoneSuggestion(rule: "first-days", title: "\(input.child.name)'s first days", date: first.date,
                                    photoIDs: found.map(\.record.id), reason: "Pictures from \(input.child.name)'s first two weeks.")]
    }

    /// Each birthday: pictures within 3 days of it. A birthday cake makes it surer, but isn't needed.
    static func birthdays(_ input: Input) -> [MilestoneSuggestion] {
        var byAge: [Int: [(record: AssetRecord, date: Date)]] = [:]
        for entry in dated(input) {
            if let turned = MemoryEvents.birthday(of: input.child, near: entry.date, calendar: input.calendar) {
                byAge[turned, default: []].append(entry)
            }
        }
        return byAge.keys.sorted().compactMap { turned in
            guard let found = byAge[turned], let first = found.first else { return nil }
            let cake = found.contains { input.insights[$0.record.id]?.labels.contains("birthday_cake") == true }
            return MilestoneSuggestion(rule: "birthday-\(turned)", title: "\(input.child.name)'s \(MemoryEvents.ordinal(turned)) birthday",
                                       date: first.date, photoIDs: ordered(found, cake: cake, input: input),
                                       reason: cake ? "Pictures with a birthday cake, on \(input.child.name)'s birthday."
                                                    : "Pictures from \(input.child.name)'s birthday.")
        }
    }

    /// First steps: several short videos (5 to 60 s) within a few days, at 9 to 18 months.
    static func firstSteps(_ input: Input) -> [MilestoneSuggestion] {
        let videos = shortVideos(input, months: 9...18)
        guard let run = firstRun(videos, within: 4 * 86_400, count: 2), let first = run.first else { return [] }
        return [MilestoneSuggestion(rule: "first-steps", title: "\(input.child.name)'s first steps", date: first.date,
                                    photoIDs: run.map(\.record.id), reason: videoReason(input, first))]
    }

    /// First words: a short video close on a face, at 10 to 24 months.
    static func firstWords(_ input: Input) -> [MilestoneSuggestion] {
        let found = shortVideos(input, months: 10...24).filter { input.insights[$0.record.id]?.closeFace == true }
        guard let first = found.first else { return [] }
        return [MilestoneSuggestion(rule: "first-words", title: "\(input.child.name)'s first words", date: first.date,
                                    photoIDs: [first.record.id], reason: videoReason(input, first))]
    }

    /// First day of school: a weekday morning picture in late August to mid September, at 3 to 6.
    static func firstDayOfSchool(_ input: Input) -> [MilestoneSuggestion] {
        let calendar = input.calendar
        let found = dated(input).filter { entry in
            guard let age = age(input, entry.date), (3...6).contains(age.years) else { return false }
            let parts = calendar.dateComponents([.month, .day, .hour, .weekday], from: entry.date)
            let window = (parts.month == 8 && (parts.day ?? 0) >= 15) || (parts.month == 9 && (parts.day ?? 99) <= 15)
            return window && (2...6).contains(parts.weekday ?? 0) && (6..<10).contains(parts.hour ?? 0)
        }
        guard let first = found.first else { return [] }
        let day = found.filter { calendar.isDate($0.date, inSameDayAs: first.date) }
        return [MilestoneSuggestion(rule: "first-school-day", title: "\(input.child.name)'s first day of school", date: first.date,
                                    photoIDs: day.map(\.record.id),
                                    reason: "A weekday morning in early September, when \(input.child.name) was \(ChildAge.text(born: input.child.birthDate, at: first.date, calendar: calendar) ?? "small"). Only you know for sure.")]
    }

    /// First Christmas, first snow, first time at the beach: the first picture with that label.
    static func firstTimes(_ input: Input) -> [MilestoneSuggestion] {
        let kinds: [(rule: String, labels: Set<String>, title: String, words: String)] = [
            ("first-christmas", ["christmas_tree", "christmas_decoration"], "\(input.child.name)'s first Christmas", "a Christmas tree"),
            ("first-snow", ["snow"], "\(input.child.name)'s first snow", "snow"),
            ("first-beach", ["beach"], "\(input.child.name)'s first time at the beach", "a beach"),
            ("graduation", ["graduation"], "\(input.child.name)'s graduation", "a graduation"),
        ]
        let all = dated(input)
        return kinds.compactMap { kind in
            guard let first = all.first(where: { !kind.labels.isDisjoint(with: input.insights[$0.record.id]?.labels ?? []) }) else { return nil }
            let day = all.filter { input.calendar.isDate($0.date, inSameDayAs: first.date) }
            return MilestoneSuggestion(rule: kind.rule, title: kind.title, date: first.date, photoIDs: day.map(\.record.id),
                                       reason: "The first picture of \(input.child.name) with \(kind.words).")
        }
    }

    /// First trip: the first trip (nights away) that has pictures of the child.
    static func firstTrip(_ input: Input) -> [MilestoneSuggestion] {
        let mine = Dictionary(uniqueKeysWithValues: dated(input).map { ($0.record.id, $0.date) })
        let trips = input.trips.map { $0.filter { mine[$0] != nil } }.filter { !$0.isEmpty }
        guard let trip = trips.min(by: { (mine[$0[0]] ?? .distantFuture) < (mine[$1[0]] ?? .distantFuture) }),
              let start = trip.compactMap({ mine[$0] }).min() else { return [] }
        return [MilestoneSuggestion(rule: "first-trip", title: "\(input.child.name)'s first trip", date: start, photoIDs: trip,
                                    reason: "The first trip away with pictures of \(input.child.name).")]
    }

    // MARK: Helpers

    private static func dated(_ input: Input) -> [(record: AssetRecord, date: Date)] {
        input.records.compactMap { record in record.createdAt.map { (record, $0) } }
            .filter { $0.date >= input.calendar.startOfDay(for: input.child.birthDate) }
            .sorted { $0.date == $1.date ? $0.record.id < $1.record.id : $0.date < $1.date }
    }

    private static func age(_ input: Input, _ date: Date) -> (years: Int, months: Int, days: Int)? {
        ChildAge.parts(born: input.child.birthDate, at: date, calendar: input.calendar)
    }

    private static func shortVideos(_ input: Input, months: ClosedRange<Int>) -> [(record: AssetRecord, date: Date)] {
        dated(input).filter { entry in
            guard entry.record.mediaType == PHAssetMediaType.video.rawValue,
                  let duration = input.facts[entry.record.id]?.duration, (5...60).contains(duration),
                  let age = age(input, entry.date) else { return false }
            return months.contains(age.years * 12 + age.months)
        }
    }

    /// The first `count` items that fall within `window` seconds of each other.
    private static func firstRun(_ items: [(record: AssetRecord, date: Date)], within window: TimeInterval,
                                 count: Int) -> [(record: AssetRecord, date: Date)]? {
        for (index, start) in items.enumerated() {
            let run = items[index...].prefix { $0.date.timeIntervalSince(start.date) <= window }
            if run.count >= count { return Array(run) }
        }
        return nil
    }

    private static func videoReason(_ input: Input, _ entry: (record: AssetRecord, date: Date)) -> String {
        let seconds = Int((input.facts[entry.record.id]?.duration ?? 0).rounded())
        let age = age(input, entry.date).map { $0.years * 12 + $0.months } ?? 0
        return "A \(seconds)-second video from when \(input.child.name) was \(age) \(age == 1 ? "month" : "months") old. Only you know for sure."
    }

    private static func ordered(_ found: [(record: AssetRecord, date: Date)], cake: Bool, input: Input) -> [String] {
        guard cake else { return found.map(\.record.id) }
        let withCake = found.filter { input.insights[$0.record.id]?.labels.contains("birthday_cake") == true }
        return withCake.map(\.record.id) + found.filter { entry in !withCake.contains { $0.record.id == entry.record.id } }.map(\.record.id)
    }
}

extension MemoryStore {
    /// Kept milestones of a child with the Photos IDs (on the phone now) of their pictures, for saving into folders.
    func keptMilestonePhotos(childID: String) throws -> [(title: String, photoIDs: [String])] {
        let found = try rows("""
            SELECT m.title, item.photo_id FROM milestone m JOIN milestone_item mi ON mi.milestone_id = m.id
            JOIN item ON item.id = mi.item_id WHERE m.child_id=? AND m.status='confirmed' AND item.photo_id IS NOT NULL
            ORDER BY m.id
            """, [.text(childID)]) { (Self.text($0, 0) ?? "", Self.text($0, 1) ?? "") }
        var order: [String] = []
        var photos: [String: [String]] = [:]
        for (title, photo) in found {
            if photos[title] == nil { order.append(title) }
            photos[title, default: []].append(photo)
        }
        return order.map { ($0, photos[$0] ?? []) }
    }

    /// Rules already suggested, kept or turned down for this child, so none is offered twice.
    func decidedRules(childID: String) throws -> Set<String> {
        Set(try rows("SELECT rule FROM milestone WHERE child_id=? AND rule IS NOT NULL", [.text(childID)]) { Self.text($0, 0) }.compactMap { $0 })
    }

    /// Writes new suggestions as `suggested` milestones with their pictures.
    func addSuggestions(_ suggestions: [MilestoneSuggestion], childID: String, at date: Date = Date()) throws {
        for suggestion in suggestions {
            let items = try items(forPhotos: suggestion.photoIDs.map { (photoID: $0, taken: nil as Date?, media: PHAssetMediaType.image.rawValue) })
            let id = "\(childID)-\(suggestion.rule)"
            try run("""
                INSERT OR IGNORE INTO milestone(id,child_id,rule,title,date,status,cover_item,created,reason)
                VALUES(?,?,?,?,?,'suggested',?,?,?)
                """, [.text(id), .text(childID), .text(suggestion.rule), .text(suggestion.title),
                      .real(suggestion.date.timeIntervalSince1970), .text(suggestion.coverPhotoID.flatMap { items[$0]?.id }),
                      .real(date.timeIntervalSince1970), .text(suggestion.reason)])
            for photo in suggestion.photoIDs {
                if let item = items[photo] {
                    try run("INSERT OR IGNORE INTO milestone_item(milestone_id,item_id) VALUES(?,?)", [.text(id), .text(item.id)])
                }
            }
        }
    }

    /// The parent's answer. Keeping protects the cover (spec 5.1: milestone covers are protected best).
    func decide(milestoneID: String, keep: Bool, title: String? = nil, at date: Date = Date()) throws {
        try run("UPDATE milestone SET status=?, decided=?, title=COALESCE(?, title) WHERE id=?",
                [.text(keep ? MemoryDecision.confirmed.rawValue : MemoryDecision.rejected.rawValue), .real(date.timeIntervalSince1970),
                 .text(title), .text(milestoneID)])
        guard keep else { return }
        let covers = try rows("SELECT cover_item FROM milestone WHERE id=? AND cover_item IS NOT NULL", [.text(milestoneID)]) { Self.text($0, 0) }
        for case let cover? in covers { try setProtected(itemID: cover, true, by: "milestone") }
    }
}
