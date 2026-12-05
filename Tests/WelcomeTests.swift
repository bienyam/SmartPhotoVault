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
        XCTAssertEqual(TileSplash.holdUntil, 2625)
        XCTAssertEqual(TileSplash.snapAt, 3125)
        XCTAssertEqual(TileSplash.zoomAt, 4525)
        XCTAssertEqual(TileSplash(still: false).length, 5225)
        XCTAssertEqual(TileSplash.order.count, 14)
    }

    func testSplashStartsPlainAndEndsAsTheLogo() {
        let splash = TileSplash(still: false)
        for index in TileSplash.order.indices {
            XCTAssertEqual(splash.pose(index, at: 0).opacity, 0, accuracy: 0.001, "Plain tangerine first, like the launch screen.")
        }
        // After the snap every visible tile sits on the finished logo.
        let end = 3400.0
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
        XCTAssertEqual(splash.pose(big, at: 2625).turn, -45, accuracy: 0.01, "On its corner as it lands.")
        let corner = { (pose: TileSplash.Pose) -> CGPoint in
            // The bottom-left corner of the turned block.
            let q = TileSplash.order[big], half = Double(q.size * pose.scale) / 2, r = pose.turn * .pi / 180
            let cx = Double(q.x) + Double(pose.dx / TileSplash.unit), cy = Double(q.y) + Double(pose.dy / TileSplash.unit)
            return CGPoint(x: cx + (-half) * cos(r) - half * sin(r), y: cy + (-half) * sin(r) + half * cos(r))
        }
        let pivot = CGPoint(x: TileSplash.grid[0].x - 75, y: TileSplash.grid[0].y + 75)
        for ms in stride(from: 2625.0, through: 3125, by: 50) {
            let p = corner(splash.pose(big, at: ms))
            XCTAssertEqual(p.x, pivot.x, accuracy: 3, "The corner stays put while it tips (\(ms) ms).")
            XCTAssertEqual(p.y, pivot.y, accuracy: 3)
        }
    }

    func testTheLastBlockTipsAsSoonAsTheOthersSettle() {
        // v3: the last of the others lands at 1800 + 11·75 ms, the big block on its corner at the same moment,
        // and it is down half a second later.
        XCTAssertEqual(TileSplash.holdUntil, TileSplash.firstLanding + 11 * TileSplash.landingStep, accuracy: 0.001)
        XCTAssertEqual(TileSplash.snapAt - TileSplash.holdUntil, 500, accuracy: 0.001)
        let splash = TileSplash(still: false), big = TileSplash.bigIndex
        let before = splash.pose(big, at: TileSplash.holdUntil - 20).turn
        let at = splash.pose(big, at: TileSplash.holdUntil).turn
        let after = splash.pose(big, at: TileSplash.holdUntil + 20).turn
        XCTAssertGreaterThan(at, before, "Still turning as it lands.")
        XCTAssertGreaterThan(after, at, "No stop on the corner: it keeps turning.")
        XCTAssertEqual(after - at, at - before, accuracy: 0.08, "About the same speed either side of landing.")
    }

    func testTheGatherIsSmooth() {
        // v2 (2026-12-05): after the burst, no tile changes speed suddenly (sampled every 8 ms, like the mockup check).
        let splash = TileSplash(still: false), u = Double(TileSplash.unit)
        for index in TileSplash.order.indices where index != TileSplash.hiddenIndex {
            var previous: TileSplash.Pose?, velocity: (Double, Double, Double)?
            for ms in stride(from: 300.0, to: 3300, by: 8) {
                let pose = splash.pose(index, at: ms)
                if let p = previous {
                    let v = (Double(pose.dx - p.dx) / u, Double(pose.dy - p.dy) / u, (pose.turn - p.turn) * 0.3 / u)
                    if let w = velocity {
                        let jump = ((v.0 - w.0) * (v.0 - w.0) + (v.1 - w.1) * (v.1 - w.1) + (v.2 - w.2) * (v.2 - w.2)).squareRoot() * u
                        XCTAssertLessThan(jump, 0.6, "Tile \(index) jerks at \(ms) ms")
                    }
                    velocity = v
                }
                previous = pose
            }
        }
    }

    func testSplashFadesAtTheEnd() {
        let splash = TileSplash(still: false)
        XCTAssertEqual(splash.splashOpacity(at: 4900), 1, accuracy: 0.001)
        XCTAssertEqual(splash.splashOpacity(at: 5225), 0, accuracy: 0.001)
        XCTAssertEqual(splash.markScale(at: 5100), 34, accuracy: 0.01)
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
