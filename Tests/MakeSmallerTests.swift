import XCTest
import Photos
@testable import SmartPhotoVault

final class MakeSmallerTests: XCTestCase {
    private func video(_ id: String, bytes: Int64, favorite: Bool = false) -> AssetRecord {
        AssetRecord(id: id, filename: "\(id).MOV", mediaType: PHAssetMediaType.video.rawValue, favorite: favorite,
                    createdAt: nil,
                    resources: [ResourceFingerprint(type: PHAssetResourceType.video.rawValue, digest: id, bytes: bytes)],
                    issue: nil)
    }

    func testOnlyArchivedLargeNonFavoriteVideosNotYetShrunk() {
        let videos = [video("a", bytes: 900_000_000), video("b", bytes: 500_000_000), video("fav", bytes: 800_000_000, favorite: true),
                      video("tiny", bytes: 20_000_000), video("done", bytes: 700_000_000), video("small-copy", bytes: 200_000_000)]
        let found = ShrinkCandidates.pick(videos: videos, archivedPhotoIDs: ["a", "fav", "tiny", "done", "small-copy"],
                                          shrunk: ["done": "small-copy"])
        XCTAssertEqual(found.ready.map(\.id), ["a"], "Favorites, small videos, shrunk originals and their small copies are never offered.")
        XCTAssertEqual(found.notArchived, 1, "b is large but not archived yet.")
    }

    func testASmallerCopyMustSaveAQuarterAndPlayAsLong() {
        XCTAssertTrue(ShrinkCandidates.worthKeeping(original: 1_000, smaller: 700, originalSeconds: 60, smallerSeconds: 60.2))
        XCTAssertFalse(ShrinkCandidates.worthKeeping(original: 1_000, smaller: 800, originalSeconds: 60, smallerSeconds: 60))
        XCTAssertFalse(ShrinkCandidates.worthKeeping(original: 1_000, smaller: 500, originalSeconds: 60, smallerSeconds: 55))
        XCTAssertFalse(ShrinkCandidates.worthKeeping(original: 1_000, smaller: 0, originalSeconds: 60, smallerSeconds: 60))
    }

    func testShrunkOriginalsAreRememberedUntilGone() throws {
        let name = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        ShrunkVideos.add(original: "a", smaller: "a2", store: store)
        ShrunkVideos.add(original: "b", smaller: "b2", store: store)
        ShrunkVideos.keep(only: ["b"], store: store)
        XCTAssertEqual(ShrunkVideos.all(store), ["b": "b2"])
    }
}
