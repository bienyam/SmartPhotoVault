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

    // MARK: - Picked folder plus path (Memories)

    func testSubpathsGoInsideThePickedFolderAndAreRecorded() async throws {
        let abby = try file("IMG_1.HEIC", bytes: 3_000)
        let family = try file("IMG_2.MOV", bytes: 4_000)
        let loose = try file("IMG_3.HEIC", bytes: 500)
        let destination = root.appendingPathComponent("Archive")
        let paths = ["IMG_1.HEIC": "TidyAway/Abby/2026/First steps", "IMG_2.MOV": "TidyAway/Family/2026/Lake weekend"]
        let run = ArchiveRun()
        run.start(3)
        var saved: [ArchivedRecord] = []

        let result = await ArchiveEngine.copyToFolder([abby, family, loose], destination: destination, home: false, wifi: nil, run: run,
                                                      subpath: { paths[$0.id] }, saveRecord: { saved.append($0); return true })

        XCTAssertTrue(result.problems.isEmpty, "\(result.problems)")
        XCTAssertEqual(Set(result.copies.keys), ["IMG_1.HEIC", "IMG_2.MOV", "IMG_3.HEIC"])
        let byName = Dictionary(uniqueKeysWithValues: saved.map { ($0.name, $0) })
        XCTAssertEqual(byName["IMG_1.HEIC"]?.storedPath, "TidyAway/Abby/2026/First steps/IMG_1.HEIC")
        XCTAssertEqual(byName["IMG_2.MOV"]?.subpath, "TidyAway/Family/2026/Lake weekend")
        XCTAssertNil(byName["IMG_3.HEIC"]?.subpath, "No path: straight into the picked folder, as on the Archive tab.")
        for record in saved {
            XCTAssertEqual(record.folderName, "Archive", "The record still names the folder the person picked.")
            XCTAssertTrue(FileManager.default.fileExists(atPath: destination.appendingPathComponent(record.storedPath).path))
            // The check before removal finds the copy through the picked folder plus the path.
            let stamp = try VerifiedArchive.copyStamp(named: record.storedPath, in: destination, wifi: nil, offDevice: false)
            XCTAssertEqual(stamp.bytes, record.bytes)
        }
    }

    func testAPathThatWouldLeaveThePickedFolderIsRefused() async throws {
        let item = try file("e.jpg", bytes: 100)
        let run = ArchiveRun()
        run.start(1)
        let result = await ArchiveEngine.copyToFolder([item], destination: root.appendingPathComponent("Archive"), home: false,
                                                      wifi: nil, run: run, subpath: { _ in "TidyAway/../../Elsewhere" },
                                                      saveRecord: { _ in XCTFail("Nothing should be recorded"); return true })
        XCTAssertTrue(result.successes.isEmpty)
        XCTAssertEqual(result.problems.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Elsewhere").path))
        for bad in ["", "/Abby", "Abby//2026", ".hidden", "Abby/.", "a:b"] {
            XCTAssertThrowsError(try ArchiveEngine.subfolder(bad, in: root), bad)
        }
    }

    func testRecordsFromBefore2_0HaveNoPathAndReadAsBefore() throws {
        let old = #"{"id":"r","name":"IMG_9.HEIC","folderName":"Archive","bytes":10,"digest":"ab","date":0,"viaHomeServer":false}"#
        let record = try JSONDecoder().decode(ArchivedRecord.self, from: Data(old.utf8))
        XCTAssertNil(record.subpath)
        XCTAssertEqual(record.storedPath, "IMG_9.HEIC")
        var withPath = record
        withPath.subpath = "TidyAway/Abby/2026"
        withPath.parts = [ArchivedPart(type: 9, name: "IMG_9.MOV", bytes: 5, digest: "cd")]
        XCTAssertEqual(withPath.files.map(\.storedPath), ["TidyAway/Abby/2026/IMG_9.HEIC", "TidyAway/Abby/2026/IMG_9.MOV"],
                       "A Live Photo's video sits beside its photo in the same folder.")
    }

    func testTheArchiveTabStillCopiesSixAtOnce() {
        XCTAssertEqual(ArchiveEngine.copiesAtOnce, 6)
        XCTAssertEqual(PhotoArchiveView.copiesAtOnce, ArchiveEngine.copiesAtOnce)
    }
}
