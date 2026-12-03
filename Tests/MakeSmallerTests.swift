import XCTest
import AVFoundation
import Photos
import VideoToolbox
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

    // MARK: - Make smaller from Large videos (dev round item 5)

    func testLevelsGetSmallerAndNeverGoAbove1080p() {
        XCTAssertEqual(ShrinkLevel.allCases, [.high, .medium, .small])
        XCTAssertGreaterThan(ShrinkLevel.high.videoBitrate, ShrinkLevel.medium.videoBitrate)
        XCTAssertGreaterThan(ShrinkLevel.medium.videoBitrate, ShrinkLevel.small.videoBitrate)
        for level in ShrinkLevel.allCases { XCTAssertLessThanOrEqual(level.longSide, 1920) }
    }

    func testA4KVideoFitsTheLevelsFrameAtItsBitrate() {
        XCTAssertEqual(ShrinkSettings.plan(width: 3840, height: 2160, level: .medium), ShrinkSize(width: 1920, height: 1080, bitrate: 5_000_000))
        XCTAssertEqual(ShrinkSettings.plan(width: 3840, height: 2160, level: .high), ShrinkSize(width: 1920, height: 1080, bitrate: 10_000_000))
        XCTAssertEqual(ShrinkSettings.plan(width: 1080, height: 1920, level: .small), ShrinkSize(width: 720, height: 1280, bitrate: 2_000_000),
                       "A portrait video keeps its shape.")
    }

    func testASmallerPictureIsNeverMadeLargerAndGetsFewerBits() {
        let size = ShrinkSettings.plan(width: 1280, height: 720, level: .high)
        XCTAssertEqual(size.width, 1280)
        XCTAssertEqual(size.height, 720)
        XCTAssertLessThan(size.bitrate, ShrinkLevel.high.videoBitrate)
        XCTAssertGreaterThanOrEqual(size.bitrate, ShrinkLevel.high.videoBitrate / 4)
        let odd = ShrinkSettings.plan(width: 1001, height: 563, level: .small)
        XCTAssertEqual(odd.width % 2, 0)
        XCTAssertEqual(odd.height % 2, 0)
    }

    func testEncoderSettingsAreHEVCWithAnExplicitBitrateAndKeepHDR() throws {
        let size = ShrinkSize(width: 1920, height: 1080, bitrate: 5_000_000)
        let plain = ShrinkSettings.videoSettings(size, hdr: false)
        XCTAssertEqual(plain[AVVideoCodecKey] as? AVVideoCodecType, .hevc)
        XCTAssertEqual(plain[AVVideoWidthKey] as? Int, 1920)
        XCTAssertEqual(plain[AVVideoHeightKey] as? Int, 1080)
        let compression = try XCTUnwrap(plain[AVVideoCompressionPropertiesKey] as? [String: Any])
        XCTAssertEqual(compression[AVVideoAverageBitRateKey] as? Int, 5_000_000)
        XCTAssertNil(compression[AVVideoProfileLevelKey])
        let hdr = ShrinkSettings.videoSettings(size, hdr: true)
        let hdrCompression = try XCTUnwrap(hdr[AVVideoCompressionPropertiesKey] as? [String: Any])
        XCTAssertEqual(hdrCompression[AVVideoProfileLevelKey] as? String, kVTProfileLevel_HEVC_Main10_AutoLevel as String)
        let color = try XCTUnwrap(hdr[AVVideoColorPropertiesKey] as? [String: Any])
        XCTAssertEqual(color[AVVideoTransferFunctionKey] as? String, AVVideoTransferFunction_ITU_R_2100_HLG)
        XCTAssertEqual(ShrinkSettings.audioSettings(.small)[AVEncoderBitRateKey] as? Int, 96_000)
    }

    func testSizeEstimatesComeFromBitrateAndLength() {
        // A two-minute 4K video of 437 MB at Medium: (5 Mbit/s + 128 kbit/s) for 120 s, plus 2%.
        let medium = ShrinkEstimate.bytes(original: 437_000_000, seconds: 120, width: 3840, height: 2160, level: .medium)
        XCTAssertEqual(Double(medium), 78_458_400, accuracy: 1_000)
        let high = ShrinkEstimate.bytes(original: 437_000_000, seconds: 120, width: 3840, height: 2160, level: .high)
        let small = ShrinkEstimate.bytes(original: 437_000_000, seconds: 120, width: 3840, height: 2160, level: .small)
        XCTAssertGreaterThan(high, medium)
        XCTAssertLessThan(small, medium)
        XCTAssertTrue(ShrinkEstimate.worthIt(original: 437_000_000, estimate: medium))
    }

    func testAnEstimateIsNeverBiggerThanTheOriginalAndSmallSavingsAreLeftOut() {
        let tight = ShrinkEstimate.bytes(original: 10_000_000, seconds: 120, width: 1920, height: 1080, level: .high)
        XCTAssertEqual(tight, 10_000_000)
        XCTAssertFalse(ShrinkEstimate.worthIt(original: 10_000_000, estimate: tight))
        XCTAssertFalse(ShrinkEstimate.worthIt(original: 1_000, estimate: 800), "Less than a quarter smaller.")
        XCTAssertTrue(ShrinkEstimate.worthIt(original: 1_000, estimate: 750))
        XCTAssertFalse(ShrinkEstimate.worthIt(original: 0, estimate: 0))
    }

    func testWithoutALengthTheEstimateAssumesAnIPhoneBitrate() {
        // 200 MB at 20 Mbit/s is 80 seconds.
        let guessed = ShrinkEstimate.bytes(original: 200_000_000, seconds: nil, width: 1920, height: 1080, level: .small)
        let known = ShrinkEstimate.bytes(original: 200_000_000, seconds: 80, width: 1920, height: 1080, level: .small)
        XCTAssertEqual(guessed, known)
    }

    func testABatchEstimateCountsOnlyVideosWorthMakingSmaller() {
        let big = video("big", bytes: 437_000_000), already = video("lean", bytes: 20_000_000)
        let batch = ShrinkEstimate.batch([big, already], seconds: ["big": 120, "lean": 120], level: .medium)
        XCTAssertEqual(batch.worth.map(\.id), ["big"])
        XCTAssertEqual(batch.before, 437_000_000)
        XCTAssertLessThan(batch.after, batch.before)
    }

    func testFromLargeVideosFavoritesSloMoPhotosAndShrunkVideosAreNeverOffered() {
        var slowMo = video("slow", bytes: 900_000_000)
        slowMo.subtypes = PHAssetMediaSubtype.videoHighFrameRate.rawValue
        let photo = AssetRecord(id: "photo", filename: "photo.HEIC", mediaType: PHAssetMediaType.image.rawValue, favorite: false,
                                createdAt: nil, resources: [ResourceFingerprint(type: PHAssetResourceType.photo.rawValue, digest: "p", bytes: 5)],
                                issue: nil)
        let videos = [video("a", bytes: 900_000_000), video("not-archived-yet", bytes: 500_000_000),
                      video("fav", bytes: 800_000_000, favorite: true), slowMo, photo,
                      video("done", bytes: 700_000_000), video("small-copy", bytes: 200_000_000)]
        let found = ShrinkBatch.eligible(videos, shrunk: ["done": "small-copy"])
        XCTAssertEqual(found.map(\.id), ["a", "not-archived-yet"], "Unlike the Archive route, a video needn't be archived yet: the batch archives it first.")
    }

    func testNothingIsMadeSmallerWithoutAVerifiedArchiveCopy() {
        let covered = ShrinkBatch.covered(["a", "b", "c", "d"], verifiedBefore: ["a"], copiedNow: ["b", "c"], verifiedAfter: ["a", "b", "d"])
        XCTAssertEqual(covered, ["a", "b"], "c was copied but its copy isn't verified (a drive that didn't confirm); d was never copied in this run.")
        XCTAssertEqual(ShrinkBatch.covered(["a"], verifiedBefore: [], copiedNow: [], verifiedAfter: []), [])
    }

    func testOnlyOriginalsWithASmallerCopyAndAVerifiedArchiveCopyAreRemoved() {
        let removable = ShrinkBatch.removable(["a", "b", "c", "d"], shrunk: ["a": "a2", "b": "b2", "c": "c2"],
                                              verified: ["a", "c", "d"], kept: ["c"])
        XCTAssertEqual(removable, ["a"], "b lost its verified copy, c is a favorite, d has no smaller copy.")
    }

    func testTheSignOffNamesTheDestinationAndCount() {
        XCTAssertEqual(ShrinkDisclosure.line(count: 18, place: "Google Drive"),
                       "I approve copying these 18 videos to Google Drive and adding smaller copies to Photos.")
        XCTAssertEqual(ShrinkDisclosure.line(count: 1, place: "Google Drive"),
                       "I approve copying this video to Google Drive and adding a smaller copy to Photos.")
        XCTAssertTrue(ShrinkDisclosure.full(count: 2, place: "OneDrive").contains("until I remove them separately"))
    }
}
