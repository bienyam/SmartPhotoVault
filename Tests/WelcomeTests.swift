import XCTest
import UIKit
@testable import SmartPhotoVault

/// Dev round items 2 and 3: the branded launch screen and the four-slide welcome.
final class WelcomeTests: XCTestCase {
    func testLaunchScreenIsBrandedNotBlank() throws {
        let launch = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "UILaunchScreen") as? [String: Any])
        XCTAssertEqual(launch["UIImageName"] as? String, Brand.launchMarkImage)
        XCTAssertEqual(launch["UIColorName"] as? String, "LaunchBackground")
        let mark = try XCTUnwrap(UIImage(named: Brand.launchMarkImage))
        XCTAssertEqual(mark.size.width, Brand.launchMarkSize, accuracy: 0.5, "The splash starts from the launch screen's picture.")
        XCTAssertNotNil(UIColor(named: "LaunchBackground"))
        XCTAssertNotNil(UIImage(named: Brand.markImage))
    }

    func testFourSlidesEachWithWords() {
        XCTAssertEqual(WelcomeStoryView.words.count, WelcomeStoryView.lastSlide + 1)
        XCTAssertEqual(WelcomeStoryView.words.first?.headline, "Find the clutter you didn't know you were keeping")
        for words in WelcomeStoryView.words {
            XCTAssertFalse(words.headline.isEmpty)
            XCTAssertFalse(words.lead.isEmpty)
            // Nothing is removed during the welcome, so it never claims space was freed.
            XCTAssertFalse((words.headline + words.lead).lowercased().contains("freed"))
        }
    }

    func testOpenerTimings() {
        XCTAssertEqual(Opener.length(full: true), 7.0, accuracy: 0.01)
        XCTAssertEqual(Opener.length(full: false), 1.05, accuracy: 0.01)
        XCTAssertEqual(Opener.fadeStart(full: true), 6.3, accuracy: 0.01)
        XCTAssertEqual(Opener.fadeStart(full: false), 0.6, accuracy: 0.01)
    }

    func testOpenerUsesThirteenBundledStockPhotos() {
        XCTAssertEqual(Opener.photos.count, 13)
        XCTAssertEqual(Opener.targets.count, 13, "One photo per square: four loose squares and the full grid.")
        for name in Opener.photos { XCTAssertNotNil(UIImage(named: name), name) }
    }

    func testTheBiggestLooseSquareMovesIntoTheCorner() {
        let big = Opener.loose[0]
        XCTAssertFalse(Opener.targets.contains { $0.x == big.x && $0.y == big.y }, "No photo lands on it.")
        XCTAssertFalse(Opener.finishedMark.contains { $0.x == big.x && $0.y == big.y }, "It is gone from the end.")
        XCTAssertEqual(Opener.finishedMark.count, 13, "Full grid plus four loose squares.")
        XCTAssertEqual(Opener.flatMark.count, 13, "The launch mark: eight grid cells plus five loose squares.")
    }

    func testTheOpenerStartsAsTheLaunchMarkAndEndsFaded() {
        let opener = Opener(full: true, screen: CGSize(width: 390, height: 844))
        XCTAssertEqual(opener.ghostOpacity(at: 0.3), 1, accuracy: 0.001, "Unchanged until 0.6 s: no jump from LaunchMark.")
        XCTAssertEqual(opener.ghostOpacity(at: 1.6), 0.18, accuracy: 0.01)
        XCTAssertEqual(opener.splashOpacity(at: 6.0), 1, accuracy: 0.001)
        XCTAssertEqual(opener.splashOpacity(at: 7.0), 0, accuracy: 0.001)
        XCTAssertEqual(opener.photoState(0, at: 0.5).opacity, 0, accuracy: 0.001, "No photo before 0.6 s.")
        let landed = opener.photoState(12, at: 4.5)
        XCTAssertEqual(landed.turn, Opener.targets[12].turn, accuracy: 0.001, "Straightened onto its square.")
        let quick = Opener(full: false, screen: CGSize(width: 390, height: 844))
        XCTAssertEqual(quick.splashOpacity(at: 0.5), 1, accuracy: 0.001)
        XCTAssertEqual(quick.splashOpacity(at: 1.05), 0, accuracy: 0.001)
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

    func testFullOpenerPlaysOncePerVersion() {
        XCTAssertTrue(LaunchOpener.playsFull(played: "", reduceMotion: false), "First launch.")
        XCTAssertTrue(LaunchOpener.playsFull(played: "0.9", reduceMotion: false), "First launch after an update.")
        XCTAssertFalse(LaunchOpener.playsFull(played: LaunchOpener.version, reduceMotion: false))
        XCTAssertFalse(LaunchOpener.playsFull(played: "", reduceMotion: true), "Reduce Motion: nothing moves.")
    }
}
