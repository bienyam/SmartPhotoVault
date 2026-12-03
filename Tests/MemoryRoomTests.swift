import XCTest
import Photos
@testable import SmartPhotoVault

/// Make room lists only photos on the phone with a checked copy, never favorites or protected best.
final class MemoryRoomTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: 10, hour: 12))!
    }

    private func asset(_ id: String, _ taken: Date, favorite: Bool = false, video: Bool = false) -> AssetRecord {
        AssetRecord(id: id, filename: id, mediaType: (video ? PHAssetMediaType.video : .image).rawValue, favorite: favorite,
                    createdAt: taken, resources: [], issue: nil)
    }

    private func record(_ photo: String, bytes: Int64 = 1_000, at seconds: Double = 1_800_000_000, place: CloudService? = nil) -> ArchivedRecord {
        ArchivedRecord(id: UUID().uuidString, name: "\(photo).HEIC", folderName: "Drive", bytes: bytes, digest: photo,
                       date: Date(timeIntervalSince1970: seconds), viaHomeServer: false, folderBookmark: nil, photoID: photo, cloud: place)
    }

    func testOnlySavedNonProtectedNonFavoritesOnThePhone() {
        let assets = [asset("a", date(2025, 1)), asset("fav", date(2025, 2), favorite: true), asset("prot", date(2025, 3)),
                      asset("unsaved", date(2025, 4))]
        let records = [record("a"), record("fav"), record("prot"), record("gone")]
        let rows = MemoryRoom.rows(records: records, assets: assets, protected: ["prot"], events: [], facts: [:], calendar: calendar)
        XCTAssertEqual(rows.flatMap(\.records).compactMap(\.photoID), ["a"])
        XCTAssertEqual(rows.map(\.title), ["2025"])
    }

    func testEventsLongVideosAndYearsAreSeparateRowsAndEachPhotoOnce() {
        let assets = [asset("e1", date(2026, 8)), asset("e2", date(2026, 8)), asset("v", date(2024, 5), video: true), asset("y", date(2024, 6))]
        let event = MemoryEventSummary(group: MemoryGroup(id: "lake", kind: .trip, title: "Lake weekend", titleSource: "suggested",
                                                          starts: date(2026, 8), ends: date(2026, 8), status: .confirmed),
                                       photoIDs: ["e1", "e2"], tally: MemoryTally(), coverPhotoID: "e1")
        let records = [record("e1"), record("e2"), record("e2", at: 1_700_000_000), record("v", bytes: 9_000), record("y")]
        let rows = MemoryRoom.rows(records: records, assets: assets, protected: [], events: [event],
                                   facts: ["v": AssetFacts(duration: 95)], calendar: calendar)
        XCTAssertEqual(Set(rows.map(\.title)), ["Lake weekend", "Long videos", "2024"])
        XCTAssertEqual(rows.first { $0.title == "Lake weekend" }?.records.count, 2, "The newest copy of each photo, once.")
        XCTAssertEqual(rows.first?.title, "Long videos", "Biggest first.")
    }
}
