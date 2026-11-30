import XCTest
@testable import SmartPhotoVault

final class RemovalSpeedTests: XCTestCase {
    func testEveryOriginalIsStillReadInFullByDefault() {
        // Owner, 2026-11-24. Changing this needs the owner's yes.
        XCTAssertTrue(ProofReading.fullReadEveryTime)
        let copied = Date(timeIntervalSince1970: 1_790_000_000)
        XCTAssertTrue(ProofReading.readInFull(modified: copied.addingTimeInterval(-60), copiedAt: copied))
    }

    func testWhenSwitchedOnlyChangedOrUnknownOriginalsAreReadAgain() {
        let copied = Date(timeIntervalSince1970: 1_790_000_000)
        XCTAssertFalse(ProofReading.readInFull(modified: copied.addingTimeInterval(-60), copiedAt: copied, always: false),
                       "Unchanged since the copy: files and size are checked instead.")
        XCTAssertTrue(ProofReading.readInFull(modified: copied.addingTimeInterval(60), copiedAt: copied, always: false),
                      "Edited after the copy: read again in full.")
        XCTAssertTrue(ProofReading.readInFull(modified: nil, copiedAt: copied, always: false), "Unknown: read again in full.")
    }

    func testTimingReadsNaturally() {
        let start = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(RemovalTiming.seconds(since: start, now: start.addingTimeInterval(2.34)), "2.3 s")
        XCTAssertEqual(RemovalTiming.seconds(since: start, now: start.addingTimeInterval(95.6)), "96 s")
        XCTAssertEqual(RemovalTiming.seconds(since: start, now: start.addingTimeInterval(-5)), "0.0 s")
    }
}
