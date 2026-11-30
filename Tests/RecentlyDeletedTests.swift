import XCTest
@testable import SmartPhotoVault

final class RecentlyDeletedTests: XCTestCase {
    func testOnlyTheLast30DaysCount() throws {
        let name = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        XCTAssertEqual(RecentRemovals.bytes(now: now, store: store), 0)
        RecentRemovals.add(500, now: now.addingTimeInterval(-31 * 86_400), store: store)
        RecentRemovals.add(2_000, now: now.addingTimeInterval(-5 * 86_400), store: store)
        RecentRemovals.add(3_000, now: now, store: store)
        RecentRemovals.add(0, now: now, store: store)
        XCTAssertEqual(RecentRemovals.bytes(now: now, store: store), 5_000)
    }

    func testSmallOrNegativeChangesAreNotCalledAWin() {
        XCTAssertNil(SpaceGained.bytes(before: 10_000_000_000, after: 10_000_000_000))
        XCTAssertNil(SpaceGained.bytes(before: 10_000_000_000, after: 10_005_000_000))
        XCTAssertNil(SpaceGained.bytes(before: 10_000_000_000, after: 9_000_000_000))
        XCTAssertEqual(SpaceGained.bytes(before: 10_000_000_000, after: 13_000_000_000), 3_000_000_000)
    }
    func testWaitingShowsSizeItemsAndWhenTheOldestClears() throws {
        let name = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        XCTAssertNil(RecentRemovals.waiting(now: now, store: store), "Nothing waiting: the card keeps its plain wording.")
        let oldest = now.addingTimeInterval(-10 * 86_400)
        RecentRemovals.add(2_000_000_000, count: 300, now: oldest, store: store)
        RecentRemovals.add(1_200_000_000, count: 112, now: now, store: store)
        let waiting = try XCTUnwrap(RecentRemovals.waiting(now: now, store: store))
        XCTAssertEqual(waiting.bytes, 3_200_000_000)
        XCTAssertEqual(waiting.items, 412)
        XCTAssertEqual(waiting.oldestClears, oldest.addingTimeInterval(30 * 86_400))
        XCTAssertTrue(RecentlyDeletedCard.amount(waiting).hasSuffix("(412 items)"))
    }

    func testBatchesSavedBeforeCountingShowTheSizeAlone() throws {
        let name = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        // The way 1.0.1 saved a batch: date and size only.
        store.set([[now.timeIntervalSince1970, 5_000_000.0]], forKey: "recentRemovals")
        RecentRemovals.add(1_000_000, count: 4, now: now, store: store)
        let waiting = try XCTUnwrap(RecentRemovals.waiting(now: now, store: store))
        XCTAssertEqual(waiting.bytes, 6_000_000)
        XCTAssertNil(waiting.items, "An old batch has no count, so no item number is made up.")
        XCTAssertFalse(RecentlyDeletedCard.amount(waiting).contains("item"))
    }

    func testEmptyingClearsTheRecord() throws {
        let name = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        RecentRemovals.add(1_000_000, count: 1, store: store)
        RecentRemovals.clear(store: store)
        XCTAssertNil(RecentRemovals.waiting(store: store))
        XCTAssertEqual(RecentRemovals.bytes(store: store), 0)
    }

    func testItemsGoneFromTheLibraryAreFoundWhoeverRemovedThem() {
        XCTAssertEqual(LibraryDiff.removed(before: ["a", "b", "c"], after: ["a", "c", "d"]), ["b"])
        XCTAssertEqual(LibraryDiff.removed(before: ["a"], after: ["a"]), [])
    }
}
