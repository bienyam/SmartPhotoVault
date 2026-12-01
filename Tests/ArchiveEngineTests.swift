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

    func testTheArchiveTabStillCopiesSixAtOnce() {
        XCTAssertEqual(ArchiveEngine.copiesAtOnce, 6)
        XCTAssertEqual(PhotoArchiveView.copiesAtOnce, ArchiveEngine.copiesAtOnce)
    }
}
