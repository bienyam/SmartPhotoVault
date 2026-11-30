import XCTest
@testable import SmartPhotoVault

final class ArchiveDuplicatesTests: XCTestCase {
    private func record(_ id: String, photo: String?, digest: String, bytes: Int64 = 1_000, day: Double, place: String = "Google Drive",
                        parts: [ArchivedPart]? = nil) -> ArchivedRecord {
        ArchivedRecord(id: id, name: "IMG_\(id).HEIC", folderName: place, bytes: bytes, digest: digest,
                       date: Date(timeIntervalSince1970: 1_790_000_000 + day * 86_400), viaHomeServer: false, folderBookmark: nil,
                       photoID: photo, parts: parts)
    }

    func testTheFirstCopyStaysAndLaterOnesAreExtra() {
        let first = record("a", photo: "p1", digest: "ABC", day: 0, place: "Google Drive")
        let second = record("b", photo: "p1", digest: "abc", day: 3, place: "USB drive")
        let third = record("c", photo: "p1", digest: "abc", day: 5, place: "Dropbox")
        let other = record("d", photo: "p2", digest: "def", day: 1)
        let groups = DuplicateCopies.groups([third, other, second, first])
        XCTAssertEqual(groups.count, 1, "An item archived once is never offered.")
        XCTAssertEqual(groups[0].keep.id, "a", "The oldest copy is the one that stays.")
        XCTAssertEqual(groups[0].extras.map(\.id), ["b", "c"])
        XCTAssertEqual(groups[0].extraBytes, 2_000)
    }

    func testLivePhotosMatchOnlyWhenEveryFileMatches() {
        let video = ArchivedPart(type: 9, name: "IMG_1.MOV", bytes: 500, digest: "v1")
        let otherVideo = ArchivedPart(type: 9, name: "IMG_1.MOV", bytes: 500, digest: "v2")
        let a = record("a", photo: "p1", digest: "s", day: 0, parts: [video])
        let b = record("b", photo: "p1", digest: "s", day: 1, parts: [otherVideo])
        XCTAssertTrue(DuplicateCopies.groups([a, b]).isEmpty, "Same still, different video: not the same item.")
        let c = record("c", photo: "p1", digest: "s", day: 2, parts: [video])
        XCTAssertEqual(DuplicateCopies.groups([a, b, c]).first?.extras.map(\.id), ["c"])
    }

    func testSelectionMatchesByItemOrFingerprint() {
        let saved = [record("a", photo: "p1", digest: "abc", day: 0), record("b", photo: "p9", digest: "fff", bytes: 42, day: 1)]
        let items = [
            ArchiveItem(id: "p1", name: "one", source: .photo("p1", expected: nil)),
            ArchiveItem(id: "p2", name: "copy of nine", source: .photo("p2", expected: ResourceFingerprint(type: 1, digest: "FFF", bytes: 42))),
            ArchiveItem(id: "p3", name: "new", source: .photo("p3", expected: ResourceFingerprint(type: 1, digest: "zzz", bytes: 7))),
            ArchiveItem(id: "file", name: "doc.pdf", source: .file(URL(fileURLWithPath: "/tmp/doc.pdf")))
        ]
        let found = ArchiveRepeats.find(items, in: saved)
        XCTAssertEqual(Set(found.keys), ["p1", "p2"], "New items and Files picks are never flagged.")
        XCTAssertEqual(found["p2"]?.id, "b")
        XCTAssertTrue(ArchiveRepeats.summary(found).hasPrefix("2 of these are already archived: Google Drive"))
    }

    func testTheSignOffSaysOneCopyStaysAndWhatCanBeRestored() {
        let text = DuplicateCopiesView.fullText(count: 3)
        XCTAssertTrue(text.contains("One copy of each item always stays"))
        XCTAssertTrue(text.contains("deleted for good"))
        XCTAssertTrue(text.contains("Nothing in Apple Photos changes"))
    }
}
