import XCTest
@testable import SmartPhotoVault

final class LargeFilesTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("LargeFiles-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Trips/2024"), withIntermediateDirectories: true)
        try Data(count: 3_000).write(to: folder.appendingPathComponent("small.txt"))
        try Data(count: 50_000).write(to: folder.appendingPathComponent("Trips/2024/beach.mov"))
        try Data(count: 20_000).write(to: folder.appendingPathComponent("notes.pdf"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testBiggestFirstAboveTheMinimumWithWhereTheyAre() {
        let scan = LargeFileScan.scan(folder, minimum: 10_000)
        XCTAssertEqual(scan.fileCount, 3)
        XCTAssertEqual(scan.files.map(\.name), ["beach.mov", "notes.pdf"], "Biggest first; small files are only counted.")
        XCTAssertEqual(scan.files.first?.folder, "\(folder.lastPathComponent)/Trips/2024")
        XCTAssertEqual(scan.files.first?.bytes, 50_000)
        XCTAssertTrue(scan.files.allSatisfy { $0.downloaded && !$0.inICloud })
        XCTAssertGreaterThan(scan.localBytes, 0)
        XCTAssertFalse(scan.more)
    }

    func testTheListIsCappedAndSaysSo() {
        let scan = LargeFileScan.scan(folder, minimum: 1, limit: 2)
        XCTAssertEqual(scan.files.count, 2)
        XCTAssertTrue(scan.more)
    }

    func testAStoppedScanReturnsWhatItFound() {
        let scan = LargeFileScan.scan(folder, minimum: 1, cancelled: { true })
        XCTAssertEqual(scan.fileCount, 0)
    }

    func testSignOffsSayWhereFilesGoAndHowToGetThemBack() {
        XCTAssertTrue(LargeFileAction.moveToRecentlyDeleted.shortLine(count: 2).contains("restore them for 30 days"))
        XCTAssertTrue(LargeFileAction.removeDownload.shortLine(count: 1).contains("stay in iCloud Drive"))
        XCTAssertTrue(LargeFileAction.moveToRecentlyDeleted.fullText(count: 2, folder: "Downloads").contains("stays where it is"))
    }
}
