import XCTest
@testable import SmartPhotoVault

/// The 1.0.3 Free up rules (D2 to D4): which group "Start with" opens, which one "Next" offers,
/// and the "room for about N photos" line.
final class FreeUpTilesTests: XCTestCase {
    private func tile(_ group: FreeUpGroup, count: Int, bytes: Int64, locked: Bool = false) -> FreeUpTileInfo {
        FreeUpTileInfo(group: group, count: count, countText: "\(count)", bytes: bytes,
                       sizeText: bytes.fileSize, coverIDs: [], locked: locked)
    }

    private var tiles: [FreeUpTileInfo] {
        [tile(.duplicates, count: 27, bytes: 2_100_000_000),
         tile(.lookAlikes, count: 312, bytes: 3_400_000_000, locked: true),
         tile(.screenshots, count: 840, bytes: 1_200_000_000),
         tile(.videos, count: 18, bytes: 6_000_000_000),
         tile(.livePhotos, count: 0, bytes: 0),
         tile(.moreTypes, count: 9, bytes: 600_000_000)]
    }

    func testTheTilesAreTheSixGroupsInOrder() {
        XCTAssertEqual(FreeUpGroup.allCases.map(\.title),
                       ["Duplicates", "Look-alikes", "Screenshots", "Large videos", "Live Photos", "More types"])
        // The four groups that were rows keep their identifiers, so ProGate's free rows still match.
        for id in ProGate.freeRows {
            XCTAssertTrue(FreeUpGroup.allCases.map(\.rowID).contains(id), id)
        }
    }

    func testStartOpensTheSafestGroupWithSomethingToClear() {
        XCTAssertEqual(FreeUpTileInfo.start(tiles)?.group, .duplicates)
        var none = tiles
        none[0] = tile(.duplicates, count: 0, bytes: 0)
        XCTAssertEqual(FreeUpTileInfo.start(none)?.group, .screenshots, "A locked Pro group is skipped.")
        XCTAssertNil(FreeUpTileInfo.start(tiles.map { tile($0.group, count: 0, bytes: 0) }))
    }

    func testNextSkipsLockedAndEmptyGroupsAndNeverWrapsAround() {
        XCTAssertEqual(FreeUpTileInfo.next(after: .duplicates, in: tiles)?.group, .screenshots)
        XCTAssertEqual(FreeUpTileInfo.next(after: .videos, in: tiles)?.group, .moreTypes, "Live Photos has nothing.")
        XCTAssertNil(FreeUpTileInfo.next(after: .moreTypes, in: tiles))
        XCTAssertEqual(tiles[0].short, "Duplicates · \(Int64(2_100_000_000).fileSize)")
    }

    func testRoomForPhotos() {
        XCTAssertEqual(RoomFor.photos(14_200_000_000), 4_733)
        XCTAssertEqual(RoomFor.photos(0), 0)
        XCTAssertEqual(RoomFor.photos(-5), 0)
    }

    /// D3 is one switch. Its rules (one copy of each stays, favorites never ticked) live in
    /// DuplicateRemovalPlan, which the duplicates list ticks from.
    func testDuplicatePreselectIsOneSwitch() {
        XCTAssertTrue(DuplicatePreselect.enabled, "Owner-approved exception (2026-12-03): exact duplicates open with the extra copies ticked.")
    }
}
