import Photos
import XCTest

/// A flag set from a PhotoKit callback and polled by the test.
final class PromoBox: @unchecked Sendable {
    var done = false
    var value = -1
}

/// December 2026 promo footage (P1, P2, P3, H2): the real 1.0.1 app on a seeded simulator library,
/// driven slowly enough to film. Run only by `.github/workflows/promo-capture.yml`, which records the
/// screen around each scene. Not part of the regular test runs: every test skips unless
/// TEST_RUNNER_PROMO_CAPTURE is set. Scenes are lenient on purpose: a missing element is noted and
/// the scene goes on, so one gap doesn't lose the whole recording.
///
/// Every beat writes a "MARK <unix time> <label>" line (stdout and an attachment), so the editor can
/// find it in the clip: the workflow logs when each recording started.
final class PromoCaptureUITests: XCTestCase {
    private var app: XCUIApplication!
    private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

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
        if start.waitForExistence(timeout: 20) { start.tap() }
        var alert = springboard.alerts.firstMatch
        if !alert.waitForExistence(timeout: 10) { alert = app.alerts.firstMatch; _ = alert.waitForExistence(timeout: 5) }
        keep("prepare-photos-dialog")
        for label in ["Allow Full Access", "Allow Access to All Photos"] where alert.buttons[label].exists {
            alert.buttons[label].tap()
            break
        }
        XCTAssertTrue(app.buttons["check-again"].waitForExistence(timeout: 600), "The check should finish.")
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
        openTab("Free up")
        pause(3)
        tapIfPresent("freeup-smart")
        pause(3)
        keep("prepare-smart-picks")
        app.terminate()
    }

    // MARK: P3 slide 2: the Free up tab mid-scan (Free).

    func testP3Scan() {
        launch(pro: false)
        waitForResults()
        pause(2)
        mark("p3-before-scan")
        let again = app.buttons["check-again"]
        reveal(again)
        if again.exists { again.tap() } else { note("missing check-again") }
        // Back to the top, where the scanning card is.
        app.swipeDown(velocity: .fast)
        mark("p3-scan-started")
        for index in 0..<12 {
            pause(0.6)
            if app.staticTexts["Looking through your photos"].exists { keep("p3-scan-\(index)") }
        }
        _ = app.buttons["check-again"].waitForExistence(timeout: 600)
        mark("p3-scan-done")
        pause(2)
    }

    // MARK: P1: Free up shows what's using the space; Large videos, a few picked, sign-off, Apple's confirm (cancelled).

    func testP1FreeUpLargeVideos() {
        launch(pro: false)
        waitForResults()
        mark("p1-free-up-top")
        pause(3)
        let videos = app.buttons["row-videos"]
        // Slow scroll down to the groups and their sizes.
        let duplicates = app.buttons["row-duplicates"]
        reveal(duplicates)
        pause(1)
        reveal(videos)
        mark("p1-rows-visible")
        keep("p1-free-up-rows")
        pause(4)
        guard videos.exists else { note("no large videos row"); return }
        mark("p1-tap-large-videos")
        videos.tap()
        pause(2.5)
        keep("p1-large-videos-list")
        for (index, item) in selectable().prefix(3).enumerated() {
            mark("p1-select-\(index)")
            item.tap()
            pause(1)
        }
        pause(1)
        mark("p1-signoff")
        tapIfPresent("signoff")
        pause(1.5)
        keep("p1-signoff-ticked")
        mark("p1-delete")
        tapIfPresent("delete-selected")
        holdAndCancelAppleDelete("p1")
        pause(2)
    }

    // MARK: P3 slide 3: the free Duplicates list, sign-off ticked, Apple's confirm (cancelled).

    func testP3DuplicatesSignOff() {
        launch(pro: false)
        waitForResults()
        pause(2)
        let duplicates = app.buttons["row-duplicates"]
        reveal(duplicates)
        guard duplicates.exists else { note("no duplicates row"); return }
        mark("p3-tap-duplicates")
        duplicates.tap()
        pause(2)
        keep("p3-duplicates-list")
        mark("p3-select-all")
        tapIfPresent("select-all")
        pause(1.5)
        mark("p3-signoff")
        tapIfPresent("signoff")
        pause(1.5)
        mark("p3-delete")
        tapIfPresent("delete-selected")
        holdAndCancelAppleDelete("p3")
        pause(2)
    }

    // MARK: P2 reference: More > Archive places.

    func testP2Places() {
        launch(pro: false)
        waitForResults()
        pause(1.5)
        openTab("More")
        pause(1.5)
        tapIfPresent("more-places", scroll: true)
        mark("p2-places")
        pause(3)
        keep("p2-places")
        app.swipeUp(velocity: .slow)
        pause(3)
        keep("p2-places-lower")
        app.swipeDown(velocity: .slow)
        pause(2)
    }

    // MARK: P2: older photos to a Files folder, copies checked, then Get back and one put back.

    func testP2aArchive() {
        launch(pro: false)
        waitForResults()
        pause(1.5)
        openTab("Archive")
        pause(2)
        tapIfPresent("archive-move-out")
        pause(1)
        // Unfilmed part of the take: choose the older photos with Filter (free).
        mark("p2-filter")
        tapIfPresent("archive-filter", scroll: true)
        pause(2)
        keep("p2-filter")
        let show = app.buttons["Show matching photos"]
        if show.waitForExistence(timeout: 8) { show.tap() } else { note("missing Show matching photos") }
        pause(3)
        let addAll = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Add all")).firstMatch
        if addAll.waitForExistence(timeout: 20) { reveal(addAll); addAll.tap() } else { note("missing Add all") }
        pause(1.5)
        keep("p2-filter-added")
        tapIfPresent("archive-next")
        pause(2.5)
        // The destination picker, as people see it.
        mark("p2-copy-screen")
        keep("p2-copy-screen")
        let files = app.buttons["Other Files location"]
        reveal(files)
        pause(1)
        mark("p2-destinations")
        keep("p2-destinations")
        pause(2.5)
        guard files.exists else { note("no Other Files location tile"); return }
        mark("p2-tap-files")
        files.tap()
        pause(2.5)
        keep("p2-tile-selected")
        let choose = app.buttons["Choose archive folder in Files"]
        reveal(choose)
        if choose.exists { choose.tap() } else { note("missing Choose archive folder in Files") }
        let picked = pickFilesFolder("TidyAway Archive")
        note("files folder picked: \(picked)")
        let ready = app.descendants(matching: .any)["folder-ready"]
        _ = ready.waitForExistence(timeout: 20)
        mark("p2-folder-ready")
        keep("p2-folder-ready")
        pause(2)
        let consent = app.buttons["archive-consent"]
        if consent.waitForExistence(timeout: 10) {
            mark("p2-consent")
            consent.tap()
        } else { note("missing archive-consent") }
        pause(1.5)
        mark("p2-copy")
        tapIfPresent("archive-copy")
        let title = app.staticTexts["completion-title"]
        if title.waitForExistence(timeout: 600) {
            mark("p2-copied-and-checked")
            note("completion: \(title.label)")
            pause(1)
            keep("p2-completion-confetti")
            pause(4)
            keep("p2-completion")
        } else {
            note("no completion screen")
            keep("p2-no-completion")
        }
        pause(1.5)
        let close = app.buttons["completion-done"]
        if close.waitForExistence(timeout: 8) && close.isHittable { close.tap() } else { note("no completion-done") }
        pause(2)
        // Ask the workflow to grant this test runner Photos access (simctl). The grant ends this runner process;
        // xcodebuild restarts it for testP2b, which then has the access (run 8). The runner has no usage string,
        // so it must never prompt.
        let flag = FileManager.default.temporaryDirectory.appendingPathComponent("promo-grant-photos.flag")
        FileManager.default.createFile(atPath: flag.path, contents: Data("1".utf8))
        mark("p2-grant-asked")
        pause(45)
        note("runner still alive after the grant request")
    }

    // MARK: P2b (not filmed for the ad): the archived originals leave Apple Photos, with Apple's confirm.

    func testP2bRemoveOriginals() {
        removeOriginalsOffCamera()
    }

    // MARK: P2c: Get back from the Archive tab, one item, consent, Put back, Back in Photos.

    func testP2cGetBack() {
        launch(pro: false)
        waitForResults()
        pause(2)
        // Get back from the Archive tab's Move out / Get back switch (not the completion screen).
        openTab("Archive")
        pause(2)
        mark("p2-tap-get-back")
        tapIfPresent("archive-get-back")
        pause(2.5)
        let day = app.descendants(matching: .any)["archive-day"].firstMatch
        if day.waitForExistence(timeout: 15) {
            mark("p2-get-back-list")
            keep("p2-get-back-list")
            pause(2.5)
            day.tap()
        } else { note("no archive-day") }
        pause(2)
        let one = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "archived-")).firstMatch
        if one.waitForExistence(timeout: 10) {
            mark("p2-select-one")
            one.tap()
        } else { note("no archived item") }
        pause(1.5)
        let restoreConsent = app.switches["restore-consent"]
        if restoreConsent.waitForExistence(timeout: 8) {
            mark("p2-restore-consent")
            tapSwitch(restoreConsent)
        } else { note("missing restore-consent") }
        pause(3)
        keep("p2-put-back-ready")
        mark("p2-put-back")
        tapIfPresent("restore-go")
        let back = app.staticTexts["Back in Photos"]
        if back.waitForExistence(timeout: 120) {
            mark("p2-back-in-photos")
            pause(1)
            keep("p2-back-in-photos")
        } else {
            note("no Back in Photos")
            keep("p2-restore-end")
        }
        pause(5)
    }

    // MARK: H2 prep (not filmed): notifications allowed, Monthly on a day that isn't today, Time a few minutes from now.

    func testH2Prep() {
        launch(pro: true)
        waitForResults()
        pause(2)
        openTab("More")
        pause(1)
        tapIfPresent("more-checkins", scroll: true)
        pause(2)
        tapIfPresent("checkins-monthly")
        let prompt = springboard.alerts.firstMatch
        if prompt.waitForExistence(timeout: 10) {
            keep("h2-prep-notifications-prompt")
            for label in ["Allow", "Allow Notifications"] where prompt.buttons[label].exists {
                prompt.buttons[label].tap()
                break
            }
        } else { note("no notifications prompt (already decided?)") }
        pause(2)
        // Day of the month: any day that isn't today, so no monthly reminder fires during the take.
        let today = Calendar.current.component(.day, from: .now)
        let day = today == 15 ? 16 : 15
        let dayPicker = app.descendants(matching: .any)["checkins-day"].firstMatch
        if dayPicker.waitForExistence(timeout: 5) {
            dayPicker.tap()
            pause(1)
            let choice = app.buttons[ordinal(day)]
            if choice.waitForExistence(timeout: 4) { choice.tap() } else { note("no \(ordinal(day)) in the menu") }
        } else { note("missing checkins-day") }
        pause(1)
        // Time: now + 10 minutes (the disk fill, the Calendar take and the Check-ins take run in between). The reminder 3 days before an event 3 days away is planned for today at this time.
        let when = Date().addingTimeInterval(10 * 60)
        setTime(to: when)
        pause(1)
        keep("h2-prep-settings")
        app.terminate()
    }

    // MARK: H2 shot 1: the person adds the all-day event in Apple's Calendar (capture day + 3).

    func testH2aCalendarEvent() {
        let calendar = Calendar.current
        let target = calendar.date(byAdding: .day, value: 3, to: calendar.startOfDay(for: .now))!
        let cal = XCUIApplication(bundleIdentifier: "com.apple.mobilecal")
        cal.launch()
        pause(2)
        dismissIntro(cal)
        cal.open(URL(string: "calshow:\(Int(target.timeIntervalSinceReferenceDate + 12 * 3600))")!)
        pause(2.5)
        dismissIntro(cal)
        keep("h2a-calendar-target-day")
        mark("h2a-calendar-open")
        guard let add = firstHittable(cal, ["Add", "Add Event", "New Event", "Add event"], timeout: 8) else {
            note("no Add in Calendar"); keep("h2a-no-add"); return
        }
        add.tap()
        pause(1.5)
        let titleField = cal.textFields["Title"].waitForExistence(timeout: 6) ? cal.textFields["Title"] : cal.textFields.firstMatch
        guard titleField.waitForExistence(timeout: 4) else { note("no Title field"); keep("h2a-no-title"); return }
        titleField.tap()
        mark("h2a-typing")
        for character in "Christmas at Grandma's" {
            titleField.typeText(String(character))
            Thread.sleep(forTimeInterval: 0.07)
        }
        mark("h2a-typed")
        pause(1)
        let allDay = cal.switches["All-day"]
        if allDay.waitForExistence(timeout: 4) {
            mark("h2a-all-day")
            allDay.tap()
        } else { note("no All-day switch") }
        pause(1.5)
        keep("h2a-new-event")
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, yyyy"
        let wanted = formatter.string(from: target)
        let starts = cal.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", wanted)).firstMatch
        note("start date shows \(wanted): \(starts.exists)")
        if let save = firstHittable(cal, ["Add", "Done", "Save"], timeout: 4) { save.tap() } else { note("no save button") }
        mark("h2a-saved")
        pause(3.5)
        keep("h2a-saved-day")
        pause(1)
    }

    // MARK: H2 shot 2: More > Check-ins, Use my calendar, Apple's prompt, Allow Full Access, Remind me 3 days before.

    func testH2CalendarCheckIns() {
        app = XCUIApplication()
        app.resetAuthorizationStatus(for: .calendar)
        launch(pro: true, reuse: true)
        waitForResults()
        pause(1.5)
        openTab("More")
        pause(1.5)
        tapIfPresent("more-checkins", scroll: true)
        pause(2)
        let calendar = app.switches["checkins-calendar"]
        reveal(calendar)
        mark("h2-calendar-row")
        keep("h2-calendar-row")
        pause(2)
        if calendar.exists, (calendar.value as? String) != "1" {
            mark("h2-tap-switch")
            tapSwitch(calendar)
        } else { note("calendar switch missing or already on") }
        let alert = springboard.alerts.firstMatch
        if alert.waitForExistence(timeout: 8) {
            mark("h2-calendar-prompt")
            pause(2.5)
            keep("h2-calendar-prompt")
            for label in ["Allow Full Access", "Allow Full Access to Events", "Allow"] where alert.buttons[label].exists {
                mark("h2-allow-full-access")
                alert.buttons[label].tap()
                break
            }
        } else { note("no calendar prompt") }
        pause(1.5)
        let remind = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Remind me")).firstMatch
        if remind.waitForExistence(timeout: 6) { reveal(remind) }
        mark("h2-remind-me")
        keep("h2-remind-me")
        pause(3)
        note("calendar switch now: \((calendar.value as? String) ?? "?")")
    }

    // MARK: H2 shot 3: the real check-in notification for the event arrives on the Home Screen.

    func testH2bCheckInBanner() {
        launch(pro: true)
        pause(4)
        mark("h2b-home")
        XCUIDevice.shared.press(.home)
        let banner = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "Grandma")).firstMatch
        let deadline = Date().addingTimeInterval(11 * 60)
        while !banner.exists && Date() < deadline { pause(1) }
        guard banner.exists else { note("no check-in banner"); keep("h2b-no-banner"); return }
        mark("h2b-banner")
        note("banner: \(banner.label)")
        pause(1)
        keep("h2b-banner")
        pause(3)
        // The expanded notification, in case the banner cuts the text off.
        mark("h2b-expand")
        banner.press(forDuration: 1.2)
        pause(3)
        keep("h2b-expanded")
        mark("h2b-expanded")
        pause(3)
        XCUIDevice.shared.press(.home)
        pause(2)
        // Notification Center, where it waits later.
        let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.005))
        top.press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7)))
        pause(3)
        mark("h2b-notification-center")
        keep("h2b-notification-center")
        pause(3)
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.99))
            .press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        pause(2)
    }

    // MARK: H2 shots 4-5: Look-alike shots (Pro), Select all, sign-off, Delete, Apple's confirm (cancelled).

    func testH2cLookAlikeSignOff() {
        launch(pro: true)
        waitForResults()
        pause(2)
        // The row sits on the "For you" list Free up opens with (the pill tap landed on another row in run 1).
        let row = app.buttons["smart-look-alike"]
        reveal(row)
        guard row.waitForExistence(timeout: 20) else { note("missing smart-look-alike"); keep("h2c-no-look-alikes"); return }
        pause(1)
        mark("h2c-tap-look-alikes")
        row.tap()
        pause(3.5)
        mark("h2c-list")
        keep("h2c-list")
        mark("h2c-select-all")
        tapIfPresent("select-all")
        pause(1.5)
        mark("h2c-signoff")
        tapIfPresent("signoff")
        pause(1.5)
        mark("h2c-delete")
        tapIfPresent("delete-selected")
        holdAndCancelAppleDelete("h2c")
        pause(2)
    }

    // MARK: Ideas travel T1: the person adds an all-day "Ski trip" in Apple's Calendar (capture day + 3).

    func testT1CalendarEvent() {
        let calendar = Calendar.current
        let target = calendar.date(byAdding: .day, value: 3, to: calendar.startOfDay(for: .now))!
        let cal = XCUIApplication(bundleIdentifier: "com.apple.mobilecal")
        cal.launch()
        pause(2)
        dismissIntro(cal)
        cal.open(URL(string: "calshow:\(Int(target.timeIntervalSinceReferenceDate + 12 * 3600))")!)
        pause(2.5)
        dismissIntro(cal)
        mark("t1-calendar-open")
        guard let add = firstHittable(cal, ["Add", "Add Event", "New Event", "Add event"], timeout: 8) else {
            note("no Add in Calendar"); keep("t1-no-add"); return
        }
        add.tap()
        pause(1.5)
        let titleField = cal.textFields["Title"].waitForExistence(timeout: 6) ? cal.textFields["Title"] : cal.textFields.firstMatch
        guard titleField.waitForExistence(timeout: 4) else { note("no Title field"); keep("t1-no-title"); return }
        titleField.tap()
        mark("t1-typing")
        for character in "Ski trip" {
            titleField.typeText(String(character))
            Thread.sleep(forTimeInterval: 0.08)
        }
        mark("t1-typed")
        pause(1)
        let allDay = cal.switches["All-day"]
        if allDay.waitForExistence(timeout: 4) {
            mark("t1-all-day")
            allDay.tap()
        } else { note("no All-day switch") }
        pause(1.5)
        keep("t1-new-event")
        if let save = firstHittable(cal, ["Add", "Done", "Save"], timeout: 4) { save.tap() } else { note("no save button") }
        mark("t1-saved")
        pause(3.5)
        keep("t1-saved-day")
        pause(1)
    }

    // MARK: Ideas travel T2: the real "Before Ski trip" check-in notification on the Home Screen.

    func testT2CheckInBanner() {
        launch(pro: true)
        pause(4)
        mark("t2-home")
        XCUIDevice.shared.press(.home)
        let banner = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "Ski trip")).firstMatch
        let deadline = Date().addingTimeInterval(11 * 60)
        while !banner.exists && Date() < deadline { pause(1) }
        guard banner.exists else { note("no check-in banner"); keep("t2-no-banner"); return }
        mark("t2-banner")
        note("banner: \(banner.label)")
        pause(1)
        keep("t2-banner")
        pause(3)
        mark("t2-expand")
        banner.press(forDuration: 1.2)
        pause(1)
        keep("t2-expanded")
        mark("t2-expanded")
        pause(4)
        XCUIDevice.shared.press(.home)
        pause(2)
    }

    // MARK: Ideas travel T3: Check-ins > "Help me tidy after" and the app's own explanation of the calendar check-in.

    func testT3TidyAfter() {
        launch(pro: true)
        waitForResults()
        pause(1.5)
        openTab("More")
        pause(1.5)
        tapIfPresent("more-checkins", scroll: true)
        pause(2)
        let after = app.switches["checkins-after"]
        reveal(after)
        mark("t3-tidy-after")
        keep("t3-tidy-after")
        note("tidy after switch: \(after.exists ? ((after.value as? String) ?? "?") : "missing")")
        pause(3)
        let info = app.buttons["More about Use my calendar"]
        if info.waitForExistence(timeout: 5) {
            mark("t3-info-tap")
            info.tap()
            pause(1.5)
            mark("t3-info")
            keep("t3-info")
            pause(5)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
            pause(1.5)
        } else { note("missing info button") }
    }

    // MARK: P1 measurement (not filmed): the same three videos really deleted; the workflow reads free space around it.

    func testP1Measure() {
        launch(pro: false)
        waitForResults()
        pause(2)
        note("estimate before: \(app.staticTexts["hero-bytes"].firstMatch.label)")
        note("storage before: \(app.descendants(matching: .any)["storage-used"].firstMatch.label)")
        keep("p1-measure-before")
        let videos = app.buttons["row-videos"]
        reveal(videos)
        guard videos.exists else { note("no large videos row"); return }
        videos.tap()
        pause(2)
        for item in selectable().prefix(3) { item.tap(); pause(0.5) }
        tapIfPresent("signoff")
        pause(1)
        let bar = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "selected ·")).firstMatch
        note("selection: \(bar.exists ? bar.label : "?")")
        tapIfPresent("delete-selected")
        let alert = springboard.alerts.firstMatch.waitForExistence(timeout: 8) ? springboard.alerts.firstMatch : app.alerts.firstMatch
        keep("p1-measure-alert")
        for label in ["Delete", "Allow"] where alert.buttons[label].exists {
            alert.buttons[label].tap()
            break
        }
        pause(6)
        keep("p1-measure-after-delete")
        app.terminate()
        launch(pro: false)
        pause(8)
        note("estimate after: \(app.staticTexts["hero-bytes"].firstMatch.label)")
        note("storage after: \(app.descendants(matching: .any)["storage-used"].firstMatch.label)")
        keep("p1-measure-after")
    }

    // MARK: Helpers

    private func launch(pro: Bool, reuse: Bool = false) {
        if !reuse || app == nil { app = XCUIApplication() }
        app.launchArguments += ["--skip-welcome"]
        if pro { app.launchArguments += ["--pro"] }
        app.launch()
    }

    private func startOrRefreshScan(timeout: TimeInterval) {
        let again = app.buttons["check-again"], start = app.buttons["free-up-space"]
        _ = again.waitForExistence(timeout: 20) || start.waitForExistence(timeout: 5)
        if again.exists { again.tap() } else if start.exists { start.tap() }
        XCTAssertTrue(app.buttons["check-again"].waitForExistence(timeout: timeout), "The check should finish.")
    }

    private func waitForResults() {
        if !app.buttons["check-again"].waitForExistence(timeout: 30) {
            startOrRefreshScan(timeout: 600)
        }
    }

    /// The pickable rows of a cleanup list, top first.
    private func selectable() -> [XCUIElement] {
        let query = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier != %@", "select-", "select-all"))
        _ = query.firstMatch.waitForExistence(timeout: 10)
        return (0..<min(query.count, 6)).map { query.element(boundBy: $0) }
    }

    /// Apple's own delete confirmation: hold it on screen, then cancel. Nothing is deleted.
    private func holdAndCancelAppleDelete(_ scene: String) {
        var alert = springboard.alerts.firstMatch
        if !alert.waitForExistence(timeout: 8) { alert = app.alerts.firstMatch; _ = alert.waitForExistence(timeout: 4) }
        mark("\(scene)-apple-confirm")
        pause(1)
        keep("\(scene)-apple-confirm")
        note("\(scene) alert: \(alert.exists ? alert.label : "none")")
        pause(3)
        for label in ["Don’t Allow", "Don't Allow", "Cancel"] where alert.buttons[label].exists {
            mark("\(scene)-cancel")
            alert.buttons[label].tap()
            break
        }
    }

    private func dismissIntro(_ cal: XCUIApplication) {
        for _ in 0..<4 {
            var tapped = false
            for host in [cal, springboard] {
                for label in ["Continue", "Not Now", "Don’t Allow", "Don't Allow", "OK", "Close", "Done"]
                where host.buttons[label].exists && host.buttons[label].isHittable {
                    // "Done" only on a welcome screen, never on an event sheet.
                    if label == "Done" && cal.textFields["Title"].exists { continue }
                    host.buttons[label].tap()
                    tapped = true
                    pause(1)
                    break
                }
            }
            if !tapped { return }
        }
    }

    private func firstHittable(_ host: XCUIApplication, _ labels: [String], timeout: TimeInterval) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            for label in labels {
                let query = host.buttons.matching(NSPredicate(format: "label == %@ OR identifier == %@", label, label))
                for index in 0..<query.count {
                    let element = query.element(boundBy: index)
                    if element.exists && element.isHittable { return element }
                }
            }
            pause(0.5)
        } while Date() < deadline
        return nil
    }

    /// Off camera: removes the archived originals (the photos over 2 years old) from Apple Photos with Apple's own
    /// delete (PhotoKit, Apple's confirm accepted). TidyAway's "Delete from iPhone…" refuses here, rightly, because
    /// the only copy is in a folder on this same iPhone (run 6: "Nothing can be deleted right now"). This gives
    /// Get back a true state: the photo has left Photos, and Put back brings it back from its copy.
    private func removeOriginalsOffCamera() {
        mark("p2-remove-start")
        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        // With its own Photos usage string (PR #125, Ben's P2 B3 option c) the runner can ask, and accept
        // Apple's prompt off camera. A simctl grant alone left it "not determined" (runs 7 to 9).
        if status == .notDetermined {
            let asked = PromoBox()
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { result in
                asked.value = result.rawValue
                asked.done = true
            }
            let until = Date().addingTimeInterval(30)
            while !asked.done && Date() < until {
                tapSystemAlert(["Allow Full Access", "Allow Access to All Photos", "Allow"])
                pause(0.5)
            }
            note("runner asked for Photos: \(asked.value)")
        }
        let wait = Date().addingTimeInterval(20)
        while status != .authorized && Date() < wait {
            pause(1)
            status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        }
        note("runner photos status: \(status.rawValue)")
        guard status == .authorized else { note("runner has no Photos access; originals not removed"); return }
        var deadline = Date()
        let cutoff = Calendar.current.date(byAdding: .day, value: -730, to: Date())!
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "creationDate < %@", cutoff as NSDate)
        let old = PHAsset.fetchAssets(with: options)
        note("originals over 2 years old: \(old.count)")
        let gone = PromoBox()
        PHPhotoLibrary.shared().performChanges({ PHAssetChangeRequest.deleteAssets(old) }) { ok, error in
            gone.value = ok ? 1 : 0
            gone.done = true
            if let error { print("NOTE delete error: \(error)") }
        }
        deadline = Date().addingTimeInterval(60)
        var shot = false
        while !gone.done && Date() < deadline {
            if !shot && springboard.alerts.firstMatch.exists {
                shot = true
                note("remove alert: \(springboard.alerts.firstMatch.label)")
                keep("p2-remove-apple-confirm")
            }
            tapSystemAlert(["Delete"])
            pause(0.5)
        }
        note("originals removed: \(gone.value == 1)")
        note("originals over 2 years old left in Photos: \(PHAsset.fetchAssets(with: options).count)")
        pause(2)
        mark("p2-remove-end")
    }

    private func tapSystemAlert(_ labels: [String]) {
        let alert = springboard.alerts.firstMatch
        guard alert.exists else { return }
        for label in labels where alert.buttons[label].exists {
            alert.buttons[label].tap()
            return
        }
    }

    /// Navigates Apple's Files folder picker to On My iPhone › <name> and taps Open.
    private func pickFilesFolder(_ name: String) -> Bool {
        let hosts = [app!, XCUIApplication(bundleIdentifier: "com.apple.DocumentManagerUICore.Service")]
        func find(_ label: String, timeout: TimeInterval) -> XCUIElement? {
            let deadline = Date().addingTimeInterval(timeout)
            repeat {
                for host in hosts {
                    for element in [host.buttons[label], host.cells[label], host.staticTexts[label]]
                    where element.exists && element.isHittable {
                        return element
                    }
                    let cell = host.cells.containing(.staticText, identifier: label).firstMatch
                    if cell.exists && cell.isHittable { return cell }
                }
                pause(0.5)
            } while Date() < deadline
            return nil
        }
        pause(2.5)
        keep("p2-files-picker")
        mark("p2-files-picker")
        if find("On My iPhone", timeout: 3) == nil, let browse = find("Browse", timeout: 6) {
            browse.tap()
            pause(1.5)
            if find("On My iPhone", timeout: 3) == nil, let again = find("Browse", timeout: 3) { again.tap(); pause(1.5) }
        }
        guard let local = find("On My iPhone", timeout: 10) else { note("no On My iPhone"); keep("p2-files-no-local"); return false }
        local.tap()
        pause(2)
        guard let folder = find(name, timeout: 10) else { note("no folder \(name)"); keep("p2-files-no-folder"); return false }
        // Run 1: a tap on the name left the picker at On My iPhone, so copies landed in its root.
        // Tap the folder icon, and check the picker really moved into the folder before Open.
        func inside() -> Bool {
            hosts.contains { host in
                if host.navigationBars[name].exists { return true }
                // iOS 26 picker (run 5): inside the folder the back button
                // reads "On My iPhone", and the browsing root's identifier ends "Title: <name>".
                if host.buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", "BackButton", "On My iPhone")).count > 0 { return true }
                if host.otherElements.matching(NSPredicate(format: "identifier ENDSWITH %@", "Title: " + name)).count > 0 { return true }
                // The folder's title sits in the top bar; its icon label in the grid sits lower.
                let titles = host.staticTexts.matching(NSPredicate(format: "label == %@", name))
                for index in 0..<titles.count where titles.element(boundBy: index).frame.midY < 170 {
                    return true
                }
                return false
            }
        }
        var attempt = 0
        while !inside() && attempt < 6 {
            note("folder attempt \(attempt)")
            // Never act on an element that has gone: a tap on a missing element ends the whole test (run 5).
            if attempt != 2 && attempt != 5 && !folder.exists { pause(1); attempt += 1; continue }
            switch attempt {
            case 0: folder.tap()
            case 1: folder.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: -55)).tap()
            case 2:
                for host in hosts {
                    let cell = host.collectionViews.cells.firstMatch
                    if cell.exists && cell.isHittable { cell.tap(); break }
                }
            case 3: folder.press(forDuration: 0.08)
            case 4: folder.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            default:
                if let search = hosts.lazy.map({ $0.searchFields.firstMatch }).first(where: { $0.exists }) {
                    search.tap(); pause(1); search.typeText(name); pause(2)
                    if let hit = find(name, timeout: 4) { hit.tap() }
                }
            }
            pause(2.5)
            attempt += 1
        }
        if !inside() {
            for (index, host) in hosts.enumerated() {
                let tree = XCTAttachment(string: String(host.debugDescription.prefix(60000)))
                tree.name = "files-picker-tree-\(index)"
                tree.lifetime = .keepAlways
                add(tree)
            }
        }
        note("picker inside \(name): \(inside())")
        keep("p2-files-in-folder")
        guard inside() else { note("picker did not open \(name); not choosing a folder"); return false }
        guard let open = find("Open", timeout: 8) else { note("no Open"); keep("p2-files-no-open"); return false }
        mark("p2-files-open")
        open.tap()
        return true
    }

    /// Sets the Check-ins time with the wheels Apple shows for a compact time picker.
    private func setTime(to date: Date) {
        let picker = app.datePickers["checkins-time"].exists ? app.datePickers["checkins-time"]
            : app.descendants(matching: .any)["checkins-time"].firstMatch
        guard picker.waitForExistence(timeout: 5) else { note("missing checkins-time"); return }
        note("time before: \(picker.value as? String ?? picker.label)")
        picker.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
        pause(1.5)
        let wheels = app.pickerWheels
        guard wheels.firstMatch.waitForExistence(timeout: 5) else { note("no time wheels"); keep("h2-prep-no-wheels"); return }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        let hour = parts.hour ?? 19, minute = parts.minute ?? 0
        note("setting time to \(hour):\(minute), wheels: \(wheels.count)")
        if wheels.count >= 3 {
            wheels.element(boundBy: 0).adjust(toPickerWheelValue: String(hour % 12 == 0 ? 12 : hour % 12))
            wheels.element(boundBy: 1).adjust(toPickerWheelValue: String(format: "%02d", minute))
            wheels.element(boundBy: 2).adjust(toPickerWheelValue: hour < 12 ? "AM" : "PM")
        } else if wheels.count == 2 {
            wheels.element(boundBy: 0).adjust(toPickerWheelValue: String(format: "%02d", hour))
            wheels.element(boundBy: 1).adjust(toPickerWheelValue: String(format: "%02d", minute))
        }
        pause(1)
        keep("h2-prep-time-wheels")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        pause(1.5)
        note("time after: \(picker.value as? String ?? picker.label)")
    }

    private func ordinal(_ day: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        return formatter.string(from: NSNumber(value: day)) ?? "\(day)"
    }

    private func tapIfPresent(_ id: String, scroll: Bool = false) {
        let element = app.buttons[id].exists ? app.buttons[id] : app.descendants(matching: .any)[id].firstMatch
        guard element.waitForExistence(timeout: 10) else { note("missing \(id)"); return }
        if scroll { reveal(element) }
        element.tap()
    }

    /// Scrolls slowly until the element is on screen and clear of the floating bottom bars.
    private func reveal(_ element: XCUIElement) {
        for _ in 0..<14 {
            let window = app.windows.firstMatch.frame
            let clear = element.exists && element.frame.maxY < window.maxY - 260 && element.frame.minY > window.minY + 90
            if element.exists && element.isHittable && clear { return }
            if element.exists && element.isHittable && element.frame.minY <= window.minY + 90 {
                app.swipeDown(velocity: .slow)
                continue
            }
            let list = app.collectionViews.firstMatch
            if list.exists { list.swipeUp(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
        }
    }

    /// One tap on the switch itself: a tap in the middle of a List row lands on its label and does nothing.
    private func tapSwitch(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    }

    private func openTab(_ name: String) {
        let bar = app.tabBars.buttons[name]
        if bar.waitForExistence(timeout: 5) { bar.tap() } else { app.buttons[name].firstMatch.tap() }
    }

    private func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    private func mark(_ label: String) {
        let line = "MARK \(String(format: "%.2f", Date().timeIntervalSince1970)) \(label)"
        print(line)
        note(line)
    }

    private func note(_ text: String) {
        print("NOTE \(text)")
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
