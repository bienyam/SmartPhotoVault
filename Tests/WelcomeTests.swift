import XCTest
import UIKit
@testable import SmartPhotoVault

/// The launch splash and the welcome (approved mockups, 2026-12-04).
final class WelcomeTests: XCTestCase {
    func testLaunchScreenIsPlainTangerine() throws {
        // The approved splash (2026-12-04): the tiles fly in from a plain tangerine first frame.
        let launch = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "UILaunchScreen") as? [String: Any])
        XCTAssertNil(launch["UIImageName"])
        XCTAssertEqual(launch["UIColorName"] as? String, "LaunchBackground")
        XCTAssertNotNil(UIColor(named: "LaunchBackground"))
        XCTAssertNotNil(UIImage(named: Brand.markImage))
    }

    func testTheWelcomeKeepsItsWords() {
        XCTAssertEqual(WelcomeStoryView.headline, "Find the clutter you didn't know you were keeping")
        // Nothing is removed during the welcome, so it never claims space was freed.
        XCTAssertFalse((WelcomeStoryView.headline + WelcomeStoryView.lead).lowercased().contains("freed"))
    }

    func testSplashTimingsMatchTheApprovedMockup() {
        XCTAssertEqual(TileSplash.holdUntil, 2650)
        XCTAssertEqual(TileSplash.snapAt, 4150)
        XCTAssertEqual(TileSplash.zoomAt, 5550)
        XCTAssertEqual(TileSplash(still: false).length, 6250)
        XCTAssertEqual(TileSplash.order.count, 14)
    }

    func testSplashStartsPlainAndEndsAsTheLogo() {
        let splash = TileSplash(still: false)
        for index in TileSplash.order.indices {
            XCTAssertEqual(splash.pose(index, at: 0).opacity, 0, accuracy: 0.001, "Plain tangerine first, like the launch screen.")
        }
        // After the snap every visible tile sits on the finished logo.
        let end = 4500.0
        let u = TileSplash.unit
        for index in TileSplash.order.indices where index != TileSplash.hiddenIndex {
            let q = TileSplash.order[index], pose = splash.pose(index, at: end)
            let x = q.x + pose.dx / u, y = q.y + pose.dy / u, size = q.size * pose.scale
            XCTAssertTrue(TileSplash.finishedMark.contains { abs($0.x - x) < 0.5 && abs($0.y - y) < 0.5 && abs($0.size - size) < 0.5 && abs($0.turn - pose.turn) < 0.01 },
                          "Tile \(index) lands on the logo")
            XCTAssertEqual(pose.opacity, 1, accuracy: 0.001)
        }
    }

    func testTheLastBlockStandsOnItsCornerThenTipsInPlace() {
        let splash = TileSplash(still: false)
        let big = TileSplash.bigIndex
        XCTAssertEqual(splash.pose(big, at: 2640).turn, -45, accuracy: 0.001, "Standing on its corner before the fall.")
        let corner = { (pose: TileSplash.Pose) -> CGPoint in
            // The bottom-left corner of the turned block.
            let q = TileSplash.order[big], half = Double(q.size * pose.scale) / 2, r = pose.turn * .pi / 180
            let cx = Double(q.x) + Double(pose.dx / TileSplash.unit), cy = Double(q.y) + Double(pose.dy / TileSplash.unit)
            return CGPoint(x: cx + (-half) * cos(r) - half * sin(r), y: cy + (-half) * sin(r) + half * cos(r))
        }
        let pivot = CGPoint(x: TileSplash.grid[0].x - 75, y: TileSplash.grid[0].y + 75)
        for ms in stride(from: 2650.0, through: 4150, by: 150) {
            let p = corner(splash.pose(big, at: ms))
            XCTAssertEqual(p.x, pivot.x, accuracy: 3, "The corner stays put while it tips (\(ms) ms).")
            XCTAssertEqual(p.y, pivot.y, accuracy: 3)
        }
    }

    func testTheLastBlockTipsAsSoonAsTheOthersSettle() {
        // The last of the others lands at (560 + 11·55 + 420)·1.6 ms, the big block at (560 + 12·55 + 420)·1.6.
        XCTAssertEqual(TileSplash.holdUntil, (560 + 12 * 55 + 420) * TileSplash.k, accuracy: 30, "No pause.")
        XCTAssertGreaterThanOrEqual(TileSplash.holdUntil, (560 + 12 * 55 + 420) * TileSplash.k)
    }

    func testSplashFadesAtTheEnd() {
        let splash = TileSplash(still: false)
        XCTAssertEqual(splash.splashOpacity(at: 5950), 1, accuracy: 0.001)
        XCTAssertEqual(splash.splashOpacity(at: 6250), 0, accuracy: 0.001)
        XCTAssertEqual(splash.markScale(at: 6150), 34, accuracy: 0.01)
    }

    func testEasesNeverOvershoot() {
        // Both eases are lopsided on purpose (they arrive early), so only check: 0 to 1, never back.
        for ease in [Ease.out, Ease.calm] {
            XCTAssertEqual(ease(0), 0, accuracy: 0.0001)
            XCTAssertEqual(ease(1), 1, accuracy: 0.0001)
            var previous = 0.0
            for step in 0...100 {
                let value = ease(Double(step) / 100)
                XCTAssertGreaterThanOrEqual(value, 0)
                XCTAssertLessThanOrEqual(value, 1.0001)
                XCTAssertGreaterThanOrEqual(value, previous - 0.0001, "Never moves backwards, so nothing bounces.")
                previous = value
            }
        }
    }
}
