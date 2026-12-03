import XCTest
@testable import SmartPhotoVault

/// Dev round item 1 (fast scan) and item 9 (duplicates keep the oldest copy).
final class FastScanTests: XCTestCase {
    private let photo = 1, video = 2, pairedVideo = 9
    private let monday = Date(timeIntervalSince1970: 1_700_000_000)

    private func item(_ id: String, _ files: [(Int, Int64?)], mediaType: Int = 1, modified: Date? = nil) -> ScanMetadata {
        ScanMetadata(id: id, mediaType: mediaType, modifiedAt: modified, files: files.map { ScanMetadata.File(type: $0.0, size: $0.1) })
    }

    private func record(_ id: String, _ resources: [ResourceFingerprint], favorite: Bool = false, created: Date? = nil,
                        modified: Date? = nil, issue: String? = nil) -> AssetRecord {
        var record = AssetRecord(id: id, filename: id, mediaType: 1, favorite: favorite, createdAt: created,
                                 resources: resources, issue: issue)
        record.modifiedAt = modified
        return record
    }

    private func snapshot(_ assets: [AssetRecord]) -> ScanSnapshot {
        ScanSnapshot(date: Date(), limitedAccess: false, includedCloudDownloads: false, assets: assets)
    }

    // MARK: Which items are read in full

    func testOnlyItemsWhoseSizesMatchAnotherAreRead() {
        let items = [item("a", [(photo, 100)]), item("b", [(photo, 100)]), item("c", [(photo, 200)]), item("d", [(photo, 300)])]
        XCTAssertEqual(FastScanPlan.itemsToRead(items, archivedSizes: []), ["a", "b"])
    }

    func testSameSizeButDifferentKindIsNotACandidate() {
        let items = [item("photo", [(photo, 100)]), item("video", [(video, 100)], mediaType: 2)]
        XCTAssertTrue(FastScanPlan.itemsToRead(items, archivedSizes: []).isEmpty, "A photo and a video are never duplicates.")
    }

    func testLivePhotosNeedEveryFileToMatch() {
        let items = [item("a", [(photo, 100), (pairedVideo, 500)]), item("b", [(pairedVideo, 500), (photo, 100)]),
                     item("c", [(photo, 100), (pairedVideo, 600)])]
        XCTAssertEqual(FastScanPlan.itemsToRead(items, archivedSizes: []), ["a", "b"], "Order of files doesn't matter; sizes do.")
    }

    func testUnknownSizeIsAlwaysRead() {
        let items = [item("a", [(photo, nil)]), item("b", [(photo, 100), (pairedVideo, nil)]), item("c", [(photo, 100)])]
        XCTAssertEqual(FastScanPlan.itemsToRead(items, archivedSizes: []), ["a", "b"])
    }

    func testSizeMatchingAnArchivedFileIsRead() {
        let items = [item("a", [(photo, 4_200)]), item("b", [(photo, 100), (pairedVideo, 777)]), item("c", [(photo, 5)])]
        XCTAssertEqual(FastScanPlan.itemsToRead(items, archivedSizes: [4_200, 777]), ["a", "b"],
                       "Already archived still finds the same photo saved again in Photos.")
    }

    func testItemsWithNoFilesAreNeverRead() {
        XCTAssertTrue(FastScanPlan.itemsToRead([item("a", []), item("b", [])], archivedSizes: []).isEmpty)
    }

    // MARK: Unread items never group

    func testUnreadItemsWithTheSameSizeNeverGroup() {
        let unread = FastScanPlan.unread(item("x", [(photo, 100)]))
        let result = snapshot([record("a", unread), record("b", unread)])
        XCTAssertFalse(result.assets[0].isHashed)
        XCTAssertNotNil(result.assets[0].fingerprint, "Still counts as on this iPhone for the lists.")
        XCTAssertTrue(result.groups.isEmpty, "A size is never proof of a duplicate.")
        XCTAssertEqual(result.verifiedCount, 2)
        XCTAssertEqual(result.assets[0].displayBytes, 100)
        XCTAssertEqual(result.assets[0].localBytes, 100)
        XCTAssertFalse(result.assets[0].inICloud)
    }

    func testUnreadItemNeverGroupsWithAReadOne() {
        let read = ResourceFingerprint(type: photo, digest: "abc", bytes: 100)
        let unread = ResourceFingerprint(type: photo, digest: "", bytes: 100)
        XCTAssertTrue(snapshot([record("a", [read]), record("b", [unread])]).groups.isEmpty)
        XCTAssertTrue(snapshot([record("a", [read, unread]), record("b", [read, unread])]).groups.isEmpty,
                      "Every file must be read in full.")
    }

    func testRemovalPlanRefusesUnreadCopies() {
        let unread = ResourceFingerprint(type: photo, digest: "", bytes: 100)
        let group = DuplicateGroup(id: "forced", assets: [record("a", [unread]), record("b", [unread])])
        XCTAssertNil(DuplicateRemovalPlan(group: group), "Deleting a duplicate needs a byte-exact match.")
    }

    func testArchiveHasNoExpectedFingerprintForUnreadItems() {
        let unread = [ResourceFingerprint(type: photo, digest: "", bytes: 100), ResourceFingerprint(type: pairedVideo, digest: "", bytes: 300)]
        let live = record("live", unread)
        XCTAssertNil(ArchivePlan.primaryFingerprint(of: live))
        XCTAssertNil(ArchivePlan.partFingerprints(of: live))
        let single = record("single", [ResourceFingerprint(type: photo, digest: "", bytes: 100)])
        XCTAssertNil(ArchivePlan.primaryFingerprint(of: single))
        let read = record("read", [ResourceFingerprint(type: photo, digest: "abc", bytes: 100)])
        XCTAssertEqual(ArchivePlan.primaryFingerprint(of: read)?.digest, "abc", "Items read in full keep their check.")
    }

    func testOlderSavedScansCountAsRead() throws {
        // Scans saved before the fast scan have digests for everything and no modification date.
        let json = #"{"id":"a","filename":"a","mediaType":1,"favorite":false,"resources":[{"type":1,"digest":"abc","bytes":5}]}"#
        let old = try JSONDecoder().decode(AssetRecord.self, from: Data(json.utf8))
        XCTAssertTrue(old.isHashed)
        XCTAssertNil(old.modifiedAt)
    }

    // MARK: Reuse

    func testUnchangedItemKeepsLastScansFingerprints() {
        let files = [ResourceFingerprint(type: photo, digest: "abc", bytes: 100)]
        let before = record("a", files, modified: monday)
        XCTAssertEqual(FastScanPlan.reusable(before, for: item("a", [(photo, 100)], modified: monday)), files)
    }

    func testChangedItemIsReadAgain() {
        let files = [ResourceFingerprint(type: photo, digest: "abc", bytes: 100)]
        let before = record("a", files, modified: monday)
        XCTAssertNil(FastScanPlan.reusable(before, for: item("a", [(photo, 100)], modified: monday.addingTimeInterval(1))), "Edited since.")
        XCTAssertNil(FastScanPlan.reusable(before, for: item("a", [(photo, 101)], modified: monday)), "Size changed.")
        XCTAssertNil(FastScanPlan.reusable(before, for: item("a", [(photo, 100), (pairedVideo, 5)], modified: monday)), "Files changed.")
        XCTAssertNil(FastScanPlan.reusable(before, for: item("b", [(photo, 100)], modified: monday)), "Another item.")
        XCTAssertNil(FastScanPlan.reusable(before, for: item("a", [(photo, nil)], modified: monday)), "Size unknown.")
        XCTAssertNil(FastScanPlan.reusable(before, for: item("a", [(photo, 100)], modified: nil)), "No date now.")
        XCTAssertNil(FastScanPlan.reusable(nil, for: item("a", [(photo, 100)], modified: monday)))
    }

    func testOnlyReadRecordsWithADateAreReused() {
        let unread = record("a", [ResourceFingerprint(type: photo, digest: "", bytes: 100)], modified: monday)
        XCTAssertNil(FastScanPlan.reusable(unread, for: item("a", [(photo, 100)], modified: monday)), "Nothing to reuse.")
        let oldScan = record("a", [ResourceFingerprint(type: photo, digest: "abc", bytes: 100)], modified: nil)
        XCTAssertNil(FastScanPlan.reusable(oldScan, for: item("a", [(photo, 100)], modified: monday)), "Saved before dates were kept.")
        let failed = record("a", [ResourceFingerprint(type: photo, digest: "abc", bytes: 100)], modified: monday, issue: "Not here")
        XCTAssertNil(FastScanPlan.reusable(failed, for: item("a", [(photo, 100)], modified: monday)))
    }

    func testReadingKeepsEveryOtherDetail() {
        var original = AssetRecord(id: "a", filename: "IMG_1.HEIC", mediaType: 1, favorite: true, createdAt: monday, resources: [],
                                   issue: nil, isScreenshot: true, subtypes: 4, animated: false, burstID: "b", burstFrames: 3,
                                   pixelWidth: 10, pixelHeight: 20, hasLocation: true, albumIDs: ["x"], latitude: 1.5, longitude: 2.5)
        original.modifiedAt = monday
        let files = [ResourceFingerprint(type: photo, digest: "abc", bytes: 100)]
        let read = original.reading(files, issue: nil, cloudBytes: nil)
        XCTAssertEqual(read.resources, files)
        XCTAssertEqual(read.filename, "IMG_1.HEIC")
        XCTAssertEqual(read.createdAt, monday)
        XCTAssertEqual(read.modifiedAt, monday)
        XCTAssertEqual(read.burstFrames, 3)
        XCTAssertEqual(read.albumIDs, ["x"])
        XCTAssertEqual(read.latitude, 1.5)
        XCTAssertEqual(read.isScreenshot, true)
        let cloud = original.reading([], issue: "In iCloud", cloudBytes: 900)
        XCTAssertTrue(cloud.inICloud)
        XCTAssertEqual(cloud.displayBytes, 900)
    }

    // MARK: Keep the oldest copy (item 9)

    func testDuplicatesKeepTheOldestCopy() throws {
        let same = [ResourceFingerprint(type: photo, digest: "abc", bytes: 100)]
        let group = try XCTUnwrap(snapshot([
            record("a", same, created: monday.addingTimeInterval(60)),
            record("b", same, created: monday),
            record("c", same, created: nil),
            record("d", same, created: monday.addingTimeInterval(3_600))
        ]).groups.first)
        XCTAssertEqual(group.assets.map(\.id), ["b", "a", "d", "c"], "Oldest first; no date last.")
        let plan = try XCTUnwrap(DuplicateRemovalPlan(group: group))
        XCTAssertEqual(plan.keepID, "b")
        XCTAssertEqual(plan.removeIDs.sorted(), ["a", "c", "d"])
    }

    func testAFavoriteIsStillKeptBeforeTheOldest() throws {
        let same = [ResourceFingerprint(type: photo, digest: "abc", bytes: 100)]
        let group = try XCTUnwrap(snapshot([
            record("old", same, created: monday),
            record("loved", same, favorite: true, created: monday.addingTimeInterval(86_400))
        ]).groups.first)
        XCTAssertEqual(group.assets.first?.id, "loved")
        let plan = try XCTUnwrap(DuplicateRemovalPlan(group: group))
        XCTAssertEqual(plan.keepID, "loved")
        XCTAssertEqual(plan.removeIDs, ["old"])
    }

    func testSameDateFallsBackToTheID() throws {
        let same = [ResourceFingerprint(type: photo, digest: "abc", bytes: 100)]
        let group = try XCTUnwrap(snapshot([record("z", same, created: monday), record("m", same, created: monday)]).groups.first)
        XCTAssertEqual(group.assets.map(\.id), ["m", "z"])
    }

    // MARK: Progress and timings

    func testProgressIsThrottledButAlwaysReportsTheEnd() {
        var throttle = ProgressThrottle(interval: 0.2)
        let start = Date()
        XCTAssertTrue(throttle.shouldReport(done: 1, total: 100, now: start))
        XCTAssertFalse(throttle.shouldReport(done: 2, total: 100, now: start.addingTimeInterval(0.05)))
        XCTAssertTrue(throttle.shouldReport(done: 3, total: 100, now: start.addingTimeInterval(0.25)))
        XCTAssertTrue(throttle.shouldReport(done: 100, total: 100, now: start.addingTimeInterval(0.26)), "The last item is always reported.")
    }

    func testTimingsHoldCountsAndDurationsOnly() {
        let stats = ScanStats(items: 1_200, read: 40, reused: 10, checked: 1_150, listSeconds: 1.25, readSeconds: 8)
        XCTAssertTrue(stats.summary.hasPrefix("Scan timings:"))
        XCTAssertTrue(stats.summary.contains("40 read in full"))
        XCTAssertTrue(stats.summary.contains("checked quickly"))
    }
}
