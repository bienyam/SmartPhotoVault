import XCTest
import Photos
@testable import SmartPhotoVault

final class MemoryYearsTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func asset(_ id: String, _ taken: Date?, video: Bool = false) -> AssetRecord {
        AssetRecord(id: id, filename: id, mediaType: (video ? PHAssetMediaType.video : .image).rawValue, favorite: false,
                    createdAt: taken, resources: [ResourceFingerprint(type: 1, digest: id, bytes: 10)], issue: nil)
    }

    func testYearsAreNewestFirstWithUndatedLastAndCountsByKind() {
        let assets = [asset("a", date(2024, 3, 1)), asset("b", date(2026, 1, 2)), asset("c", date(2026, 8, 28), video: true),
                      asset("d", nil)]
        let years = MemoryYears.make(assets: assets, statusByPhoto: [:], away: [], calendar: calendar)
        XCTAssertEqual(years.map(\.title), ["2026", "2024", "Undated"])
        XCTAssertEqual(years[0].photos, 1)
        XCTAssertEqual(years[0].videos, 1)
        XCTAssertEqual(years[0].coverPhotoID, "b", "The cover is the newest photo, never a video.")
    }

    func testYearFollowsThePhonesTimeZone() {
        // 2 a.m. on Jan 1 in New York is still Dec 31 in Los Angeles.
        let newYork = Date(timeIntervalSince1970: 1_767_250_800) // 2026-01-01 07:00 UTC
        let years = MemoryYears.make(assets: [asset("x", newYork)], statusByPhoto: [:], away: [], calendar: calendar)
        XCTAssertEqual(years.map(\.title), ["2025"])
    }

    func testTallyCountsEveryStateAndSavedOnlyItems() {
        let assets = [asset("a", date(2026, 1, 1)), asset("b", date(2026, 1, 2)), asset("c", date(2026, 1, 3))]
        var away = MemoryItem.onPhone(photoID: "gone", taken: date(2026, 5, 5), media: PHAssetMediaType.image.rawValue, calendar: calendar)
        away.photoID = nil
        away.onPhone = false
        away.saved = true
        var lost = away
        lost.saved = false
        let years = MemoryYears.make(assets: assets, statusByPhoto: ["b": .onPhoneAndSaved], away: [away, lost], calendar: calendar)
        XCTAssertEqual(years.count, 1)
        XCTAssertEqual(years[0].tally, MemoryTally(onPhone: 2, onPhoneAndSaved: 1, savedOnly: 1))
        XCTAssertEqual(years[0].count, 4, "An item gone with no copy is never counted.")
    }

    func testChipShowsWhereMostOfTheYearIs() {
        XCTAssertEqual(MemoryTally(onPhone: 1_702, onPhoneAndSaved: 408, savedOnly: 30).chip, .onPhone)
        XCTAssertEqual(MemoryTally(onPhone: 100, onPhoneAndSaved: 2_500, savedOnly: 55).chip, .onPhoneAndSaved)
        XCTAssertEqual(MemoryTally(savedOnly: 1_902).chip, .saved)
        XCTAssertEqual(MemoryTally().chip, .onPhone)
    }

    func testUnsavedLineMatchesTheMockup() {
        XCTAssertEqual(MemoryTally(onPhone: 1_702, onPhoneAndSaved: 408, savedOnly: 30).unsavedLine,
                       "\(1_702.formatted()) items are only on this \(Device.name). Save them and they are safe on your own drive.")
        XCTAssertEqual(MemoryTally(onPhone: 1).unsavedLine,
                       "1 item is only on this \(Device.name). Save them and they are safe on your own drive.")
        XCTAssertEqual(MemoryTally(onPhoneAndSaved: 3, savedOnly: 2).unsavedLine, "Everything here has a checked copy on your drive.")
    }
}
