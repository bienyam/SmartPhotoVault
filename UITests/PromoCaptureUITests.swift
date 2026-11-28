import XCTest

/// Round 2 promo footage: the real app on a real (seeded) simulator library, driven slowly enough to
/// film. Run only by `.github/workflows/promo-capture.yml`, which records the screen around each
/// scene. Not part of the regular test runs: every test skips unless PROMO_CAPTURE is set.
/// Scenes are lenient on purpose: a missing row is logged and the scene goes on, so one gap
/// doesn't lose the whole recording.
final class PromoCaptureUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = true
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PROMO_CAPTURE"] == "1"
                          || ProcessInfo.processInfo.environment["TEST_RUNNER_PROMO_CAPTURE"] == "1",
                          "Promo capture runs only from the capture workflow.")
    }

    // MARK: Prepare (not filmed): first scan and on-device recognition of the seeded library.

    func test00Prepare() {
        app = XCUIApplication()
        app.resetAuthorizationStatus(for: .photos)
        app.launchArguments += ["--skip-welcome", "--pro"]
        app.launch()
        let start = app.buttons["free-up-space"]
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        start.tap()
        // Springboard hosts the Photos dialog through iOS 26; newer runtimes may host it in the app.
        var alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if !alert.waitForExistence(timeout: 10) { alert = app.alerts.firstMatch; _ = alert.waitForExistence(timeout: 5) }
        keep("prepare-photos-dialog")
        for label in ["Allow Full Access", "Allow Access to All Photos"] where alert.buttons[label].exists {
            alert.buttons[label].tap()
            break
        }
        XCTAssertTrue(app.buttons["check-again"].waitForExistence(timeout: 300), "The check should finish.")
        keep("prepare-free-up")
        // Recognition runs while TidyAway is open; the Archive tab shows its progress.
        openTab("Archive")
        let reading = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Looking at what's in your photos")).firstMatch
        let deadline = Date().addingTimeInterval(1800)
        sleep(10)
        while reading.exists && Date() < deadline { sleep(10) }
        note("Recognition finished: \(!reading.exists)")
        sleep(10)
        keep("prepare-archive")
        tapIfPresent("section-topics")
        sleep(5)
        keep("prepare-topics")
        app.terminate()
    }

    // MARK: Posts 1–3: your own storage.

    func test01Places() {
        launch(pro: false)
        waitForResults()
        pause(2)
        openTab("More")
        pause(1.5)
        tapIfPresent("more-places", scroll: true)
        pause(3)
        app.swipeUp(velocity: .slow)
        pause(3)
        app.swipeDown(velocity: .slow)
        pause(2)
    }

    // MARK: Post 4: calendar check-ins (Pro).

    func test04Calendar() {
        launch(pro: true)
        waitForResults()
        openTab("More")
        pause(1.5)
        tapIfPresent("more-checkins", scroll: true)
        pause(2)
        let calendar = app.switches["checkins-calendar"]
        reveal(calendar)
        pause(1)
        if calendar.exists, (calendar.value as? String) != "1" { flip(calendar) }
        allowSystemAlert()
        pause(4)
    }

    // MARK: Post 5: the reminder shots (Pro): receipts, parking.

    func test05Reminders() {
        launch(pro: true)
        waitForResults()
        openTab("Archive")
        pause(2)
        tapIfPresent("section-topics")
        pause(2.5)
        for topic in ["group-topic-papers", "group-topic-parking", "group-topic-whiteboards"] {
            let row = app.buttons[topic]
            guard row.waitForExistence(timeout: 20) else { note("missing \(topic)"); continue }
            reveal(row)
            pause(1)
            row.tap()
            pause(3.5)
            back()
            pause(1.5)
        }
    }

    // MARK: Posts 6–7: look-alikes, accidental, dark, blurry (Pro).

    func test06LookAlikes() {
        launch(pro: true)
        waitForResults()
        pause(2)
        openSmartRow("smart-look-alike")
        pause(5)
        back()
        pause(1)
    }

    func test07Accidental() {
        launch(pro: true)
        waitForResults()
        pause(2)
        for id in ["smart-accidental", "smart-dark", "smart-blurry"] {
            openSmartRow(id)
            pause(3.5)
            back()
            pause(1.5)
        }
    }

    // MARK: Post 12: you sign off, then iOS asks too.

    func test12SignOff() {
        launch(pro: false)
        waitForResults()
        pause(2)
        let duplicates = app.buttons["row-duplicates"]
        reveal(duplicates)
        guard duplicates.exists else { note("no duplicates row"); return }
        duplicates.tap()
        pause(2)
        tapIfPresent("select-all")
        pause(1.5)
        tapIfPresent("signoff")
        pause(1.5)
        tapIfPresent("delete-selected")
        // Apple's own confirmation. Film it, then cancel: nothing is deleted.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        var alert = springboard.alerts.firstMatch
        if !alert.waitForExistence(timeout: 8) { alert = app.alerts.firstMatch }
        pause(4)
        for label in ["Don’t Allow", "Don't Allow", "Cancel"] where alert.buttons[label].exists {
            alert.buttons[label].tap()
            break
        }
        pause(2)
    }

    // MARK: Post 8, part 1: switch the long-video alert on (before the pocket video exists).

    func test08aLongVideoOn() {
        launch(pro: false)
        waitForResults()
        openTab("More")
        pause(1.5)
        tapIfPresent("more-checkins", scroll: true)
        pause(2)
        let toggle = app.switches["checkins-longvideo"]
        reveal(toggle)
        pause(1)
        if toggle.exists, (toggle.value as? String) != "1" { flip(toggle) }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let prompt = springboard.alerts.firstMatch
        if prompt.waitForExistence(timeout: 12) {
            keep("notifications-prompt")
            pause(1.5)
            for label in ["Allow", "Allow Notifications"] where prompt.buttons[label].exists {
                prompt.buttons[label].tap()
                break
            }
        } else {
            note("no notification prompt")
        }
        pause(3)
        keep("long-video-switch-on: \((toggle.value as? String) ?? "?")")
        pause(2)
        app.terminate()
    }

    // MARK: Post 8, part 2: the pocket video is in; TidyAway's check tells you.

    func test08bLongVideoAlert() {
        launch(pro: false)
        // The check runs as the app opens; the notification shows as a banner.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let banner = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Long video")).firstMatch
        let seen = banner.waitForExistence(timeout: 45)
        note("banner seen: \(seen)")
        keep("alert-banner")
        pause(4)
        // Then the same notification in Notification Center, as someone would find it later.
        let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.005))
        top.press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7)))
        pause(4)
        keep("notification-center")
        pause(3)
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.99))
            .press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        pause(2)
        waitForResults()
        let videos = app.buttons["row-videos"]
        reveal(videos)
        if videos.exists { videos.tap() }
        pause(5)
    }

    // MARK: Helpers

    private func launch(pro: Bool) {
        app = XCUIApplication()
        app.launchArguments += ["--skip-welcome"]
        if pro { app.launchArguments += ["--pro"] }
        app.launch()
        addUIInterruptionMonitor(withDescription: "system") { alert in
            for label in ["Allow", "Allow Full Access", "Allow Access to All Photos", "Allow Full Access to Events"]
            where alert.buttons[label].exists {
                alert.buttons[label].tap()
                return true
            }
            return false
        }
    }

    private func startOrRefreshScan(timeout: TimeInterval) {
        let again = app.buttons["check-again"], start = app.buttons["free-up-space"]
        _ = again.waitForExistence(timeout: 20) || start.waitForExistence(timeout: 5)
        if again.exists { again.tap() } else if start.exists { start.tap() }
        allowSystemAlert()
        XCTAssertTrue(app.buttons["check-again"].waitForExistence(timeout: timeout), "The check should finish.")
    }

    private func waitForResults() {
        if !app.buttons["check-again"].waitForExistence(timeout: 30) {
            startOrRefreshScan(timeout: 300)
        }
    }

    private func openSmartRow(_ id: String) {
        tapIfPresent("freeup-smart")
        pause(1)
        let row = app.buttons[id]
        guard row.waitForExistence(timeout: 20) else { note("missing \(id)"); return }
        reveal(row)
        pause(1)
        row.tap()
    }

    private func allowSystemAlert() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for alert in [springboard.alerts.firstMatch, app.alerts.firstMatch] where alert.waitForExistence(timeout: 4) {
            pause(1.5)
            for label in ["Allow", "Allow Full Access", "Allow Access to All Photos", "Allow Full Access to Events", "OK"]
            where alert.buttons[label].exists {
                alert.buttons[label].tap()
                return
            }
        }
    }

    private func tapIfPresent(_ id: String, scroll: Bool = false) {
        let element = app.buttons[id].exists ? app.buttons[id] : app.descendants(matching: .any)[id]
        guard element.waitForExistence(timeout: 10) else { note("missing \(id)"); return }
        if scroll { reveal(element) }
        element.tap()
    }

    /// Scrolls slowly until the element is on screen and clear of the floating bottom button.
    private func reveal(_ element: XCUIElement) {
        for _ in 0..<14 {
            let bar = app.buttons["review-next"]
            let clear = !bar.exists || (element.exists && element.frame.maxY < bar.frame.minY - 8)
            if element.exists && element.isHittable && clear { return }
            let list = app.collectionViews.firstMatch
            if list.exists { list.swipeUp(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
        }
    }

    /// Taps the switch itself: a tap in the middle of a List row lands on its label and does nothing.
    private func flip(_ toggle: XCUIElement) {
        let inner = toggle.switches.firstMatch
        if inner.exists && inner != toggle { inner.tap() } else {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        }
        pause(1)
        if (toggle.value as? String) != "1" { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap() }
    }

    private func back() {
        let button = app.navigationBars.buttons.element(boundBy: 0)
        if button.exists { button.tap() }
    }

    private func openTab(_ name: String) {
        let bar = app.tabBars.buttons[name]
        if bar.waitForExistence(timeout: 5) { bar.tap() } else { app.buttons[name].firstMatch.tap() }
    }

    private func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    private func note(_ text: String) {
        let attachment = XCTAttachment(string: text)
        attachment.name = "note: \(text)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func keep(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
