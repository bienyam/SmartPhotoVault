import XCTest
import Photos
@testable import SmartPhotoVault

final class MilestoneRuleTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private lazy var abby = MemoryChild(id: "abby", name: "Abby", birthDate: date(2024, 8, 28, 0), source: .album)

    private func photo(_ id: String, _ taken: Date) -> AssetRecord {
        AssetRecord(id: id, filename: "\(id).heic", mediaType: PHAssetMediaType.image.rawValue, favorite: false, createdAt: taken,
                    resources: [], issue: nil)
    }

    private func video(_ id: String, _ taken: Date) -> AssetRecord {
        AssetRecord(id: id, filename: "\(id).mov", mediaType: PHAssetMediaType.video.rawValue, favorite: false, createdAt: taken,
                    resources: [], issue: nil)
    }

    private func input(_ records: [AssetRecord], insights: [String: PhotoInsight] = [:], facts: [String: AssetFacts] = [:],
                       trips: [[String]] = []) -> MilestoneRules.Input {
        MilestoneRules.Input(child: abby, records: records, insights: insights, facts: facts, trips: trips, calendar: calendar)
    }

    private func labelled(_ id: String, _ labels: [String], closeFace: Bool = false) -> PhotoInsight {
        var insight = PhotoInsight(id: id)
        insight.labels = labels
        insight.closeFace = closeFace
        return insight
    }

    func testFirstDaysOnlyInsideTwoWeeks() {
        let found = MilestoneRules.firstDays(input([photo("a", date(2024, 8, 30)), photo("b", date(2024, 9, 20))]))
        XCTAssertEqual(found.map(\.photoIDs), [["a"]])
        XCTAssertEqual(found.first?.title, "Abby's first days")
        XCTAssertTrue(MilestoneRules.firstDays(input([photo("late", date(2024, 9, 20))])).isEmpty)
    }

    func testBirthdaysAreNamedByAgeAndCakeComesFirst() {
        let records = [photo("p1", date(2025, 8, 27)), photo("cake", date(2025, 8, 28)), photo("far", date(2025, 9, 10)),
                       photo("two", date(2026, 8, 29))]
        let found = MilestoneRules.birthdays(input(records, insights: ["cake": labelled("cake", ["birthday_cake"])]))
        XCTAssertEqual(found.map(\.title), ["Abby's 1st birthday", "Abby's 2nd birthday"])
        XCTAssertEqual(found.first?.photoIDs, ["cake", "p1"])
        XCTAssertEqual(found.map(\.rule), ["birthday-1", "birthday-2"])
    }

    func testFirstStepsIsAQuestionInsideItsAgeWindowOnly() {
        let steps = [video("v1", date(2025, 6, 12)), video("v2", date(2025, 6, 13))]
        let facts = ["v1": AssetFacts(duration: 14), "v2": AssetFacts(duration: 22)]
        let found = MilestoneRules.firstSteps(input(steps, facts: facts))
        XCTAssertEqual(found.first?.title, "Abby's first steps")
        XCTAssertTrue(MilestoneRules.isGuess(found.first?.rule), "Asked as a question.")
        XCTAssertEqual(found.first?.reason, "A 14-second video from when Abby was 9 months old. Only you know for sure.")
        // At 6 months, too young; one video alone, not enough; a 2-minute video, too long.
        let young = [video("y1", date(2025, 3, 1)), video("y2", date(2025, 3, 2))]
        XCTAssertTrue(MilestoneRules.firstSteps(input(young, facts: ["y1": AssetFacts(duration: 10), "y2": AssetFacts(duration: 10)])).isEmpty)
        XCTAssertTrue(MilestoneRules.firstSteps(input([steps[0]], facts: facts)).isEmpty)
        XCTAssertTrue(MilestoneRules.firstSteps(input(steps, facts: ["v1": AssetFacts(duration: 120), "v2": AssetFacts(duration: 22)])).isEmpty)
    }

    func testFirstWordsNeedsACloseFace() {
        let clip = video("w", date(2025, 10, 19))
        XCTAssertTrue(MilestoneRules.firstWords(input([clip], facts: ["w": AssetFacts(duration: 8)])).isEmpty)
        let found = MilestoneRules.firstWords(input([clip], insights: ["w": labelled("w", [], closeFace: true)], facts: ["w": AssetFacts(duration: 8)]))
        XCTAssertEqual(found.first?.title, "Abby's first words")
    }

    func testFirstTimesUseKnownLabelsOnly() {
        let records = [photo("s", date(2025, 12, 24)), photo("t", date(2025, 12, 25)), photo("b", date(2026, 7, 3))]
        let insights = ["t": labelled("t", ["christmas_tree"]), "b": labelled("b", ["beach"])]
        let found = MilestoneRules.firstTimes(input(records, insights: insights))
        XCTAssertEqual(Set(found.map(\.title)), ["Abby's first Christmas", "Abby's first time at the beach"])
        let used: Set<String> = ["christmas_tree", "christmas_decoration", "snow", "beach", "graduation", "birthday_cake"]
        XCTAssertEqual(used.subtracting(Recognition.known), [], "Every label a rule reads is one the app keeps and checks.")
    }

    func testFirstTripAndNothingWithoutPictures() {
        let records = [photo("x", date(2026, 8, 14)), photo("y", date(2026, 8, 15))]
        let found = MilestoneRules.firstTrip(input(records, trips: [["other"], ["x", "y", "z"]]))
        XCTAssertEqual(found.first?.photoIDs, ["x", "y"])
        XCTAssertTrue(MilestoneRules.suggestions(input([])).isEmpty, "No pictures, no suggestions.")
    }

    func testADecidedRuleIsNeverOfferedAgainAndPicturesBeforeBirthDontCount() {
        let records = [photo("a", date(2024, 8, 30)), photo("before", date(2024, 1, 1))]
        XCTAssertEqual(MilestoneRules.suggestions(input(records)).map(\.rule), ["first-days"])
        XCTAssertTrue(MilestoneRules.suggestions(input(records), decided: ["first-days"]).isEmpty)
    }

    func testKeepingProtectsTheCoverAndTurningDownIsRemembered() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MilestoneRuleTests-\(UUID().uuidString).sqlite")
        defer { try? MemoryStore.erase(at: url) }
        let store = try MemoryStore(url: url)
        try store.save(abby)
        let suggestions = MilestoneRules.suggestions(input([photo("a", date(2024, 8, 30)), photo("b", date(2025, 8, 28))]))
        try store.addSuggestions(suggestions, childID: "abby")
        XCTAssertEqual(try store.decidedRules(childID: "abby"), ["first-days", "birthday-1"])
        try store.decide(milestoneID: "abby-first-days", keep: true, title: "Home from the hospital")
        try store.decide(milestoneID: "abby-birthday-1", keep: false)
        let shown = try store.milestones(childID: "abby")
        XCTAssertEqual(shown.map(\.title), ["Home from the hospital"], "A turned-down milestone never shows.")
        XCTAssertEqual(try store.protectedPhotoIDs(), ["a"])
        try store.addSuggestions(suggestions, childID: "abby")
        XCTAssertEqual(try store.milestones(childID: "abby").count, 1, "Offering again changes nothing.")
    }
}
