import XCTest
import Photos
@testable import SmartPhotoVault

/// Look-alike sets and the best-shot pick, with made-up prints and scores. Prints here are single
/// numbers and the distance is how far apart they are, so the thresholds can be checked by hand.
final class LookAlikeTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func sets(_ shots: [(id: String, seconds: Double, print: Float?)]) -> [[String]] {
        let prints = Dictionary(uniqueKeysWithValues: shots.map { ($0.id, $0.print) })
        let photos = shots.map { LookAlikeGrouper.Photo(id: $0.id, date: start.addingTimeInterval($0.seconds)) }
        return LookAlikeGrouper.sets(photos, print: { prints[$0] ?? nil }, distance: { abs($0 - $1) })
    }

    private var near: Float { LookAlikes.sameShot * 0.3 }

    // MARK: - Grouping

    func testPhotosMomentsApartThatLookAlikeFormOneSet() {
        XCTAssertEqual(sets([("a", 0, 0), ("b", 10, near), ("c", 20, near * 2)]), [["a", "b", "c"]])
    }

    func testAPhotoAfterTheGapStartsAgain() {
        let late = LookAlikes.maxGap + 10
        XCTAssertEqual(sets([("a", 0, 0), ("b", 10, 0), ("c", 10 + late, 0), ("d", 15 + late, 0)]), [["a", "b"], ["c", "d"]])
    }

    func testASetNeverSpansMoreThanTheLimit() {
        let step = LookAlikes.maxGap * 0.8
        let count = Int(LookAlikes.maxSpan * 2 / step)
        let shots = (0..<count).map { (id: "p\($0)", seconds: Double($0) * step, print: Optional(Float(0))) }
        let found = sets(shots)
        XCTAssertGreaterThan(found.count, 1, "A long run of the same view is split by time.")
        let dates = Dictionary(uniqueKeysWithValues: shots.map { ($0.id, $0.seconds) })
        for set in found {
            let times = set.compactMap { dates[$0] }
            XCTAssertLessThanOrEqual((times.last ?? 0) - (times.first ?? 0), LookAlikes.maxSpan)
        }
        XCTAssertEqual(found.flatMap { $0 }.count, count, "Every photo still lands in a set.")
    }

    func testAPhotoIsComparedWithTheSetNotOnlyThePhotoBeforeIt() {
        // b is something else taken in between; c matches a.
        let found = sets([("a", 0, 0), ("b", 5, 10), ("c", 10, near)])
        XCTAssertEqual(found, [["a", "c"]])
    }

    func testASlowPanDoesNotChainIntoOneSet() {
        let step = LookAlikes.sameShot * 0.9
        let shots = (0..<10).map { (id: "p\($0)", seconds: Double($0) * 3, print: Optional(Float($0) * step)) }
        let found = sets(shots)
        let prints = Dictionary(uniqueKeysWithValues: shots.map { ($0.id, $0.print ?? 0) })
        for set in found {
            guard let first = set.first.flatMap({ prints[$0] }) else { continue }
            for id in set { XCTAssertLessThanOrEqual(abs((prints[id] ?? 0) - first), LookAlikes.setDrift) }
        }
        XCTAssertGreaterThan(found.count, 1)
    }

    func testTwoSubjectsTakenInTurnMakeTwoSets() {
        let found = sets([("a", 0, 0), ("x", 2, 10), ("b", 4, near), ("y", 6, 10 + near)])
        XCTAssertEqual(found, [["a", "b"], ["x", "y"]])
    }

    func testAPhotoWithoutAPrintIsLeftOutWithoutBreakingTheSet() {
        XCTAssertEqual(sets([("a", 0, 0), ("gone", 5, nil), ("b", 10, near)]), [["a", "b"]])
    }

    func testDistanceIsEuclidean() {
        XCTAssertEqual(LookAlikes.distance([0, 0], [3, 4]), 5)
        XCTAssertNil(LookAlikes.distance([0, 0], [1]), "Prints of different sizes can't be compared.")
    }

    // MARK: - Best shot

    private func shot(_ id: String, sharp: Double, faces: Int? = nil, open: Int? = nil, quality: Double? = nil,
                      aesthetics: Double? = nil, favorite: Bool = false, edited: Bool = false) -> LookAlikeBest.Shot {
        LookAlikeBest.Shot(id: id, favorite: favorite, keptForGood: favorite, edited: edited, sharpness: sharp,
                           faces: faces, eyesOpen: open, faceQuality: quality, aesthetics: aesthetics)
    }

    func testEyesOpenBeatsASharperShotWithClosedEyes() {
        let pick = LookAlikeBest.pick([shot("closed", sharp: 900, faces: 1, open: 0, quality: 0.8),
                                       shot("open", sharp: 500, faces: 1, open: 1, quality: 0.5)])
        XCTAssertEqual(pick?.id, "open")
        XCTAssertEqual(pick?.reason, "eyes open")
    }

    func testEveryoneWithEyesOpenBeatsMostOfThem() {
        let pick = LookAlikeBest.pick([shot("one-blinks", sharp: 900, faces: 3, open: 2),
                                       shot("all", sharp: 400, faces: 3, open: 3)])
        XCTAssertEqual(pick?.id, "all")
        XCTAssertEqual(pick?.reason, "everyone's eyes open")
    }

    func testAFavoriteOrAnEditedPhotoAlwaysStays() {
        let shots = [shot("best", sharp: 900, faces: 1, open: 1, quality: 0.9, aesthetics: 0.9),
                     shot("edited", sharp: 100, faces: 1, open: 0, edited: true)]
        XCTAssertEqual(LookAlikeBest.pick(shots)?.id, "edited")
        XCTAssertEqual(LookAlikeBest.pick(shots + [shot("favorite", sharp: 50, faces: 1, open: 0, favorite: true)])?.id, "favorite")
    }

    func testBeforeFacesAreReadTheSharpestStays() {
        let pick = LookAlikeBest.pick([shot("a", sharp: 300), shot("b", sharp: 900), shot("c", sharp: 200)])
        XCTAssertEqual(pick?.id, "b")
        XCTAssertEqual(pick?.reason, "the sharpest")
    }

    func testTheClearestFaceWinsWhenEveryoneHasEyesOpen() {
        let pick = LookAlikeBest.pick([shot("soft-face", sharp: 500, faces: 1, open: 1, quality: 0.3),
                                       shot("clear-face", sharp: 480, faces: 1, open: 1, quality: 0.9)])
        XCTAssertEqual(pick?.id, "clear-face")
        XCTAssertEqual(pick?.reason, "the clearest face")
    }

    func testAestheticsCountOnlyWhenEveryPhotoHasThem() {
        let scored = [shot("plain", sharp: 500, faces: 0, open: 0, aesthetics: -0.5),
                      shot("lovely", sharp: 480, faces: 0, open: 0, aesthetics: 0.8)]
        XCTAssertEqual(LookAlikeBest.pick(scored)?.id, "lovely")
        XCTAssertEqual(LookAlikeBest.pick(scored)?.reason, "the best looking")
        // iOS 17, or one photo not read yet: sharpness decides.
        let partial = [shot("plain", sharp: 500, faces: 0, open: 0),
                       shot("lovely", sharp: 480, faces: 0, open: 0, aesthetics: 0.8)]
        XCTAssertEqual(LookAlikeBest.pick(partial)?.id, "plain")
    }

    func testATieKeepsTheSameOneEveryTime() {
        XCTAssertEqual(LookAlikeBest.pick([shot("b", sharp: 500), shot("a", sharp: 500)])?.id, "a")
        XCTAssertNil(LookAlikeBest.pick([]))
    }

    // MARK: - Sets in the app

    private func photo(_ id: String, seconds: Double, favorite: Bool = false) -> AssetRecord {
        AssetRecord(id: id, filename: "\(id).heic", mediaType: PHAssetMediaType.image.rawValue, favorite: favorite,
                    createdAt: start.addingTimeInterval(seconds),
                    resources: [ResourceFingerprint(type: PHAssetResourceType.photo.rawValue, digest: id, bytes: 1_000)],
                    issue: nil, isScreenshot: false, albumIDs: [])
    }

    private func insight(_ id: String, sharp: Double, sameAs: String? = nil, faces: Int? = nil, open: Int? = nil) -> PhotoInsight {
        var value = PhotoInsight(id: id, sharpness: sharp, sameAs: sameAs)
        value.brightness = 120
        value.anyFace = (faces ?? 0) > 0
        value.faces = faces
        value.eyesOpen = open
        return value
    }

    func testASetIsEveryPhotoLinkedToItEvenWithOthersInBetween() {
        let photos = [photo("a", seconds: 0), photo("other", seconds: 1), photo("b", seconds: 2), photo("c", seconds: 3)]
        let insights = ["a": insight("a", sharp: 1), "other": insight("other", sharp: 1),
                        "b": insight("b", sharp: 1, sameAs: "a"), "c": insight("c", sharp: 1, sameAs: "a")]
        XCTAssertEqual(SmartGrouper.series(in: photos, insights: insights).map { $0.map(\.id) }, [["a", "b", "c"]])
    }

    func testLinksThatLoopStillMakeOneSet() {
        let photos = [photo("a", seconds: 0), photo("b", seconds: 1)]
        let insights = ["a": insight("a", sharp: 1, sameAs: "b"), "b": insight("b", sharp: 1, sameAs: "a")]
        XCTAssertEqual(SmartGrouper.series(in: photos, insights: insights).map { $0.map(\.id) }, [["a", "b"]])
    }

    func testTheKeptPhotoHasItsEyesOpenAndIsNeverOffered() {
        let photos = [photo("blink", seconds: 0), photo("smile", seconds: 4), photo("blur", seconds: 8)]
        let insights = ["blink": insight("blink", sharp: 900, faces: 1, open: 0),
                        "smile": insight("smile", sharp: 600, sameAs: "blink", faces: 1, open: 1),
                        "blur": insight("blur", sharp: 100, sameAs: "smile", faces: 1, open: 1)]
        let set = CleanupGrouper.keepSets(in: photos, insights: insights, facts: [:]).first
        XCTAssertEqual(set?.keep.id, "smile")
        XCTAssertEqual(set?.because, "eyes open")
        XCTAssertEqual(set?.protectedKeep, false)
        XCTAssertEqual(Set(set?.extras.map(\.id) ?? []), ["blink", "blur"])
    }

    func testAFavoriteInASetIsKeptAndProtected() {
        let photos = [photo("fav", seconds: 0, favorite: true), photo("b", seconds: 4)]
        let insights = ["fav": insight("fav", sharp: 10), "b": insight("b", sharp: 900, sameAs: "fav")]
        let set = CleanupGrouper.keepSets(in: photos, insights: insights, facts: [:]).first
        XCTAssertEqual(set?.keep.id, "fav")
        XCTAssertEqual(set?.protectedKeep, true)
        XCTAssertEqual(set?.extras.map(\.id), ["b"])
    }

    func testTheBestShotIsNeverOffered() {
        let photos = (0..<4).map { photo("s\($0)", seconds: Double($0)) }
        var insights: [String: PhotoInsight] = [:]
        for (index, record) in photos.enumerated() {
            insights[record.id] = insight(record.id, sharp: Double(100 * (index + 1)), sameAs: index == 0 ? nil : "s0")
        }
        let snapshot = ScanSnapshot(date: start, limitedAccess: false, includedCloudDownloads: false, assets: photos)
        let group = CleanupGrouper.groups(in: snapshot, insights: insights, facts: [:], now: start).first { $0.id == "look-alike" }
        XCTAssertEqual(group?.why, "Keeps the best shot")
        XCTAssertEqual(group?.tier, .safe)
        XCTAssertFalse(group?.items.contains { $0.id == "s3" } ?? true, "The best shot is never offered.")
    }

    func testOldSavedResultsWithoutBestShotDetailsStillLoad() throws {
        let saved = Data(#"{"id":"a","version":2,"labels":[],"sharpness":12,"closeFace":false,"sameAs":"b"}"#.utf8)
        let insight = try JSONDecoder().decode(PhotoInsight.self, from: saved)
        XCTAssertEqual(insight.sameAs, "b")
        XCTAssertNil(insight.faces)
        XCTAssertNil(insight.aesthetics)
    }
}
