import Foundation
import XCTest
@testable import SmartPhotoVault

/// The Memories database on its own file, and photo identity through delete and bring back (spec 2.4).
final class MemoryStoreTests: XCTestCase {
    private var directory: URL!
    private var url: URL { directory.appendingPathComponent(MemoryStore.fileName) }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("MemoryStoreTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func record(photoID: String?, digest: String, date: Date = Date(timeIntervalSince1970: 1_800_000_000)) -> ArchivedRecord {
        ArchivedRecord(id: UUID().uuidString, name: "IMG_1.HEIC", folderName: "Archive", bytes: 2_000, digest: digest, date: date,
                       viaHomeServer: false, folderBookmark: nil, photoID: photoID)
    }

    func testCreatesReopensAndKeepsTheSchemaVersion() throws {
        do {
            let store = try MemoryStore(url: url)
            try store.save(MemoryItem.onPhone(photoID: "p1", taken: nil, media: 1, id: "i1"))
        }
        let reopened = try MemoryStore(url: url)
        XCTAssertEqual(try reopened.meta("schema_version"), String(MemoryStore.schemaVersion))
        XCTAssertEqual(try reopened.item(id: "i1")?.photoID, "p1")
        XCTAssertNil(try reopened.item(id: "i1")?.year, "No capture date means Undated, not a year.")
    }

    func testOnlyItsOwnFileIsWrittenAndEraseRemovesIt() throws {
        do {
            let store = try MemoryStore(url: url)
            try store.save(MemoryItem.onPhone(photoID: "p1", taken: Date(), media: 1))
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertTrue(names.allSatisfy { $0.hasPrefix(MemoryStore.fileName) }, "\(names)")
        XCTAssertFalse(names.contains("inventory.sqlite"))
        try MemoryStore.erase(at: url)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    func testThreeStatesFromTwoFlags() {
        XCTAssertEqual(MemoryStatus(onPhone: true, saved: false), .onPhone)
        XCTAssertEqual(MemoryStatus(onPhone: true, saved: true), .onPhoneAndSaved)
        XCTAssertEqual(MemoryStatus(onPhone: false, saved: true), .saved)
        XCTAssertEqual(MemoryStatus(onPhone: false, saved: false), .gone)
        XCTAssertFalse(MemoryStatus.gone.isShown)
    }

    func testEverythingSurvivesDeleteAndBringBack() throws {
        let store = try MemoryStore(url: url)
        let taken = Date(timeIntervalSince1970: 1_780_000_000)
        let item = try XCTUnwrap(try store.items(forPhotos: [(photoID: "old-id", taken: taken, media: 1)])["old-id"])
        try store.save(MemoryChild(id: "abby", name: "Abby", birthDate: taken, source: .album))
        try store.link(itemID: item.id, childID: "abby", status: .confirmed)
        try store.save(MemoryGroup(id: "g1", kind: .event, title: "First steps", titleSource: "parent", starts: taken, ends: taken,
                                   status: .confirmed))
        try store.add(itemIDs: [item.id], toGroup: "g1")
        try store.addMilestone(id: "m1", childID: "abby", title: "Abby's first steps", status: .confirmed, itemIDs: [item.id])
        var protected = try XCTUnwrap(try store.item(id: item.id))
        protected.isProtected = true
        try store.save(protected)
        try store.syncSaved(from: [record(photoID: "old-id", digest: "abc")])
        XCTAssertEqual(try store.item(id: item.id)?.status, .onPhoneAndSaved)

        try store.photosLeft(["old-id"])
        let away = try XCTUnwrap(try store.item(id: item.id))
        XCTAssertNil(away.photoID)
        XCTAssertEqual(away.status, .saved)
        XCTAssertNil(try store.item(photoID: "old-id"))

        XCTAssertTrue(try store.relink(itemID: item.id, toPhotoID: "new-id"))
        let back = try XCTUnwrap(try store.item(photoID: "new-id"))
        XCTAssertEqual(back.id, item.id)
        XCTAssertEqual(back.status, .onPhoneAndSaved)
        XCTAssertTrue(back.isProtected)
        XCTAssertEqual(back.digest, "abc")
        XCTAssertEqual(back.year, Calendar.current.component(.year, from: taken))
        XCTAssertEqual(try store.confirmedChildren(of: item.id), ["abby"])
        XCTAssertEqual(try store.groupIDs(of: item.id), ["g1"])
        XCTAssertEqual(try store.milestoneIDs(of: item.id), ["m1"])
    }

    func testNeverLinksTwoItemsToOnePhoto() throws {
        let store = try MemoryStore(url: url)
        let found = try store.items(forPhotos: [(photoID: "a", taken: nil, media: 1), (photoID: "b", taken: nil, media: 1)])
        let a = try XCTUnwrap(found["a"])
        let b = try XCTUnwrap(found["b"])
        XCTAssertFalse(try store.relink(itemID: b.id, toPhotoID: "a"))
        XCTAssertEqual(try store.item(photoID: "a")?.id, a.id)
        XCTAssertTrue(try store.relink(itemID: a.id, toPhotoID: "a"), "Relinking an item to its own photo is fine.")
        XCTAssertEqual(try store.items(forPhotos: [(photoID: "a", taken: nil, media: 1)])["a"]?.id, a.id,
                       "A photo seen again reuses its item.")
    }

    func testSavedMatchesByFingerprintWhenThePhotosIDIsUnknown() throws {
        let store = try MemoryStore(url: url)
        var item = MemoryItem.onPhone(photoID: "p", taken: nil, media: 1, id: "i")
        item.digest = "d1"
        try store.save(item)
        try store.syncSaved(from: [record(photoID: nil, digest: "d1")])
        XCTAssertEqual(try store.item(id: "i")?.status, .onPhoneAndSaved)
        try store.syncSaved(from: [record(photoID: nil, digest: "other")])
        XCTAssertEqual(try store.items(digest: "other").count, 0)
    }

    func testFoundMissingWithNoCopyIsHiddenThenPrunedAfter30Days() throws {
        let store = try MemoryStore(url: url)
        let left = Date(timeIntervalSince1970: 1_800_000_000)
        let found = try store.items(forPhotos: [(photoID: "keep", taken: nil, media: 1), (photoID: "lost", taken: nil, media: 1)])
        let lostID = try XCTUnwrap(found["lost"]).id
        try store.link(itemID: lostID, childID: "abby", status: .confirmed)
        try store.reconcile(presentPhotoIDs: ["keep"], at: left)
        XCTAssertEqual(try store.item(id: lostID)?.status, .gone, "Deleted outside TidyAway with no copy: never shown as Saved.")
        XCTAssertEqual(try store.item(photoID: "keep")?.status, .onPhone)

        try store.pruneGone(now: left.addingTimeInterval(29 * 24 * 3600))
        XCTAssertNotNil(try store.item(id: lostID))
        try store.pruneGone(now: left.addingTimeInterval(31 * 24 * 3600))
        XCTAssertNil(try store.item(id: lostID))
        XCTAssertEqual(try store.confirmedChildren(of: lostID), [])
        XCTAssertNotNil(try store.item(photoID: "keep"))
    }

    func testDeletingAChildRemovesOnlyTheirRows() throws {
        let store = try MemoryStore(url: url)
        let item = try XCTUnwrap(try store.items(forPhotos: [(photoID: "p", taken: nil, media: 1)])["p"])
        for (id, name) in [("abby", "Abby"), ("milka", "Milka")] {
            try store.save(MemoryChild(id: id, name: name, birthDate: Date(timeIntervalSince1970: 1_700_000_000), source: .picked))
            try store.link(itemID: item.id, childID: id, status: .confirmed)
            try store.addMilestone(id: "m-\(id)", childID: id, title: "First", status: .suggested, itemIDs: [item.id])
        }
        try store.deleteChild("abby")
        XCTAssertEqual(try store.children().map(\.id), ["milka"])
        XCTAssertEqual(try store.confirmedChildren(of: item.id), ["milka"])
        XCTAssertEqual(try store.milestoneIDs(of: item.id), ["m-milka"])
        XCTAssertEqual(try store.milestoneCount(childID: "abby"), 0)
        XCTAssertNotNil(try store.item(id: item.id), "The photo itself stays.")
    }

    func testArchiveListFindsCopiesByPhotosItem() throws {
        let store = try InventoryStore(url: directory.appendingPathComponent("inventory.sqlite"))
        try store.saveArchived([record(photoID: "p1", digest: "a"), record(photoID: "p2", digest: "b"), record(photoID: nil, digest: "c")])
        XCTAssertEqual(Set(try store.archived(photoIDs: ["p1", "p3"]).map(\.digest)), ["a"])
        XCTAssertEqual(try store.archived(photoIDs: []).count, 0)
        XCTAssertEqual(try store.archived(photoIDs: (0..<1_200).map { "x\($0)" } + ["p2"]).map(\.digest), ["b"])
    }
}
