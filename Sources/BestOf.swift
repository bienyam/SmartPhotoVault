import Foundation
import Photos

/// One pick in a Best of the year, with the reason shown on it ("your favorite", "sharpest of 6").
struct BestPick: Equatable, Sendable {
    let photoID: String
    let score: Double
    let reason: String
}

/// "The best of 2026" (spec 3.5): a suggestion the parent reviews, never a reason to clear anything.
/// Favorites, edited photos and kept milestone covers are always in; the rest are scored and spread across
/// months and kept events so December can't take the whole list.
enum BestOf {
    /// About 60 per child per year (spec 10.2, question 13).
    static let defaultSize = 60

    struct Input {
        let records: [AssetRecord]
        let insights: [String: PhotoInsight]
        let facts: [String: AssetFacts]
        /// Photos IDs of kept milestone covers.
        var milestoneCovers: Set<String> = []
        /// Photos IDs in a confirmed child's set, which earn a bonus.
        var childPhotos: Set<String> = []
        /// Kept event of each photo, for the spread.
        var eventOf: [String: String] = [:]
        var size = BestOf.defaultSize
        var calendar: Calendar = .current
    }

    static func pick(_ input: Input) -> [BestPick] {
        let usable = input.records.filter { $0.issue == nil && $0.createdAt != nil && $0.isScreenshot != true }
        guard !usable.isEmpty else { return [] }
        var always: [BestPick] = []
        var candidates: [(record: AssetRecord, score: Double, reason: String)] = []
        for record in usable {
            let edited = input.facts[record.id]?.edited ?? false
            if record.favorite { always.append(BestPick(photoID: record.id, score: 100, reason: "your favorite")) }
            else if input.milestoneCovers.contains(record.id) { always.append(BestPick(photoID: record.id, score: 100, reason: "a milestone")) }
            else if edited { always.append(BestPick(photoID: record.id, score: 90, reason: "one you edited")) }
            else if let scored = score(record, input) { candidates.append((record, scored.score, scored.reason)) }
        }
        // Look-alike extras are left out: only the best of each look-alike set can be picked.
        let extras = Set(SmartGrouper.extras(in: candidates.map(\.record), insights: input.insights, facts: input.facts).map(\.id))
        candidates.removeAll { extras.contains($0.record.id) }

        let room = max(0, input.size - always.count)
        // A fair share per month and per kept event, then the best of what is left.
        let buckets = Dictionary(grouping: candidates) { entry -> String in
            if let event = input.eventOf[entry.record.id] { return "event-\(event)" }
            return "month-\(input.calendar.component(.month, from: entry.record.createdAt!))"
        }
        let share = buckets.isEmpty ? 0 : max(1, room / buckets.count)
        var chosen: [(record: AssetRecord, score: Double, reason: String)] = []
        for key in buckets.keys.sorted() {
            chosen += buckets[key]!.sorted(by: better).prefix(share)
        }
        if chosen.count < room {
            let taken = Set(chosen.map(\.record.id))
            chosen += candidates.filter { !taken.contains($0.record.id) }.sorted(by: better).prefix(room - chosen.count)
        }
        chosen = Array(chosen.sorted(by: better).prefix(room))
        let picks = always + chosen.map { BestPick(photoID: $0.record.id, score: $0.score, reason: $0.reason) }
        // In time order, as the review and the viewer show them.
        let taken = Dictionary(uniqueKeysWithValues: usable.map { ($0.id, $0.createdAt!) })
        return picks.sorted { (taken[$0.photoID]!, $0.photoID) < (taken[$1.photoID]!, $1.photoID) }
    }

    /// Sharpness and light on iOS 17 (spec 3.5), a bonus for the child and for short videos.
    static func score(_ record: AssetRecord, _ input: Input) -> (score: Double, reason: String)? {
        let insight = input.insights[record.id]
        let video = record.mediaType == PHAssetMediaType.video.rawValue
        if video {
            let duration = input.facts[record.id]?.duration ?? 0
            guard (5...60).contains(duration) else { return nil }
            return (55 + (input.childPhotos.contains(record.id) ? 10 : 0), "a short video")
        }
        guard let insight, insight.sharpness > 0 else { return nil }
        let light = insight.brightness ?? 100
        // Too dark or too blurry is never "best".
        guard light >= SmartGrouper.darkLevel * 2, insight.sharpness >= 80 else { return nil }
        var score = min(insight.sharpness / 20, 40) + min(light / 6, 20)
        if insight.closeFace { score += 10 }
        if input.childPhotos.contains(record.id) { score += 10 }
        let reason = insight.closeFace ? "a clear face" : "one of the sharpest"
        return (score, reason)
    }

    private static func better(_ a: (record: AssetRecord, score: Double, reason: String),
                               _ b: (record: AssetRecord, score: Double, reason: String)) -> Bool {
        a.score == b.score ? a.record.id < b.record.id : a.score > b.score
    }
}
