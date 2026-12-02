import XCTest
import Photos
@testable import SmartPhotoVault

final class BestOfTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12, minute: minute))!
    }

    private func photo(_ id: String, _ taken: Date, favorite: Bool = false) -> AssetRecord {
        AssetRecord(id: id, filename: "\(id).heic", mediaType: PHAssetMediaType.image.rawValue, favorite: favorite, createdAt: taken,
                    resources: [ResourceFingerprint(type: 1, digest: id, bytes: 10)], issue: nil)
    }

    private func insight(_ id: String, sharp: Double, light: Double = 120, sameAs: String? = nil) -> PhotoInsight {
        var insight = PhotoInsight(id: id)
        insight.sharpness = sharp
        insight.brightness = light
        insight.sameAs = sameAs
        return insight
    }

    func testFavoritesEditsAndMilestonesAreAlwaysIn() {
        let records = [photo("fav", date(1, 1), favorite: true), photo("edit", date(2, 1)), photo("cover", date(3, 1)), photo("blurry", date(4, 1))]
        let picks = BestOf.pick(BestOf.Input(records: records, insights: ["blurry": insight("blurry", sharp: 5)],
                                             facts: ["edit": AssetFacts(edited: true)], milestoneCovers: ["cover"], size: 2, calendar: calendar))
        XCTAssertEqual(picks.map(\.photoID), ["fav", "edit", "cover"], "Always in, even past the size.")
        XCTAssertEqual(picks.map(\.reason), ["your favorite", "one you edited", "a milestone"])
    }

    func testDarkBlurryAndLookAlikeExtrasNeverMakeIt() {
        let records = [photo("dark", date(1, 1)), photo("soft", date(1, 2)), photo("a", date(1, 3, 0)), photo("b", date(1, 3, 1))]
        let insights = ["dark": insight("dark", sharp: 900, light: 5), "soft": insight("soft", sharp: 20),
                        "a": insight("a", sharp: 600), "b": insight("b", sharp: 900, sameAs: "a")]
        let picks = BestOf.pick(BestOf.Input(records: records, insights: insights, facts: [:], calendar: calendar))
        XCTAssertEqual(picks.map(\.photoID), ["b"], "Only the sharper of the look-alike pair.")
    }

    func testDecemberCannotTakeTheWholeList() {
        let december = (0..<20).map { photo("dec\($0)", date(12, 1 + $0)) }
        let march = (0..<3).map { photo("mar\($0)", date(3, 1 + $0 * 9)) }
        var insights: [String: PhotoInsight] = [:]
        for record in december { insights[record.id] = insight(record.id, sharp: 900) }
        for record in march { insights[record.id] = insight(record.id, sharp: 300) }
        let picks = BestOf.pick(BestOf.Input(records: december + march, insights: insights, facts: [:], size: 6, calendar: calendar))
        XCTAssertEqual(picks.count, 6)
        XCTAssertEqual(picks.filter { $0.photoID.hasPrefix("mar") }.count, 3, "March gets its fair share though its photos score lower.")
    }

    func testOrderIsDeterministicAndByTime() {
        let records = (0..<10).map { photo("p\($0)", date(1 + $0, 5)) }
        let insights = Dictionary(uniqueKeysWithValues: records.map { ($0.id, insight($0.id, sharp: 500)) })
        let input = BestOf.Input(records: records.reversed(), insights: insights, facts: [:], size: 5, calendar: calendar)
        let first = BestOf.pick(input)
        XCTAssertEqual(first, BestOf.pick(input))
        XCTAssertEqual(first.map(\.photoID), first.map(\.photoID).sorted { Int($0.dropFirst())! < Int($1.dropFirst())! })
    }
}
