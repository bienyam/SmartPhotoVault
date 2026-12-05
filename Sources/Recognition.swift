import Foundation
import Photos

/// Turns recognized labels into things people say: "Beach trip", "Birthday party", "Receipts and papers".
enum Recognition {
    struct Moment {
        let name: String
        /// Used instead when the group is a trip of several days.
        var tripName: String? = nil
        let labels: Set<String>
        /// The share of pictures that must show it.
        let share: Double
        let minimum: Int
        /// What the reason says, such as "beach or sea".
        let words: String
    }

    /// The most telling first: one cake says more about a day than fifty faces.
    static let moments: [Moment] = [
        Moment(name: "Wedding", labels: ["wedding", "wedding_dress", "wedding_cake", "bride", "groom"], share: 0.06, minimum: 4, words: "a wedding"),
        Moment(name: "Birthday party", labels: ["birthday_cake"], share: 0.02, minimum: 2, words: "a birthday cake"),
        Moment(name: "Graduation", labels: ["graduation"], share: 0.05, minimum: 3, words: "a graduation"),
        Moment(name: "Christmas", labels: ["christmas_tree", "christmas_decoration"], share: 0.06, minimum: 4, words: "a Christmas tree"),
        Moment(name: "Fireworks", labels: ["fireworks"], share: 0.12, minimum: 4, words: "fireworks"),
        Moment(name: "Concert", labels: ["concert"], share: 0.15, minimum: 4, words: "a concert"),
        Moment(name: "Amusement park", labels: ["amusement_park", "rollercoaster", "ferris_wheel"], share: 0.08, minimum: 4, words: "rides"),
        Moment(name: "Game day", labels: ["stadium"], share: 0.15, minimum: 5, words: "a stadium"),
        Moment(name: "Snow day", tripName: "Snow trip", labels: ["snow", "skiing", "snowboarding"], share: 0.22, minimum: 6, words: "snow"),
        Moment(name: "Beach day", tripName: "Beach trip", labels: ["beach"], share: 0.22, minimum: 6, words: "a beach"),
        Moment(name: "Mountains", tripName: "Mountain trip", labels: ["mountain"], share: 0.25, minimum: 6, words: "mountains")
    ]

    struct Topic {
        let id: String
        let name: String
        let labels: Set<String>
        let words: String
        /// Fewer is enough for things nobody means to keep, like a parking spot.
        var minimum = SmartGrouper.topicMinimum
    }

    /// Every label here is checked against the iPhone's own list by a test. The first ones are the
    /// pictures people take as a reminder and forget: papers, screens, cards, parking, shopping.
    static let topics: [Topic] = [
        Topic(id: "papers", name: "Receipts and papers", labels: ["receipt", "document", "printed_page", "newspaper", "checkbook"], words: "receipts or documents"),
        Topic(id: "notes", name: "Notes and handwriting", labels: ["handwriting", "sticky_note"], words: "handwritten notes", minimum: 8),
        Topic(id: "whiteboards", name: "Whiteboards and slides", labels: ["whiteboard", "chalkboard", "flipchart", "diagram", "chart"], words: "whiteboards, slides or charts", minimum: 8),
        Topic(id: "screens", name: "Photos of screens", labels: ["computer_monitor", "television", "laptop", "screenshot"], words: "a screen", minimum: 8),
        Topic(id: "cards", name: "Cards, tickets and IDs", labels: ["credit_card", "gift_card", "ticket", "passport"], words: "cards, tickets or IDs", minimum: 5),
        Topic(id: "parking", name: "Parking spots and signs", labels: ["parking_lot", "license_plate", "street_sign", "sign"], words: "parking or signs", minimum: 8),
        Topic(id: "shopping", name: "Shopping", labels: ["interior_shop", "shopping_cart", "storefront", "shoes"], words: "shops or things to buy", minimum: 8),
        Topic(id: "drawings", name: "Drawings and saved images", labels: ["illustrations", "graffiti"], words: "drawings or illustrations"),
        Topic(id: "food", name: "Food and drinks", labels: ["food", "dessert", "coffee", "cocktail", "wine", "beer"], words: "food or drinks"),
        Topic(id: "pets", name: "Pets", labels: ["dog", "cat", "adult_cat"], words: "dogs or cats"),
        Topic(id: "scenery", name: "Sunsets and scenery", labels: ["sunset_sunrise", "mountain"], words: "sunsets or mountains"),
        Topic(id: "flowers", name: "Flowers", labels: ["flower"], words: "flowers"),
        Topic(id: "cars", name: "Cars", labels: ["car", "sportscar"], words: "cars"),
        Topic(id: "art", name: "Art", labels: ["art"], words: "art")
    ]

    /// Pictures taken as a reminder: the easiest to let go of.
    static let reminders: Set<String> = Set(topics.filter { ["papers", "notes", "whiteboards", "screens", "parking", "shopping"].contains($0.id) }.flatMap(\.labels))

    /// The only labels that are kept.
    static let known: Set<String> = moments.reduce(into: Set(topics.flatMap(\.labels))) { $0.formUnion($1.labels) }

    /// The name that fits a set of pictures, with how many of them show it. Nil when nothing stands out.
    static func moment(for records: [AssetRecord], insights: [String: PhotoInsight]) -> (moment: Moment, share: Double)? {
        let looked = records.compactMap { insights[$0.id] }
        // Too few results so far would name a day after its first pictures.
        guard looked.count >= 10, Double(looked.count) >= Double(records.count) * 0.6 else { return nil }
        for moment in moments {
            let hits = looked.reduce(0) { $0 + (moment.labels.isDisjoint(with: $1.labels) ? 0 : 1) }
            let share = Double(hits) / Double(looked.count)
            if hits >= moment.minimum, share >= moment.share { return (moment, share) }
        }
        return nil
    }
}

extension SmartGrouper {
    static let topicMinimum = 15
    static let goals: [Int64] = [5, 10, 20]

    /// Everything, named by what it shows when that is known.
    static func groups(in snapshot: ScanSnapshot, insights: [String: PhotoInsight], facts: [String: AssetFacts],
                       now: Date = .now, calendar: Calendar = .current) -> [SmartGroup] {
        var result = groups(in: snapshot, now: now, calendar: calendar).map { named($0, insights: insights) }
        if let same = sameShots(in: snapshot.assets, insights: insights, facts: facts) { result.append(same) }
        result += topics(in: snapshot.assets, insights: insights)
        result += videoGroups(in: snapshot.assets, facts: facts)
        return result
    }

    private static func named(_ group: SmartGroup, insights: [String: PhotoInsight]) -> SmartGroup {
        guard group.kind == .event || group.kind == .trip,
              let found = Recognition.moment(for: group.records, insights: insights) else { return group }
        var group = group
        group.when = group.title
        group.title = (group.kind == .trip ? found.moment.tripName : nil) ?? found.moment.name
        let percent = Int((found.share * 100).rounded())
        group.reason = "Looks like \(found.moment.words), in \(percent)% of the pictures"
        return group
    }

    // MARK: - Same shot

    /// Look-alike sets, each in the order taken. Photos are linked by `sameAs` to an earlier photo in
    /// the same set (not necessarily the one just before), so every linked group is one series.
    static func series(in assets: [AssetRecord], insights: [String: PhotoInsight]) -> [[AssetRecord]] {
        let photos = assets
            .filter { $0.mediaType == PHAssetMediaType.image.rawValue && $0.createdAt != nil && $0.isScreenshot != true }
            .sorted { $0.createdAt! == $1.createdAt! ? $0.id < $1.id : $0.createdAt! < $1.createdAt! }
        let present = Set(photos.map(\.id))
        var roots: [String: String] = [:]
        func root(_ id: String) -> String {
            if let known = roots[id] { return known }
            var path = [id]
            var seen: Set<String> = [id]
            var current = id
            while let next = insights[current]?.sameAs, present.contains(next), seen.insert(next).inserted {
                if let known = roots[next] {
                    current = known
                    break
                }
                path.append(next)
                current = next
            }
            for step in path { roots[step] = current }
            return current
        }
        var sets: [String: [AssetRecord]] = [:]
        var order: [String] = []
        for photo in photos {
            let key = root(photo.id)
            if sets[key] == nil { order.append(key) }
            sets[key, default: []].append(photo)
        }
        return order.compactMap { sets[$0] }.filter { $0.count > 1 }
    }

    /// What the best-shot pick knows about one photo.
    static func shot(_ record: AssetRecord, insights: [String: PhotoInsight], facts: [String: AssetFacts]) -> LookAlikeBest.Shot {
        let insight = insights[record.id]
        return LookAlikeBest.Shot(id: record.id, favorite: record.favorite, keptForGood: record.keptForGood,
                                  edited: facts[record.id]?.edited ?? false, sharpness: insight?.sharpness ?? 0,
                                  faces: insight?.faces, eyesOpen: insight?.eyesOpen,
                                  faceQuality: insight?.faceQuality, aesthetics: insight?.aesthetics)
    }

    /// The one that stays on the iPhone, with why: a favorite, then one kept for good, then one the
    /// person edited, then the best shot (eyes open, clear faces, sharp, best looking).
    static func bestWithReason(of series: [AssetRecord], insights: [String: PhotoInsight],
                               facts: [String: AssetFacts]) -> (record: AssetRecord, reason: String)? {
        guard let pick = LookAlikeBest.pick(series.map { shot($0, insights: insights, facts: facts) }),
              let record = series.first(where: { $0.id == pick.id }) else { return nil }
        return (record, pick.reason)
    }

    static func best(of series: [AssetRecord], insights: [String: PhotoInsight], facts: [String: AssetFacts]) -> AssetRecord? {
        bestWithReason(of: series, insights: insights, facts: facts)?.record
    }

    static func extras(in assets: [AssetRecord], insights: [String: PhotoInsight], facts: [String: AssetFacts]) -> [AssetRecord] {
        Self.series(in: assets, insights: insights).flatMap { series -> [AssetRecord] in
            guard let best = Self.best(of: series, insights: insights, facts: facts) else { return [] }
            return series.filter { $0.id != best.id && !$0.keptForGood && !(facts[$0.id]?.edited ?? false) }
        }
    }

    private static func sameShots(in assets: [AssetRecord], insights: [String: PhotoInsight], facts: [String: AssetFacts]) -> SmartGroup? {
        let all = extras(in: assets, insights: insights, facts: facts)
        let ready = all.filter(canArchive)
        guard ready.count >= 5 else { return nil }
        // Each set with the photo that stays, so the list can show it locked beside the ones that move.
        let readyIDs = Set(ready.map(\.id))
        let sets = CleanupGrouper.keepSets(in: assets, insights: insights, facts: facts).compactMap { set -> KeepSet? in
            let moving = set.extras.filter { readyIDs.contains($0.id) }
            return moving.isEmpty ? nil : KeepSet(keep: set.keep, extras: moving, because: set.because, protectedKeep: set.protectedKeep)
        }
        return SmartGroup(id: "same-shots", kind: .sameShots, title: "Same shot, \(ready.count.formatted()) times",
                          reason: "Taken moments apart and look alike. The best shot stays on your \(Device.name)",
                          records: ready, notYet: all.count - ready.count, when: "best stays", sets: sets)
    }

    // MARK: - Topics

    private static func topics(in assets: [AssetRecord], insights: [String: PhotoInsight]) -> [SmartGroup] {
        Recognition.topics.compactMap { topic -> SmartGroup? in
            let all = assets
                .filter { !$0.keptForGood && !topic.labels.isDisjoint(with: insights[$0.id]?.labels ?? []) }
                .sorted { ($0.createdAt ?? .distantPast, $0.id) < ($1.createdAt ?? .distantPast, $1.id) }
            let ready = all.filter(canArchive)
            guard ready.count >= topic.minimum else { return nil }
            return SmartGroup(id: "topic-\(topic.id)", kind: .topic, title: topic.name, reason: "Looks like \(topic.words)",
                              records: ready, notYet: all.count - ready.count)
        }
        .appending(darkShots(in: assets, insights: insights))
        .sorted { $0.bytes > $1.bytes }
    }

    /// Below this average light a photo shows next to nothing: taken in a pocket, a bag or the dark.
    static let darkLevel = 14.0

    /// Photos too dark to see anything in. Almost always taken by accident.
    private static func darkShots(in assets: [AssetRecord], insights: [String: PhotoInsight]) -> SmartGroup? {
        let all = assets
            .filter { record in
                guard record.mediaType == PHAssetMediaType.image.rawValue, !record.keptForGood,
                      let light = insights[record.id]?.brightness else { return false }
                return light < darkLevel
            }
            .sorted { ($0.createdAt ?? .distantPast, $0.id) < ($1.createdAt ?? .distantPast, $1.id) }
        let ready = all.filter(canArchive)
        guard ready.count >= 5 else { return nil }
        return SmartGroup(id: "topic-dark", kind: .topic, title: "Too dark to see", reason: "Almost black, often taken by accident",
                          records: ready, notYet: all.count - ready.count)
    }

    // MARK: - Videos

    private static func videoGroups(in assets: [AssetRecord], facts: [String: AssetFacts]) -> [SmartGroup] {
        let videos = assets
            .filter { $0.mediaType == PHAssetMediaType.video.rawValue && !$0.keptForGood }
            .sorted { $0.displayBytes == $1.displayBytes ? $0.id < $1.id : $0.displayBytes > $1.displayBytes }
        func group(_ id: String, _ title: String, _ reason: String, _ matches: (AssetRecord) -> Bool) -> SmartGroup? {
            let all = videos.filter(matches)
            let ready = all.filter(canArchive)
            guard !ready.isEmpty else { return nil }
            return SmartGroup(id: id, kind: .videos, title: title, reason: reason, records: ready, notYet: all.count - ready.count)
        }
        return [
            group("long-videos", "Long videos", "Over 5 minutes") { (facts[$0.id]?.duration ?? 0) > 300 },
            group("4k-videos", "4K videos", "Recorded in 4K") { max($0.pixelWidth ?? 0, $0.pixelHeight ?? 0) >= 3840 },
            group("time-lapse", "Time-lapse", "Recorded as time-lapse") { PHAssetMediaSubtype(rawValue: $0.subtypes ?? 0).contains(.videoTimelapse) },
            // Marked by iOS when the screen was recorded.
            group("screen-recordings", "Screen recordings", "Recorded from your screen") { ($0.subtypes ?? 0) & 524_288 != 0 }
        ].compactMap { $0 }
    }

    // MARK: - A pick that reaches a goal

    /// How likely an item is to be fine off the iPhone. Nil means it is never picked.
    static func score(_ record: AssetRecord, insight: PhotoInsight?, facts: AssetFacts?, extra: Bool, now: Date) -> Double? {
        guard !record.keptForGood, canArchive(record), let taken = record.createdAt else { return nil }
        let days = now.timeIntervalSince(taken) / 86_400
        var score = min(Double(record.displayBytes) / 100_000_000, 5)
        if days > 730 { score += 2 }
        if extra { score += 3 }
        if let labels = insight?.labels, !Recognition.reminders.isDisjoint(with: labels) { score += 2 }
        if (facts?.duration ?? 0) > 300 { score += 1 }
        if days < 90 { score -= 4 }
        if facts?.edited == true { score -= 4 }
        if !(record.albumIDs ?? []).isEmpty { score -= 3 }
        if insight?.closeFace == true { score -= 1 }
        return score > 0.5 ? score : nil
    }

    /// Enough to reach a goal, what is least likely to be missed first.
    static func pick(goal gigabytes: Int64, in assets: [AssetRecord], insights: [String: PhotoInsight], facts: [String: AssetFacts],
                     now: Date = .now) -> SmartGroup? {
        let extras = Set(Self.extras(in: assets, insights: insights, facts: facts).map(\.id))
        let ranked = assets
            .compactMap { record in
                score(record, insight: insights[record.id], facts: facts[record.id], extra: extras.contains(record.id), now: now).map { (record, $0) }
            }
            .sorted { $0.1 == $1.1 ? ($0.0.displayBytes, $1.0.id) > ($1.0.displayBytes, $0.0.id) : $0.1 > $1.1 }
        let goal = gigabytes * 1_000_000_000
        var chosen: [AssetRecord] = []
        var bytes: Int64 = 0
        for (record, _) in ranked where bytes < goal {
            chosen.append(record)
            bytes += record.displayBytes
        }
        guard !chosen.isEmpty else { return nil }
        let videos = chosen.filter { $0.mediaType == PHAssetMediaType.video.rawValue }.count
        let same = chosen.filter { extras.contains($0.id) }.count
        var parts: [String] = []
        if videos > 0 { parts.append("\(videos.formatted()) \(videos == 1 ? "video" : "videos")") }
        if same > 0 { parts.append("\(same.formatted()) \(same == 1 ? "extra" : "extras")") }
        let rest = chosen.count - videos - same
        if rest > 0 { parts.append("\(rest.formatted()) \(rest == 1 ? "photo" : "photos")") }
        return SmartGroup(id: "pick-\(gigabytes)", kind: .pick, title: "Your pick: \(bytes.fileSize)",
                          reason: "Big, old or nearly identical. No favorites, nothing recent",
                          records: chosen, notYet: 0, when: parts.joined(separator: ", "))
    }
}

private extension Array {
    func appending(_ element: Element?) -> [Element] {
        guard let element else { return self }
        return self + [element]
    }
}
