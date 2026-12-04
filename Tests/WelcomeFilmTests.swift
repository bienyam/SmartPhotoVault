import XCTest
@testable import SmartPhotoVault

/// The welcome film is Ben's approved, locked mockup (mockups/approved/welcome-film-2026-12-04.html).
/// The app's copy may only differ in its frame (Scripts/make_welcome_film.py): no notes, no drawn phone,
/// "Get started" tells the app. Everything inside the screen and the whole script must be unchanged.
final class WelcomeFilmTests: XCTestCase {
    private var approvedURL: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("mockups/approved/welcome-film-2026-12-04.html")
    }

    private func bundled() throws -> String {
        let url = try XCTUnwrap(WelcomeFilmView.url, "The film ships in the app.")
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func section(_ html: String, from start: String, to end: String) throws -> String {
        let a = try XCTUnwrap(html.range(of: start), start)
        let b = try XCTUnwrap(html.range(of: end, range: a.upperBound..<html.endIndex), end)
        return String(html[a.lowerBound..<b.upperBound])
    }

    func testTheFilmIsTheApprovedOne() throws {
        let app = try bundled()
        var approved = try String(contentsOf: approvedURL, encoding: .utf8)
        approved = approved
            .replacingOccurrences(of: "  <div class=\"island\"></div>\n", with: "")
            .replacingOccurrences(of: "  <div class=\"status\"><span>9:41</span><span>&#9679;&#9679;&#9679; &#9646;</span></div>\n", with: "")
            .replacingOccurrences(of: "alert('Opens Free up. The scan has been running all along; Free up shows where it is.')",
                                  with: "window.webkit.messageHandlers.film.postMessage('start')")
        // Scenes, words, pictures and timings: the screen and the script, character for character.
        let screen = "<div class=\"phone\">", script = "</script>"
        XCTAssertEqual(try section(app, from: screen, to: script), try section(approved, from: screen, to: script))
        // The approved styles all stay; the app only adds its frame after them.
        let styles = try section(approved, from: "<style>", to: "  .go{")
        XCTAssertTrue(app.contains(styles))
    }

    func testTheFilmLoadsNothingFromTheNetwork() throws {
        let app = try bundled()
        XCTAssertFalse(app.contains("http://"))
        XCTAssertFalse(app.contains("https://"))
        XCTAssertTrue(app.contains("messageHandlers.film.postMessage('start')"), "Get started opens Free up.")
        XCTAssertFalse(app.contains("alert("))
    }

    func testTheFilmHasItsSixScenesAndTheEnding() throws {
        let app = try bundled()
        XCTAssertTrue(app.contains("const scenes = [s0, s1, s2, s3, sM, s4];"))
        for words in ["Your iPhone is full.", "Move it out.", "Get it back", "small on your phone.",
                      "in their place.", "We tidy. <b>You decide.</b>", "Get started", "Demo photos. Nothing on your iPhone changes."] {
            XCTAssertTrue(app.contains(words), words)
        }
    }
}
