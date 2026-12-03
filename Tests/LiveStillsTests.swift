import XCTest
import Photos
@testable import SmartPhotoVault

final class LiveStillsTests: XCTestCase {
    private let photo = PHAssetResourceType.photo.rawValue
    private let video = PHAssetResourceType.pairedVideo.rawValue
    private let fullPhoto = PHAssetResourceType.fullSizePhoto.rawValue
    private let fullVideo = PHAssetResourceType.fullSizePairedVideo.rawValue
    private let adjustment = PHAssetResourceType.adjustmentData.rawValue

    private func live(_ id: String, still: Int64 = 2_000_000, clip: Int64 = 1_700_000, favorite: Bool = false,
                      extra: [(Int, Int64)] = [], inICloud: Bool = false) -> AssetRecord {
        var resources = [ResourceFingerprint(type: photo, digest: "\(id)-still", bytes: still),
                         ResourceFingerprint(type: video, digest: "\(id)-clip", bytes: clip)]
        resources += extra.enumerated().map { ResourceFingerprint(type: $1.0, digest: "\(id)-\($0)", bytes: $1.1) }
        return AssetRecord(id: id, filename: "\(id).HEIC", mediaType: PHAssetMediaType.image.rawValue, favorite: favorite,
                           createdAt: nil, resources: inICloud ? [] : resources,
                           issue: inICloud ? "Original resource is not available locally." : nil,
                           subtypes: PHAssetMediaSubtype.photoLive.rawValue,
                           cloudBytes: inICloud ? still + clip : nil)
    }

    private func plain(_ id: String) -> AssetRecord {
        AssetRecord(id: id, filename: "\(id).HEIC", mediaType: PHAssetMediaType.image.rawValue, favorite: false, createdAt: nil,
                    resources: [ResourceFingerprint(type: photo, digest: id, bytes: 3_000_000)], issue: nil,
                    subtypes: 0)
    }

    func testOnlyLivePhotosBiggestSavingFirstAndNothingPreselected() {
        let summary = LiveStillRules.summary([plain("p"), live("small", clip: 1_000_000), live("big", clip: 3_000_000), live("mid")])
        XCTAssertEqual(summary.candidates.map(\.id), ["big", "mid", "small"], "Biggest saving first; plain photos are not Live Photos.")
        XCTAssertEqual(summary.readyCount, 3)
        XCTAssertEqual(summary.readyBytes, 5_700_000, "The saving is the paired videos.")
        XCTAssertEqual(summary.tileDetail, "3 · \(Int64(5_700_000).fileSize)")
    }

    func testFavoritesAreNeverOffered() {
        let summary = LiveStillRules.summary([live("fav", favorite: true), live("ok")])
        XCTAssertEqual(summary.ready.map(\.id), ["ok"])
        XCTAssertEqual(summary.candidates.first { $0.id == "fav" }?.skip, .kept)
        XCTAssertEqual(summary.readyBytes, 1_700_000, "Favorites don't count toward the total.")
    }

    func testSharedLibraryItemsStay() {
        let summary = LiveStillRules.summary([live("shared"), live("mine")], shared: ["shared"])
        XCTAssertEqual(summary.ready.map(\.id), ["mine"])
        XCTAssertEqual(summary.candidates.first { $0.id == "shared" }?.skip, .sharedLibrary)
    }

    func testICloudOnlyOriginalsNeedDownloadingFirst() {
        let summary = LiveStillRules.summary([live("cloud", inICloud: true), live("here")])
        XCTAssertEqual(summary.ready.map(\.id), ["here"])
        XCTAssertEqual(summary.candidates.first { $0.id == "cloud" }?.skip, .inICloud)
        XCTAssertEqual(summary.candidates.first { $0.id == "cloud" }?.savingBytes, 0, "No files read, so no saving is promised.")
    }

    func testEditedLivePhotoKeepsTheEditedStillAndSavesTheRest() {
        // Original still 2 MB, clip 1.7 MB, edited still 2.5 MB, edited clip 1.8 MB, edit data 10 KB.
        let edited = live("edited", extra: [(fullPhoto, 2_500_000), (fullVideo, 1_800_000), (adjustment, 10_000)])
        XCTAssertTrue(LiveStillRules.isEdited(edited))
        XCTAssertEqual(LiveStillRules.stillType(edited: true), fullPhoto, "The new still is made from the edited photo.")
        XCTAssertEqual(LiveStillRules.saving(edited), 2_000_000 + 1_700_000 + 1_800_000 + 10_000,
                       "Everything but the edited still goes with the Live Photo.")
        let summary = LiveStillRules.summary([edited])
        XCTAssertEqual(summary.ready.first?.edited, true)
        XCTAssertFalse(LiveStillRules.isEdited(live("plain")))
        XCTAssertEqual(LiveStillRules.stillType(edited: false), photo)
    }

    func testStillsAlreadyMadeWaitAndAreNeverOfferedAgain() {
        // "a" became the still "a-still", which is in the results too and is not a Live Photo.
        var still = plain("a-still")
        still.subtypes = 0
        let summary = LiveStillRules.summary([live("a"), still, live("b")], made: ["a": "a-still"])
        XCTAssertEqual(summary.ready.map(\.id), ["b"])
        XCTAssertEqual(summary.candidates.first { $0.id == "a" }?.skip, .stillMade)
    }

    func testOneTapOnAllIsPro() {
        XCTAssertTrue(LiveStillRules.canPickAll(pro: true))
        XCTAssertFalse(LiveStillRules.canPickAll(pro: false))
        XCTAssertFalse(ProGate.allows(.allLiveStills, pro: false, grandfathered: true), "Grandfathering covers smart picks only.")
        XCTAssertTrue(ProGate.allows(.allLiveStills, pro: true, grandfathered: false))
    }

    func testMadeStillsAreRememberedUntilTheLivePhotoIsGone() throws {
        let name = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        MadeStills.add(original: "a", still: "a2", store: store)
        MadeStills.add(original: "b", still: "b2", store: store)
        MadeStills.keep(only: ["b"], store: store)
        XCTAssertEqual(MadeStills.all(store), ["b": "b2"])
    }

    func testDisclosureNamesTheCountAndRecentlyDeleted() {
        XCTAssertTrue(LiveStillDisclosure.full(count: 1).contains("turn 1 Live Photo I selected"))
        XCTAssertTrue(LiveStillDisclosure.full(count: 3).contains("turn 3 Live Photos I selected"))
        XCTAssertTrue(LiveStillDisclosure.full(count: 3).contains("Recently Deleted"))
    }

    func testTheDemoLibraryHasLivePhotosToTry() {
        let summary = DemoLibrary.snapshot.liveStills
        XCTAssertGreaterThanOrEqual(summary.readyCount, 2)
    }
}
