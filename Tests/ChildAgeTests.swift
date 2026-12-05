import XCTest
@testable import SmartPhotoVault

final class ChildAgeTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 9) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testTheMockupsAges() {
        // Abby, born Aug 28, 2024, on Dec 1, 2026; Milka 5 yrs 8 mos.
        XCTAssertEqual(ChildAge.text(born: date(2024, 8, 28), at: date(2026, 12, 1), calendar: calendar), "2 yrs 3 mos")
        XCTAssertEqual(ChildAge.text(born: date(2021, 3, 20), at: date(2026, 12, 1), calendar: calendar), "5 yrs 8 mos")
    }

    func testSingularsBabiesAndBeforeBirth() {
        XCTAssertEqual(ChildAge.text(born: date(2025, 11, 1), at: date(2026, 12, 1), calendar: calendar), "1 yr 1 mo")
        XCTAssertEqual(ChildAge.text(born: date(2025, 12, 1), at: date(2026, 12, 1), calendar: calendar), "1 yr")
        XCTAssertEqual(ChildAge.text(born: date(2026, 7, 1), at: date(2026, 12, 1), calendar: calendar), "5 mos")
        XCTAssertEqual(ChildAge.text(born: date(2026, 11, 19), at: date(2026, 12, 1), calendar: calendar), "12 days")
        XCTAssertEqual(ChildAge.text(born: date(2026, 12, 1, 1), at: date(2026, 12, 1, 23), calendar: calendar), "Newborn")
        XCTAssertNil(ChildAge.text(born: date(2026, 12, 2), at: date(2026, 12, 1), calendar: calendar))
    }

    func testLeapDayBirthdaysAndTimeOfDay() {
        // Born on a leap day: a whole year has passed by the next Mar 1, whatever Feb 28 counts as.
        XCTAssertTrue(ChildAge.text(born: date(2024, 2, 29), at: date(2025, 3, 2), calendar: calendar)?.hasPrefix("1 yr") == true)
        XCTAssertEqual(ChildAge.text(born: date(2024, 2, 29), at: date(2024, 3, 29), calendar: calendar), "1 mo")
        // A date only: born late in the evening, the next morning is one day.
        XCTAssertEqual(ChildAge.text(born: date(2026, 11, 30, 23), at: date(2026, 12, 1, 6), calendar: calendar), "1 day")
    }

    func testYearSpanOnTheChildPage() {
        XCTAssertEqual(ChildAge.yearSpan(born: date(2024, 8, 28), year: 2026, calendar: calendar), "Age 1 to 2")
        XCTAssertEqual(ChildAge.yearSpan(born: date(2024, 8, 28), year: 2025, calendar: calendar), "Age 4 months to 1")
        XCTAssertEqual(ChildAge.yearSpan(born: date(2024, 8, 28), year: 2024, calendar: calendar), "Newborn")
        XCTAssertNil(ChildAge.yearSpan(born: date(2024, 8, 28), year: 2023, calendar: calendar))
    }

    func testAlbumKeepsFeedingAndTwoChildrenGoToFamily() {
        func photo(_ id: String, albums: [String]) -> AssetRecord {
            AssetRecord(id: id, filename: id, mediaType: 1, favorite: false, createdAt: nil, resources: [], issue: nil, albumIDs: albums)
        }
        let abby = MemoryChild(id: "abby", name: "Abby", birthDate: date(2024, 8, 28), source: .album, albumID: "A")
        let milka = MemoryChild(id: "milka", name: "Milka", birthDate: date(2021, 3, 20), source: .picked)
        let assets = [photo("1", albums: ["A"]), photo("2", albums: ["A", "B"]), photo("3", albums: [])]
        let abbys = MemoryChildren.photoIDs(of: abby, assets: assets, picked: ["3"], removed: ["2"])
        XCTAssertEqual(abbys, ["1", "3"])
        let membership = ["abby": abbys, "milka": Set(["3"])]
        XCTAssertEqual(MemoryChildren.folderOwner(of: "1", membership: membership, children: [abby, milka])?.id, "abby")
        XCTAssertNil(MemoryChildren.folderOwner(of: "3", membership: membership, children: [abby, milka]), "Both children: saved once, under Family.")
        XCTAssertTrue(MemoryChildren.canAdd(existing: 0, pro: false))
        XCTAssertFalse(MemoryChildren.canAdd(existing: 1, pro: false))
        XCTAssertTrue(MemoryChildren.canAdd(existing: 1, pro: true))
    }

    /// An album child keeps a photo after it leaves the phone (and the album), so it can be brought back;
    /// a photo the parent took out is never put back.
    func testAlbumPhotosStayWithTheChildAfterLeavingThePhone() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ChildAgeTests-\(UUID().uuidString).sqlite")
        defer { try? MemoryStore.erase(at: url) }
        let store = try MemoryStore(url: url)
        let found = try store.items(forPhotos: [(photoID: "a", taken: date(2026, 1, 1), media: 1), (photoID: "b", taken: date(2026, 1, 2), media: 1)])
        try store.link(itemID: try XCTUnwrap(found["b"]).id, childID: "abby", status: .rejected)
        try store.remember(photoIDs: ["a", "b"], childID: "abby")
        XCTAssertEqual(try store.photoIDs(childID: "abby", status: .confirmed), ["a"])
        XCTAssertEqual(try store.photoIDs(childID: "abby", status: .rejected), ["b"], "Taken out stays out.")
        try store.markSaved(itemID: try XCTUnwrap(found["a"]).id, digest: "d", bytes: 1, checked: date(2026, 2, 1))
        try store.photosLeft(["a"])
        XCTAssertEqual(try store.awayItems(childID: "abby").map(\.id), [try XCTUnwrap(found["a"]).id])
    }
}
