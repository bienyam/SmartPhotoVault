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

    func testTheSplashIsShortAndUsesBundledStockPhotos() {
        XCTAssertLessThanOrEqual(LaunchSplash.seconds, 1.5, "About one second, never a wait.")
        XCTAssertFalse(Brand.stockPhotos.isEmpty)
        for name in Brand.stockPhotos { XCTAssertNotNil(UIImage(named: name), name) }
    }
}
