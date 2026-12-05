import XCTest
@testable import SmartPhotoVault

@MainActor
final class ArchiveLayoutTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private typealias Placement = ArchiveLayout.Placement

    func testTheMockupsFolders() {
        let paths = ArchiveLayout.paths(for: [
            "word": Placement(childNames: ["Abby"], taken: date(2025, 10, 19), milestone: "First word"),
            "lake": Placement(childNames: ["Abby", "Milka"], taken: date(2026, 8, 15), event: ("Lake weekend", date(2026, 8, 14))),
            "plain": Placement(childNames: ["Abby"], taken: date(2024, 9, 1)),
            "nobody": Placement(childNames: [], taken: date(2026, 1, 1)),
        ], calendar: calendar)
        XCTAssertEqual(paths["word"], "TidyAway/Abby/2025/First word")
        XCTAssertEqual(paths["lake"], "TidyAway/Family/2026/Lake weekend", "Two children: saved once, in Family.")
        XCTAssertEqual(paths["plain"], "TidyAway/Abby/2024")
        XCTAssertEqual(paths["nobody"], "TidyAway/Family/2026")
    }

    func testUndatedNamesAreCleanedAndTidyAwayIsNotDoubled() {
        let paths = ArchiveLayout.paths(for: [
            "x": Placement(childNames: ["A/b:y"], taken: nil, event: ("Party: 3/14?", date(2026, 3, 14))),
        ], inTidyAway: false, calendar: calendar)
        XCTAssertEqual(paths["x"], "Aby/Undated/Party 314")
    }

    func testOnlyAClashGetsADate() {
        let paths = ArchiveLayout.paths(for: [
            "a": Placement(childNames: ["Abby"], taken: date(2026, 7, 12), event: ("Beach day", date(2026, 7, 12))),
            "b": Placement(childNames: ["Abby"], taken: date(2026, 8, 2), event: ("Beach day", date(2026, 8, 2))),
            "c": Placement(childNames: ["Abby"], taken: date(2025, 7, 12), event: ("Beach day", date(2025, 7, 12))),
            "a2": Placement(childNames: ["Abby"], taken: date(2026, 7, 12), event: ("Beach day", date(2026, 7, 12))),
        ], calendar: calendar)
        XCTAssertEqual(paths["a"], "TidyAway/Abby/2026/Beach day (Jul 12)")
        XCTAssertEqual(paths["a2"], paths["a"], "Pictures of one event share its folder.")
        XCTAssertEqual(paths["b"], "TidyAway/Abby/2026/Beach day (Aug 2)")
        XCTAssertEqual(paths["c"], "TidyAway/Abby/2025/Beach day", "Another year: no clash, plain title.")
    }

    func testAMilestoneOnlyCountsForOneChild() {
        let paths = ArchiveLayout.paths(for: [
            "both": Placement(childNames: ["Abby", "Milka"], taken: date(2026, 8, 28), milestone: "Second birthday"),
        ], calendar: calendar)
        XCTAssertEqual(paths["both"], "TidyAway/Family/2026")
    }

    func testEveryPathIsSafeForTheEngine() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ArchiveLayoutTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = ArchiveLayout.paths(for: [
            "x": Placement(childNames: ["..."], taken: nil, event: (".hidden", date(2026, 1, 1))),
            "y": Placement(childNames: ["Abby"], taken: date(2026, 1, 1), milestone: "First word: ball"),
        ], calendar: calendar)
        for path in paths.values { XCTAssertNoThrow(try ArchiveEngine.subfolder(path, in: root), path) }
    }
}
