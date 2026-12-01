import Foundation
import XCTest
@testable import SmartPhotoVault

/// The shared copy loop for a Files folder or drive, run on real files in a temporary folder.
/// Records go to a list in the test, never to the app's archive list.
@MainActor
final class ArchiveEngineTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("ArchiveEngineTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("source"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Archive"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func file(_ name: String, bytes: Int) throws -> ArchiveItem {
        let url = root.appendingPathComponent("source").appendingPathComponent(name)
        try Data((0..<bytes).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ name.count) }).write(to: url)
        return ArchiveItem(id: name, name: name, source: .file(url))
    }

    func testCopyToFolderCopiesChecksAndRecordsEachItem() async throws {
        let items = [try file("a.jpg", bytes: 5_000), try file("b.mov", bytes: 12_345)]
        let missing = ArchiveItem(id: "gone", name: "gone.jpg", source: .file(root.appendingPathComponent("source/gone.jpg")))
        let destination = root.appendingPathComponent("Archive")
        let run = ArchiveRun()
        run.start(3)
        var saved: [ArchivedRecord] = []

        let result = await ArchiveEngine.copyToFolder(items + [missing], destination: destination, home: false, wifi: nil,
                                                      run: run, saveRecord: { saved.append($0); return true })

        XCTAssertEqual(Set(result.successes.map(\.id)), ["a.jpg", "b.mov"])
        XCTAssertEqual(Set(result.copies.keys), ["a.jpg", "b.mov"])
        XCTAssertEqual(result.copiedBytes, 5_000 + 12_345)
        XCTAssertEqual(result.problems.count, 1)
        XCTAssertTrue(result.problems[0].hasPrefix("gone.jpg — "))
        XCTAssertEqual(saved.count, 2)
        for record in saved {
            XCTAssertEqual(record.folderName, "Archive")
            XCTAssertFalse(record.viaHomeServer)
            XCTAssertNil(record.photoID)
            let copy = destination.appendingPathComponent(record.name)
            let original = root.appendingPathComponent("source").appendingPathComponent(record.name)
            XCTAssertEqual(try Data(contentsOf: copy), try Data(contentsOf: original))
        }
        XCTAssertEqual(run.tried, 3)
        XCTAssertEqual(run.copied, 2)
        XCTAssertEqual(run.failures, 1)
        XCTAssertEqual(run.bytes, 5_000 + 12_345)
    }

    func testACopyThatCannotBeRecordedIsNeverOfferedForRemoval() async throws {
        let item = try file("c.jpg", bytes: 2_048)
        let run = ArchiveRun()
        run.start(1)

        let result = await ArchiveEngine.copyToFolder([item], destination: root.appendingPathComponent("Archive"), home: true,
                                                      wifi: nil, run: run, saveRecord: { _ in false })

        XCTAssertEqual(result.successes.count, 1)
        XCTAssertTrue(result.copies.isEmpty)
        XCTAssertEqual(result.problems.count, 1)
        XCTAssertTrue(result.problems[0].contains("couldn't be added to Get back"))
    }

    func testStoppingBeforeTheStartCopiesNothing() async throws {
        let item = try file("d.jpg", bytes: 1_024)
        let run = ArchiveRun()
        run.start(1)
        run.stopping = true

        let result = await ArchiveEngine.copyToFolder([item], destination: root.appendingPathComponent("Archive"), home: false,
                                                      wifi: nil, run: run, saveRecord: { _ in XCTFail("Nothing should be recorded"); return true })

        XCTAssertTrue(result.successes.isEmpty)
        XCTAssertEqual(run.tried, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Archive/d.jpg").path))
    }

    // MARK: - Paths the review asked for

    /// The drive doesn't confirm it saved everything: the copies stay listed, but none may be deleted.
    func testAFailedDriveFlushMakesNothingDeletable() async throws {
        let items = [try file("f1.jpg", bytes: 1_500), try file("f2.jpg", bytes: 2_500)]
        let run = ArchiveRun()
        run.start(2)
        struct NotFlushed: Error {}
        var saved = 0

        let result = await ArchiveEngine.copyToFolder(items, destination: root.appendingPathComponent("Archive"), home: false, wifi: nil,
                                                      run: run, saveRecord: { _ in saved += 1; return true },
                                                      flush: { _, _ in throw NotFlushed() })

        XCTAssertEqual(result.successes.count, 2, "The copies were made and are kept for Get back.")
        XCTAssertEqual(saved, 2)
        XCTAssertTrue(result.copies.isEmpty, "Nothing may be deleted until the drive confirms it saved everything.")
        XCTAssertEqual(result.problems.last, "The drive didn't confirm it saved everything, so nothing can be deleted yet. The copies are on the drive; check them from the drive panel.")
        XCTAssertEqual(run.phase, "Making sure the drive saved everything…")
    }

    /// A working flush is called once for the whole batch, with the last copy and the destination.
    func testTheDriveIsFlushedOnceForTheBatch() async throws {
        let items = [try file("g1.jpg", bytes: 100), try file("g2.jpg", bytes: 200), try file("g3.jpg", bytes: 300)]
        let destination = root.appendingPathComponent("Archive")
        let run = ArchiveRun()
        run.start(3)
        let calls = FlushCalls()

        let result = await ArchiveEngine.copyToFolder(items, destination: destination, home: false, wifi: nil, run: run,
                                                      saveRecord: { _ in true }, flush: { file, folder in calls.add(file, folder) })

        XCTAssertEqual(calls.all.count, 1)
        XCTAssertEqual(calls.all.first?.1, destination)
        XCTAssertEqual(Set(result.copies.keys), ["g1.jpg", "g2.jpg", "g3.jpg"])
    }

    /// Google Drive without a sign-in: the folder can't be found, so nothing is tried or recorded.
    func testGoogleDriveWithoutSignInCopiesNothing() async throws {
        let items = [try file("h1.jpg", bytes: 100), try file("h2.jpg", bytes: 100)]
        let run = ArchiveRun()
        run.start(2)
        let saved = OnlineFolders.chosen(.google)
        OnlineFolders.choose(.root, for: .google)
        defer { OnlineFolders.choose(saved, for: .google) }

        let result = await ArchiveEngine.copyToGoogleDrive(items, accessToken: { throw GoogleDriveError.notConnected }, run: run)

        XCTAssertTrue(result.records.isEmpty)
        XCTAssertTrue(result.copies.isEmpty)
        XCTAssertTrue(result.copiedItems.isEmpty)
        XCTAssertEqual(result.problems, [GoogleDriveError.notConnected.localizedDescription])
        XCTAssertEqual(run.copied, 0)
    }

    /// OneDrive or Dropbox with no token for an item: that item fails with "not connected", is counted as
    /// tried and failed, and is never recorded or offered for removal.
    func testCloudWithoutATokenReportsEachItemAndRecordsNothing() async throws {
        let items = [try file("c1.jpg", bytes: 100), try file("c2.jpg", bytes: 100), try file("c3.jpg", bytes: 100)]
        for service in [CloudService.oneDrive, .dropbox] {
            let run = ArchiveRun()
            run.start(items.count)
            let result = await ArchiveEngine.copyToCloud(items, service: service, folder: .root,
                                                         accessToken: { throw CloudError.notConnected(service.name) }, run: run)
            XCTAssertTrue(result.records.isEmpty, service.name)
            XCTAssertTrue(result.copies.isEmpty, service.name)
            XCTAssertEqual(result.problems.count, items.count, service.name)
            XCTAssertEqual(Set(result.problems.map { String($0.prefix(6)) }), ["c1.jpg", "c2.jpg", "c3.jpg"], service.name)
            XCTAssertEqual(run.tried, items.count, service.name)
            XCTAssertEqual(run.failures, items.count, service.name)
            XCTAssertEqual(run.copied, 0, service.name)
        }
    }

    func testTheArchiveTabStillCopiesSixAtOnce() {
        XCTAssertEqual(ArchiveEngine.copiesAtOnce, 6)
        XCTAssertEqual(PhotoArchiveView.copiesAtOnce, ArchiveEngine.copiesAtOnce)
    }
}

/// Records flush calls from the copy's background task.
private final class FlushCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [(URL, URL)] = []
    func add(_ file: URL, _ folder: URL) { lock.lock(); calls.append((file, folder)); lock.unlock() }
    var all: [(URL, URL)] { lock.lock(); defer { lock.unlock() }; return calls }
}
