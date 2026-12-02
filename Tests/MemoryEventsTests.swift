import XCTest
import Photos
@testable import SmartPhotoVault

final class MemoryEventsTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func photo(_ id: String, _ taken: Date) -> AssetRecord {
        AssetRecord(id: id, filename: "\(id).heic", mediaType: PHAssetMediaType.image.rawValue, favorite: false, createdAt: taken,
                    resources: [ResourceFingerprint(type: PHAssetResourceType.photo.rawValue, digest: id, bytes: 10)], issue: nil)
    }

    /// `count` photos a minute apart starting at `start`.
    private func burst(_ prefix: String, _ count: Int, from start: Date) -> [AssetRecord] {
        (0..<count).map { photo("\(prefix)\($0)", start.addingTimeInterval(Double($0) * 60)) }
    }

    func testAnAfternoonOfEightPhotosIsAnEventNamedByItsDay() {
        let party = burst("p", 8, from: date(2026, 3, 14, 15))
        let found = MemoryEvents.suggestions(assets: party, insights: [:], calendar: calendar)
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.title, "Saturday, March 14")
        XCTAssertEqual(found.first?.photoIDs.count, 8)
    }

    func testFewerThanEightIsNotAnEventAndTheArchiveTabKeepsTwenty() {
        let small = burst("s", 7, from: date(2026, 3, 14, 15))
        XCTAssertTrue(MemoryEvents.suggestions(assets: small, insights: [:], calendar: calendar).isEmpty)
        XCTAssertEqual(SmartGrouper.eventMinimum, 20)
    }

    func testABirthdayCakeNearAChildsBirthdayNamesIt() {
        let party = burst("b", 12, from: date(2026, 8, 29, 14))
        var insights: [String: PhotoInsight] = [:]
        for record in party {
            var insight = PhotoInsight(id: record.id)
            insight.labels = record.id == "b3" ? ["birthday_cake"] : ["people"]
            insights[record.id] = insight
        }
        let abby = MemoryChild(id: "abby", name: "Abby", birthDate: date(2024, 8, 28), source: .album)
        let found = MemoryEvents.suggestions(assets: party, insights: insights, children: [abby], calendar: calendar)
        XCTAssertEqual(found.first?.title, "Abby's 2nd birthday")
    }

    func testSkippedAndKeptPhotosAreNotSuggestedAgain() {
        let party = burst("p", 9, from: date(2026, 3, 14, 15))
        let first = MemoryEvents.suggestions(assets: party, insights: [:], calendar: calendar)
        let id = first[0].id
        XCTAssertEqual(MemoryEvents.suggestions(assets: party, insights: [:], skipped: [id], calendar: calendar).count, 0)
        XCTAssertEqual(MemoryEvents.suggestions(assets: party, insights: [:], excluding: Set(party.map(\.id)), calendar: calendar).count, 0)
        XCTAssertEqual(MemoryEvents.suggestions(assets: party, insights: [:], calendar: calendar).first?.id, id, "The same pictures give the same ID.")
    }

    func testDateLinesMatchTheMockup() {
        let now = date(2026, 12, 1)
        XCTAssertEqual(MemoryEvents.dates(date(2026, 8, 28, 10), date(2026, 8, 28, 18), calendar: calendar, now: now), "Aug 28, 2026")
        XCTAssertEqual(MemoryEvents.dates(date(2026, 8, 14), date(2026, 8, 16), calendar: calendar, now: now), "Aug 14 to 16")
        XCTAssertEqual(MemoryEvents.dates(date(2025, 10, 30), date(2025, 11, 2), calendar: calendar, now: now), "Oct 30 to Nov 2, 2025")
    }

    func testKeepingFreezesTheEventAndRenameIsTheParents() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MemoryEventsTests-\(UUID().uuidString).sqlite")
        defer { try? MemoryStore.erase(at: url) }
        let store = try MemoryStore(url: url)
        let party = burst("p", 8, from: date(2026, 3, 14, 15))
        let items = try store.items(forPhotos: party.map { (photoID: $0.id, taken: $0.createdAt, media: $0.mediaType) })
        let suggestion = try XCTUnwrap(MemoryEvents.suggestions(assets: party, insights: [:], calendar: calendar).first)
        try store.keep(suggestion, itemIDs: suggestion.photoIDs.compactMap { items[$0]?.id })
        XCTAssertEqual(try store.keptGroups().map(\.title), ["Saturday, March 14"])
        XCTAssertEqual(Set(try store.photoIDs(inGroup: suggestion.id)), Set(party.map(\.id)))
        XCTAssertTrue(try store.seenKeys().contains(suggestion.id))
        try store.rename(groupID: suggestion.id, to: "Pi day")
        XCTAssertEqual(try store.keptGroups().first?.title, "Pi day")
        XCTAssertEqual(try store.keptGroups().first?.titleSource, "parent")
    }
}
