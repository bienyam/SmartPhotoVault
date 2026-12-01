import XCTest
@testable import SmartPhotoVault

/// Bring back links the new Photos item to its memory; the repair pass catches a link lost to an app exit.
final class BringBackTests: XCTestCase {
    private var url: URL!
    private var store: MemoryStore!
    private let taken = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("BringBackTests-\(UUID().uuidString).sqlite")
        store = try MemoryStore(url: url)
    }

    override func tearDownWithError() throws {
        store = nil
        try? MemoryStore.erase(at: url)
        Protection.replace(with: [])
    }

    private func record(photoID: String?, digest: String) -> ArchivedRecord {
        ArchivedRecord(id: UUID().uuidString, name: "IMG_7.HEIC", folderName: "Archive", bytes: 4_000, digest: digest,
                       date: Date(timeIntervalSince1970: 1_800_000_000), viaHomeServer: false, folderBookmark: nil, photoID: photoID)
    }

    /// A protected, confirmed photo of Abby in an event, saved and then removed from the phone.
    private func savedAndRemoved() throws -> MemoryItem {
        let item = try XCTUnwrap(try store.items(forPhotos: [(photoID: "old", taken: taken, media: 1)])["old"])
        try store.link(itemID: item.id, childID: "abby", status: .confirmed)
        try store.save(MemoryGroup(id: "party", kind: .event, title: "Abby's 2nd birthday", titleSource: "suggested",
                                   starts: taken, ends: taken, status: .confirmed))
        try store.add(itemIDs: [item.id], toGroup: "party")
        try store.setProtected(itemID: item.id, true, by: "milestone")
        try store.syncSaved(from: [record(photoID: "old", digest: "abc")])
        try store.photosLeft(["old"])
        return try XCTUnwrap(try store.item(id: item.id))
    }

    func testBroughtBackPhotoRejoinsEverything() throws {
        let away = try savedAndRemoved()
        XCTAssertEqual(away.status, .saved)

        XCTAssertTrue(try BringBack.relink(record(photoID: "old", digest: "abc"), newPhotoID: "new", in: store))

        let back = try XCTUnwrap(try store.item(photoID: "new"))
        XCTAssertEqual(back.id, away.id)
        XCTAssertEqual(back.status, .onPhoneAndSaved)
        XCTAssertEqual(try store.confirmedChildren(of: back.id), ["abby"])
        XCTAssertEqual(try store.groupIDs(of: back.id), ["party"])
        XCTAssertTrue(Protection.contains("new"), "Protected again the moment it is back.")
    }

    func testACopyWithNoMemoryLinksNothing() throws {
        XCTAssertFalse(try BringBack.relink(record(photoID: "stranger", digest: "zzz"), newPhotoID: "new", in: store))
        XCTAssertNil(try store.item(photoID: "new"))
    }

    func testANewPhotoAlreadyLinkedElsewhereIsLeftAlone() throws {
        _ = try savedAndRemoved()
        _ = try store.items(forPhotos: [(photoID: "taken-by-other", taken: nil, media: 1)])
        XCTAssertFalse(try BringBack.relink(record(photoID: "old", digest: "abc"), newPhotoID: "taken-by-other", in: store))
    }

    func testRepairLinksOnlyASingleConfirmedCandidate() throws {
        let away = try savedAndRemoved()
        let candidates = [
            BringBackRepair.Candidate(photoID: "same-time-other-size", taken: taken, bytes: 9_999),
            BringBackRepair.Candidate(photoID: "right", taken: taken.addingTimeInterval(0.4), bytes: 4_000),
            BringBackRepair.Candidate(photoID: "look-alike", taken: taken, bytes: 4_000),
        ]
        var asked: [String] = []
        let linked = try BringBackRepair.run(in: store, candidates: candidates) { id in
            asked.append(id)
            return id == "right" ? "ABC" : "different"
        }
        XCTAssertEqual(linked, 1)
        XCTAssertEqual(try store.item(photoID: "right")?.id, away.id)
        XCTAssertEqual(Set(asked), ["right", "look-alike"], "Only candidates matching time and size are read.")
        XCTAssertTrue(Protection.contains("right"))
    }

    func testRepairRefusesWhenTwoCandidatesBothMatch() {
        var item = MemoryItem.onPhone(photoID: "x", taken: taken, media: 1, id: "i")
        item.photoID = nil
        item.onPhone = false
        item.saved = true
        item.bytes = 10
        item.digest = "d"
        let both = [BringBackRepair.Candidate(photoID: "a", taken: taken, bytes: 10), BringBackRepair.Candidate(photoID: "b", taken: taken, bytes: 10)]
        XCTAssertTrue(BringBackRepair.matches(unlinked: [item], candidates: both, linkedPhotoIDs: [], digest: { _ in "d" }).isEmpty)
        XCTAssertTrue(BringBackRepair.matches(unlinked: [item], candidates: both, linkedPhotoIDs: ["a", "b"], digest: { _ in "d" }).isEmpty,
                      "A photo already linked is never linked twice.")
        XCTAssertEqual(BringBackRepair.matches(unlinked: [item], candidates: both, linkedPhotoIDs: ["a"], digest: { _ in "d" }).map(\.photoID), ["b"])
    }
}
