import XCTest
import Photos
@testable import SmartPhotoVault

/// Protected photos sit beside favorites everywhere TidyAway suggests or performs a removal (spec 5.1).
final class ProtectionTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func tearDown() {
        Protection.replace(with: [])
        super.tearDown()
    }

    private func photo(_ id: String, secondsAgo: Double = 400 * 86_400, screenshot: Bool = false, digest: String? = nil) -> AssetRecord {
        AssetRecord(id: id, filename: "\(id).heic", mediaType: PHAssetMediaType.image.rawValue, favorite: false,
                    createdAt: now.addingTimeInterval(-secondsAgo),
                    resources: [ResourceFingerprint(type: PHAssetResourceType.photo.rawValue, digest: digest ?? id, bytes: 1_000)],
                    issue: nil, isScreenshot: screenshot, albumIDs: [])
    }

    private func video(_ id: String, bytes: Int64, yearsAgo: Double = 3) -> AssetRecord {
        AssetRecord(id: id, filename: "\(id).mov", mediaType: PHAssetMediaType.video.rawValue, favorite: false,
                    createdAt: now.addingTimeInterval(-yearsAgo * 365 * 86_400),
                    resources: [ResourceFingerprint(type: PHAssetResourceType.video.rawValue, digest: id, bytes: bytes)],
                    issue: nil, albumIDs: [])
    }

    private func insight(_ id: String, sharp: Double = 500, light: Double = 120, labels: [String] = [], sameAs: String? = nil) -> PhotoInsight {
        var value = PhotoInsight(id: id)
        value.sharpness = sharp
        value.brightness = light
        value.labels = labels
        value.sameAs = sameAs
        value.anyFace = false
        return value
    }

    /// A library where every kind of removal list has something in it.
    private func library() -> (ScanSnapshot, [String: PhotoInsight]) {
        var assets: [AssetRecord] = []
        var insights: [String: PhotoInsight] = [:]
        for i in 0..<4 {
            assets += [photo("blur\(i)"), photo("dark\(i)"), photo("acc\(i)")]
            insights["blur\(i)"] = insight("blur\(i)", sharp: 10, light: 120, labels: ["beach"])
            insights["dark\(i)"] = insight("dark\(i)", sharp: 5, light: 5)
            insights["acc\(i)"] = insight("acc\(i)", sharp: 60, light: 25)
        }
        for i in 0..<4 {
            let id = "look\(i)"
            assets.append(photo(id, secondsAgo: 30 - Double(i)))
            insights[id] = insight(id, sharp: 300 + Double(i), sameAs: i == 0 ? nil : "look\(i - 1)")
        }
        assets += (0..<4).map { photo("shot\($0)", screenshot: true) }
        assets += [photo("dup-a", digest: "same"), photo("dup-b", digest: "same")]
        assets += (0..<6).map { video("vid\($0)", bytes: 600_000_000) }
        return (ScanSnapshot(date: now, limitedAccess: false, includedCloudDownloads: false, assets: assets), insights)
    }

    private func everythingOffered(_ snapshot: ScanSnapshot, _ insights: [String: PhotoInsight]) -> Set<String> {
        var offered = Set<String>()
        for group in CleanupGrouper.groups(in: snapshot, insights: insights, facts: [:], now: now) {
            offered.formUnion(group.items.map(\.id))
        }
        offered.formUnion(CleanupGrouper.keepSets(in: snapshot.assets, insights: insights, facts: [:]).flatMap(\.extras).map(\.id))
        for group in snapshot.groups {
            offered.formUnion(DuplicateRemovalPlan(group: group)?.removeIDs ?? [])
        }
        let leaving: Set<SmartGroup.Kind> = [.largeVideos, .oldVideos, .sameShots, .topic, .videos]
        for group in SmartGrouper.groups(in: snapshot, insights: insights, facts: [:], now: now) where leaving.contains(group.kind) {
            offered.formUnion(group.records.map(\.id))
        }
        offered.formUnion(SmartGrouper.extras(in: snapshot.assets, insights: insights, facts: [:]).map(\.id))
        for record in snapshot.assets where SmartGrouper.score(record, insight: insights[record.id], facts: nil, extra: false, now: now) != nil {
            offered.insert(record.id)
        }
        return offered
    }

    func testProtectedPhotosAreNeverOfferedAnywhere() {
        let (snapshot, insights) = library()
        XCTAssertFalse(everythingOffered(snapshot, insights).isEmpty, "Unprotected, this library has plenty to offer.")

        Protection.replace(with: Set(snapshot.assets.map(\.id)))
        XCTAssertEqual(everythingOffered(snapshot, insights), [])
    }

    func testOnlyTheProtectedPhotoIsHeldBack() {
        let (snapshot, insights) = library()
        let before = everythingOffered(snapshot, insights)
        XCTAssertTrue(before.contains("blur0"))
        Protection.replace(with: ["blur0"])
        XCTAssertEqual(everythingOffered(snapshot, insights), before.subtracting(["blur0"]))
    }

    func testAProtectedDuplicateIsTheCopyKept() throws {
        let a = photo("a", digest: "same"), b = photo("b", digest: "same")
        Protection.replace(with: ["b"])
        let snapshot = ScanSnapshot(date: now, limitedAccess: false, includedCloudDownloads: false, assets: [a, b])
        let group = try XCTUnwrap(snapshot.groups.first)
        XCTAssertEqual(group.assets.first?.id, "b")
        XCTAssertEqual(DuplicateRemovalPlan(group: group)?.removeIDs, ["a"])
    }

    func testAProtectedPhotoIsTheOneKeptInALookAlikeSet() {
        let a = photo("a", secondsAgo: 30), b = photo("b", secondsAgo: 29), c = photo("c", secondsAgo: 28)
        let insights = ["a": insight("a", sharp: 900), "b": insight("b", sharp: 100, sameAs: "a"), "c": insight("c", sameAs: "b")]
        Protection.replace(with: ["b"])
        let sets = CleanupGrouper.keepSets(in: [a, b, c], insights: insights, facts: [:])
        XCTAssertEqual(sets.first?.keep.id, "b")
        XCTAssertEqual(sets.first?.because, Protection.reason)
        XCTAssertFalse(sets.flatMap(\.extras).contains { $0.id == "b" })
    }

    func testFavoritesStillComeFirstAndNothingChangesWithNoProtection() {
        XCTAssertTrue(Protection.photoIDs.isEmpty)
        let favorite = AssetRecord(id: "f", filename: "f.heic", mediaType: PHAssetMediaType.image.rawValue, favorite: true,
                                   createdAt: now, resources: [], issue: nil)
        XCTAssertTrue(favorite.keptForGood)
        XCTAssertFalse(photo("plain").keptForGood)
    }

    func testProtectedSetComesFromTheMemoriesDatabase() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ProtectionTests-\(UUID().uuidString).sqlite")
        defer { try? MemoryStore.erase(at: url) }
        let store = try MemoryStore(url: url)
        let items = try store.items(forPhotos: [(photoID: "p1", taken: nil, media: 1), (photoID: "p2", taken: nil, media: 1)])
        try store.setProtected(itemID: try XCTUnwrap(items["p1"]).id, true, by: "best-2026")
        try Protection.reload(from: store)
        XCTAssertEqual(Protection.photoIDs, ["p1"])

        try store.photosLeft(["p1"])
        try Protection.reload(from: store)
        XCTAssertEqual(Protection.photoIDs, [], "Only photos on the phone are in the set; the item keeps its flag.")
        XCTAssertEqual(try store.item(id: try XCTUnwrap(items["p1"]).id)?.isProtected, true)
    }
}
