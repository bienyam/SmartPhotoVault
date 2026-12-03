import Photos
import Vision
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

    // MARK: Seniors run 3 (not filmed): the two long videos go into albums named Graduation and Wedding.

    /// Off camera, before S0: the runner asks for its own Photos access (PR #125's usage string) and puts the two
    /// long videos, found by their camera names, into albums named Graduation and Wedding.
    func test00Albums() {
        guard runnerPhotosAccess() else { note("albums: the runner has no Photos access"); return }
        for (album, key) in [("Graduation", "SENIORS_GRADUATION"), ("Wedding", "SENIORS_WEDDING")] {
            let name = env[key] ?? ""
            guard !name.isEmpty else { note("albums: no camera name for \(album)"); continue }
            var found: PHAsset?
            PHAsset.fetchAssets(with: .video, options: nil).enumerateObjects { asset, _, stop in
                if PHAssetResource.assetResources(for: asset).contains(where: { $0.originalFilename == name }) {
                    found = asset
                    stop.pointee = true
                }
            }
            guard let asset = found else { note("albums: \(name) not found"); continue }
            let made = PromoBox()
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: album)
                request.addAssets([asset] as NSArray)
            }) { ok, error in
                made.value = ok ? 1 : 0
                made.done = true
                if let error { print("NOTE album error: \(error)") }
            }
            let until = Date().addingTimeInterval(30)
            while !made.done && Date() < until { pause(0.5) }
            note("album \(album): \(name) added \(made.value == 1)")
        }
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
        // The AI spot moves it to a few minutes ahead later (testAS7SetTime), so here it is an hour off: no event
        // note can fire on camera during the Calendar and Check-ins takes.
        let when = Date().addingTimeInterval((env["AISPOT_EVENT"] != nil ? 60 : 10) * 60)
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
        // The AI spot (rev B) sets its own event title through AISPOT_EVENT ("Maya's wedding").
        for character in (env["AISPOT_EVENT"] ?? "Christmas at Grandma's") {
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
            .matching(NSPredicate(format: "label CONTAINS[c] %@", env["AISPOT_BANNER_KEY"] ?? "Grandma")).firstMatch
        let deadline = Date().addingTimeInterval(11 * 60)
        while !banner.exists && Date() < deadline { pause(1) }
        guard banner.exists else {
            note("no check-in banner")
            keep("h2b-no-banner")
            // Where it would wait if it arrived unseen: Notification Center.
            let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.005))
            top.press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7)))
            pause(3)
            mark("h2b-nc-fallback")
            keep("h2b-nc-fallback")
            note("notification center: \(banner.exists ? banner.label : "none")")
            pause(3)
            return
        }
        mark("h2b-banner")
        mark("as7-banner")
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
        // The AI spot: the same notification on the lock screen, if this simulator can be locked from a test.
        if env["AISPOT_EVENT"] != nil {
            let lock = NSSelectorFromString("pressLockButton")
            if XCUIDevice.shared.responds(to: lock) {
                XCUIDevice.shared.perform(lock)
                pause(2)
                // Waking shows the lock screen with the waiting notification.
                XCUIDevice.shared.perform(lock)
                pause(2.5)
                mark("as7-lock-screen")
                keep("as7-lock-screen")
                let waiting = springboard.descendants(matching: .any)
                    .matching(NSPredicate(format: "label CONTAINS[c] %@", env["AISPOT_BANNER_KEY"] ?? "Grandma")).firstMatch
                note("lock screen notification: \(waiting.exists ? waiting.label : "none")")
                pause(3.5)
            } else { note("no pressLockButton on this XCUIDevice") }
        }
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

    // MARK: - Seniors walkthrough (promo/seniors-video/board.md, section 5). Live build 0b5702c, Free unless noted.

    private var env: [String: String] { ProcessInfo.processInfo.environment }

    /// S1 (M2, M3, M4, A3.2): first open. The start card, Free up space, Apple's Photos prompt, Allow Full Access,
    /// the scan card at the top, then the finished shelves. The workflow removed S0's saved check and reset Photos
    /// access first, so this is a real first open with S0's on-device recognition kept.
    func testS1FirstOpen() {
        app = XCUIApplication()
        app.launchArguments += ["--skip-welcome"]
        app.launch()
        let start = app.buttons["free-up-space"]
        guard start.waitForExistence(timeout: 20) else { note("S1: no start card (free-up-space)"); keep("s1-no-start"); return }
        mark("s1-start-card")
        pause(5)
        keep("s1-start-card")
        mark("s1-tap-free-up-space")
        start.tap()
        var alert = springboard.alerts.firstMatch
        if !alert.waitForExistence(timeout: 12) { alert = app.alerts.firstMatch; _ = alert.waitForExistence(timeout: 5) }
        note("S1 prompt: \(alert.exists ? alert.label : "none")")
        mark("s1-photos-prompt")
        pause(4)
        keep("s1-photos-prompt")
        var allowed = false
        for label in ["Allow Full Access", "Allow Access to All Photos"] where alert.buttons[label].exists {
            mark("s1-allow-full-access")
            alert.buttons[label].tap()
            allowed = true
            break
        }
        note("S1 allowed: \(allowed)")
        // iOS 26 may confirm full access a second time: film it as it appears.
        pause(1.5)
        let second = springboard.alerts.firstMatch
        if second.waitForExistence(timeout: 4) {
            note("S1 second confirmation: \(second.label)")
            mark("s1-second-confirm")
            pause(3)
            keep("s1-second-confirm")
            for label in ["Allow Full Access", "Allow Access to All Photos", "Allow", "Continue"] where second.buttons[label].exists {
                second.buttons[label].tap()
                break
            }
        }
        app.swipeDown(velocity: .fast)
        mark("s1-scanning")
        for index in 0..<10 {
            pause(0.8)
            if app.staticTexts["Looking through your photos"].exists { keep("s1-scan-\(index)") }
        }
        guard app.buttons["check-again"].waitForExistence(timeout: 600) else { note("S1: the check didn't finish"); return }
        app.swipeDown(velocity: .fast)
        mark("s1-shelves-top")
        pause(4)
        keep("s1-shelves-top")
        for index in 0..<3 {
            app.swipeUp(velocity: .slow)
            pause(4)
            mark("s1-shelves-\(index)")
            keep("s1-shelves-\(index)")
        }
        pause(2)
    }

    /// S2 (M5): the free Duplicates list, nothing selected: the kept copy first with its lock.
    func testS2Duplicates() {
        launch(pro: false)
        waitForResults()
        pause(2)
        let duplicates = app.buttons["row-duplicates"]
        reveal(duplicates)
        guard duplicates.exists else { note("S2: no duplicates row"); return }
        mark("s2-tap-duplicates")
        duplicates.tap()
        pause(2)
        mark("s2-duplicates-list")
        keep("s2-duplicates-list")
        pause(6)
    }

    /// S7 (A1): Large videos, 3 picked, sign-off, Delete 3 items, the second look ("3 of these aren't backed up"),
    /// Copy first, Other Files location, the folder, consent, Copy, "3 copied and checked". Runs before any archive.
    func testS7SecondLook() {
        launch(pro: false)
        waitForResults()
        pause(2)
        let videos = app.buttons["row-videos"]
        reveal(videos)
        guard videos.exists else { note("S7: no large videos row"); return }
        mark("s7-tap-large-videos")
        videos.tap()
        pause(2.5)
        keep("s7-large-videos")
        for (index, item) in selectable().prefix(3).enumerated() {
            mark("s7-select-\(index)")
            item.tap()
            pause(1.2)
        }
        mark("s7-signoff")
        tapIfPresent("signoff")
        pause(1.5)
        keep("s7-signoff")
        mark("s7-delete")
        tapIfPresent("delete-selected")
        let title = app.descendants(matching: .any)["backup-title"]
        guard title.waitForExistence(timeout: 10) else { note("S7: no second look"); keep("s7-no-second-look"); return }
        note("S7 second look: \(title.label)")
        mark("s7-second-look")
        pause(4)
        keep("s7-second-look")
        mark("s7-copy-first")
        tapIfPresent("backup-copy-first")
        pause(3)
        keep("s7-archive-basket")
        copyToFolder("s7", folder: "TidyAway Archive", hold: 5)
    }

    /// S4b (M12b B, A3.3): Duplicates, Select all, sign-off, Delete, Apple's alert held, Don't Allow (off camera).
    func testS4bTwoOKs() {
        launch(pro: false)
        waitForResults()
        pause(2)
        let duplicates = app.buttons["row-duplicates"]
        reveal(duplicates)
        guard duplicates.exists else { note("S4b: no duplicates row"); return }
        duplicates.tap()
        pause(2)
        mark("s4b-select-all")
        tapIfPresent("select-all")
        pause(1.5)
        mark("s4b-signoff")
        tapIfPresent("signoff")
        pause(2)
        keep("s4b-signoff")
        mark("s4b-delete")
        tapIfPresent("delete-selected")
        holdAndCancelAppleDelete("s4b")
        pause(2)
    }

    /// S4a, Plan A (spike, tried once): the 15 older photos copied to a folder on a file-server share hosted on the
    /// runner (Files > Connect to Server, via Other Files location), then Delete from iPhone…, Test bringing one
    /// back, the sign-off, Apple's alert and Delete. Writes "PLAN-A ok" only if the app removed the originals;
    /// otherwise "PLAN-A failed: <step>", and the workflow falls back to Plan B.
    func testS4aShare() {
        guard let host = env["SHARE_HOST"], let user = env["SHARE_USER"], let pass = env["SHARE_PASS"], !host.isEmpty else {
            note("PLAN-A failed: no share on the runner")
            return
        }
        launch(pro: false)
        waitForResults()
        guard chooseOlderPhotos("s4a") else { note("PLAN-A failed: couldn't select the older photos"); return }
        let files = app.buttons["Other Files location"]
        reveal(files)
        guard files.exists else { note("PLAN-A failed: no Other Files location tile"); return }
        mark("s4a-tap-files")
        files.tap()
        pause(2.5)
        let choose = app.buttons["Choose archive folder in Files"]
        reveal(choose)
        guard choose.exists else { note("PLAN-A failed: no Choose archive folder in Files"); return }
        choose.tap()
        guard connectToShare(host: host, user: user, pass: pass) else { return }
        guard finishCopy("s4a", hold: 6) else { note("PLAN-A failed: the copy to the share didn't finish"); return }
        // The removal: the app must accept the share as off the phone.
        let remove = app.buttons["completion-remove"]
        reveal(remove)
        guard remove.waitForExistence(timeout: 10) else { note("PLAN-A failed: no Delete from iPhone…"); keep("s4a-no-remove"); return }
        mark("s4a-tap-delete-from-iphone")
        remove.tap()
        let test = app.buttons["archive-restore-test"]
        let refused = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Nothing can be deleted right now")).firstMatch
        let deadline = Date().addingTimeInterval(600)
        while Date() < deadline && !test.exists && !refused.exists && !app.buttons["signoff"].exists { pause(1) }
        keep("s4a-removal-checked")
        if refused.exists || !(test.exists || app.buttons["signoff"].exists) {
            note("PLAN-A failed: the app kept the originals (\(refused.exists ? refused.label : "no checklist"))")
            return
        }
        if test.exists {
            mark("s4a-tap-test-bring-back")
            test.tap()
        }
        let tested = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@",
                                                            "One brought back and checked", "Two brought back and checked")).firstMatch
        guard tested.waitForExistence(timeout: 300) else { note("PLAN-A failed: the test bring-back didn't pass"); keep("s4a-test-failed"); return }
        mark("s4a-tested")
        pause(4)
        keep("s4a-tested")
        let signoff = app.buttons["signoff"]
        reveal(signoff)
        mark("s4a-signoff")
        tapIfPresent("signoff")
        pause(2)
        keep("s4a-signoff")
        mark("s4a-delete")
        tapIfPresent("delete-selected")
        var alert = springboard.alerts.firstMatch
        if !alert.waitForExistence(timeout: 120) { alert = app.alerts.firstMatch; _ = alert.waitForExistence(timeout: 5) }
        guard alert.exists else { note("PLAN-A failed: no Apple confirmation"); keep("s4a-no-alert"); return }
        note("S4a alert: \(alert.label)")
        mark("s4a-apple-confirm")
        pause(2)
        keep("s4a-apple-confirm")
        for label in ["Delete", "Allow"] where alert.buttons[label].exists {
            mark("s4a-apple-delete")
            alert.buttons[label].tap()
            break
        }
        pause(4)
        keep("s4a-after-delete")
        let cutoff = Calendar.current.date(byAdding: .day, value: -730, to: Date())!
        note("S4a: older originals still listed by the app: \(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Recently Deleted")).count > 0 ? "moved to Recently Deleted" : "unknown")")
        _ = cutoff
        note("PLAN-A ok")
    }

    /// S3, Plan B (M6 to M11): everything over 2 years old, the videos then the photos, to Other Files location >
    /// TidyAway Archive, held 8 s at the end.
    func testS3Archive() {
        launch(pro: false)
        waitForResults()
        guard chooseOlderPhotos("s3", videosFirst: true) else { return }
        copyToFolder("s3", folder: "TidyAway Archive", hold: 8)
    }

    /// S5, Plan B (not filmed): the archived originals leave Photos off camera, with the runner's own Photos access
    /// (PR #125's usage string, Ben's P2 B3 option c).
    func testS5RemoveOriginals() {
        removeOriginalsOffCamera()
    }

    /// S6 (M13, A2): Archive > Get back > the day > the hero cake, tapped by name > consent > Put back 1 item >
    /// Back in Photos, held 3 s.
    func testS6GetBack() {
        launch(pro: false)
        waitForResults()
        pause(2)
        openTab("Archive")
        pause(2)
        mark("s6-tap-get-back")
        tapIfPresent("archive-get-back")
        pause(3)
        let day = app.descendants(matching: .any)["archive-day"].firstMatch
        guard day.waitForExistence(timeout: 15) else { note("S6: no archive-day"); keep("s6-no-day"); return }
        mark("s6-get-back-list")
        keep("s6-get-back-list")
        pause(3)
        day.tap()
        pause(2.5)
        let hero = env["SENIORS_HERO"] ?? ""
        let byName = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "archived-", hero)).firstMatch
        let item = (!hero.isEmpty && byName.waitForExistence(timeout: 8)) ? byName
            : app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "archived-")).firstMatch
        note("S6 hero \(hero): found by name \(byName.exists)")
        guard item.waitForExistence(timeout: 10) else { note("S6: no archived item"); return }
        reveal(item)
        mark("s6-select-hero")
        item.tap()
        pause(1.5)
        let consent = app.switches["restore-consent"]
        if consent.waitForExistence(timeout: 8) {
            mark("s6-consent")
            tapSwitch(consent)
        } else { note("S6: missing restore-consent") }
        pause(3)
        keep("s6-ready")
        mark("s6-put-back")
        tapIfPresent("restore-go")
        let back = app.staticTexts["Back in Photos"]
        if back.waitForExistence(timeout: 120) {
            mark("s6-back-in-photos")
            pause(1)
            keep("s6-back-in-photos")
        } else {
            note("S6: no Back in Photos")
            keep("s6-end")
        }
        pause(4)
    }

    // MARK: AI spot (promo/ai-spot/capture-spec.md, rev B): AS-1, AS-2, AS-3. AS-7 reuses the H2 tests.

    /// Off camera, after seeding and before TidyAway's first look: the app's own read of every seeded receipt crop,
    /// run in this simulator (run 1: the macOS replica passed 3 files, fewer than 3 were filed as paperwork here, so
    /// no Receipts & documents group formed). Same 360-point PhotoKit picture, the same Vision requests and
    /// thresholds as PhotoInsights.swift / FreeUpGroups.swift at 0b5702c. Per source photo the crop that lands with
    /// the highest paper confidence is kept; every other crop is deleted with Apple's own delete (accepted off camera).
    func testAS0PaperCheck() {
        guard runnerPhotosAccess() else { note("papers: the runner has no Photos access"); return }
        var seedName: [String: String] = [:]
        for pair in (env["AISPOT_PAPERS"] ?? "").split(separator: ",") {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            if parts.count == 2 { seedName[parts[0]] = parts[1] }
        }
        guard !seedName.isEmpty else { note("papers: no AISPOT_PAPERS"); return }
        var found: [(asset: PHAsset, camera: String, seed: String)] = []
        PHAsset.fetchAssets(with: .image, options: nil).enumerateObjects { asset, _, _ in
            for resource in PHAssetResource.assetResources(for: asset) {
                if let seed = seedName[resource.originalFilename] {
                    found.append((asset, resource.originalFilename, seed))
                    break
                }
            }
        }
        note("papers found in Photos: \(found.count) of \(seedName.count)")
        var reads: [(asset: PHAsset, camera: String, seed: String, source: String, lands: Bool, score: Float)] = []
        for item in found.sorted(by: { $0.seed < $1.seed }) {
            let read = autoreleasepool { paperRead(item.asset) }
            // paper-r01a-w2.jpg -> r01
            let source = String(item.seed.dropFirst("paper-".count).prefix(3))
            reads.append((item.asset, item.camera, item.seed, source, read.lands, read.score))
            note("paper \(read.lands ? "LANDS" : "misses") \(item.camera) \(item.seed) \(read.detail)")
        }
        var keep = Set<String>()
        for (_, group) in Dictionary(grouping: reads, by: { $0.source }) {
            if let best = group.filter({ $0.lands }).max(by: { $0.score < $1.score }) { keep.insert(best.camera) }
        }
        note("papers kept: \(keep.count) sources: \(reads.filter { keep.contains($0.camera) }.map { "\($0.camera)=\($0.seed)" }.joined(separator: " "))")
        let drop = reads.filter { !keep.contains($0.camera) }.map(\.asset)
        guard !drop.isEmpty else { return }
        let gone = PromoBox()
        PHPhotoLibrary.shared().performChanges({ PHAssetChangeRequest.deleteAssets(drop as NSArray) }) { ok, error in
            gone.value = ok ? 1 : 0
            gone.done = true
            if let error { print("NOTE papers delete error: \(error)") }
        }
        let deadline = Date().addingTimeInterval(60)
        while !gone.done && Date() < deadline {
            tapSystemAlert(["Delete"])
            pause(0.5)
        }
        note("papers deleted off camera: \(drop.count), ok: \(gone.value == 1)")
        pause(2)
    }

    /// PhotoInsights.swift `read` + FreeUpGroups.swift `isPaperwork`, blurry and dark rules, on the runner.
    private func paperRead(_ asset: PHAsset) -> (lands: Bool, score: Float, detail: String) {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.isNetworkAccessAllowed = false
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        var image: UIImage?
        PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 360, height: 360),
                                              contentMode: .aspectFit, options: options) { picture, _ in image = picture }
        guard let picture = image?.cgImage else { return (false, 0, "unreadable") }
        let classify = VNClassifyImageRequest()
        let faces = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cgImage: picture).perform([classify, faces])
        let paper: Set<String> = ["receipt", "document", "printed_page", "checkbook"]
        let results = classify.results ?? []
        let labels = results.filter { $0.hasMinimumRecall(0.01, forPrecision: 0.9) }.map(\.identifier)
        let score = results.filter { paper.contains($0.identifier) }.map(\.confidence).max() ?? 0
        let faceCount = faces.results?.count ?? 0
        let sharp = paperSharpness(picture), light = paperBrightness(picture)
        let lands = !paper.isDisjoint(with: labels) && faceCount == 0 && sharp >= 40 && light >= 14
        let top = results.prefix(5).map { "\($0.identifier)=\(String(format: "%.2f", $0.confidence))" }.joined(separator: ",")
        let detail = "labels=\(labels.filter { paper.contains($0) || $0 == "ticket" }.sorted().joined(separator: ",")) faces=\(faceCount) sharp=\(Int(sharp)) light=\(Int(light)) score=\(String(format: "%.2f", score)) top=\(top)"
        return (lands, score, detail)
    }

    private func paperGrey(_ image: CGImage, _ side: Int) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: side * side)
        if let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                   space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) {
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return pixels
    }

    private func paperBrightness(_ image: CGImage) -> Double {
        let pixels = paperGrey(image, 32)
        return Double(pixels.reduce(0) { $0 + Int($1) }) / Double(pixels.count)
    }

    private func paperSharpness(_ image: CGImage) -> Double {
        let side = 128
        let pixels = paperGrey(image, side)
        var sum = 0.0, squares = 0.0, count = 0.0
        for y in 1..<(side - 1) {
            for x in 1..<(side - 1) {
                let at = y * side + x
                let value = Double(4 * Int(pixels[at]) - Int(pixels[at - 1]) - Int(pixels[at + 1]) - Int(pixels[at - side]) - Int(pixels[at + side]))
                sum += value
                squares += value * value
                count += 1
            }
        }
        let mean = sum / count
        return squares / count - mean * mean
    }

    /// Off camera, right before AS-7's banner take: the check-in time set to about 3-4 minutes from now. Run 1 set it
    /// 10 minutes ahead in H2 prep; the banner take then launched TidyAway seconds after that minute had begun, and
    /// the launch re-plans (EventPicker.notes keeps only notes still ahead, `when > now`), so the note was dropped.
    func testAS7SetTime() {
        launch(pro: true)
        waitForResults()
        pause(2)
        openTab("More")
        pause(1)
        tapIfPresent("more-checkins", scroll: true)
        pause(2)
        setTime(to: Date().addingTimeInterval(4 * 60))
        pause(1)
        keep("as7-time-set")
        app.terminate()
    }

    /// AS-1: Free up with Pro, scrolled until "Worth a look" sits in the upper third with Accidental shots and
    /// Receipts & documents fully visible. Held 3 s.
    func testAS1Shelf() {
        launch(pro: true)
        waitForResults()
        pause(3)
        mark("as1-free-up")
        keep("as1-free-up")
        let header = app.descendants(matching: .any)["shelf-1"].firstMatch
        let receipts = app.buttons["smart-expired"], accidental = app.buttons["smart-accidental"]
        for _ in 0..<6 {
            guard header.exists else {
                app.swipeUp(velocity: .slow)
                pause(1)
                continue
            }
            let window = app.windows.firstMatch.frame
            let target = window.minY + window.height * 0.18
            let delta = header.frame.minY - target
            if abs(delta) < 24 { break }
            // A held drag: moves the list by about `delta` points with no fling.
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: window.height * 0.62))
            let to = from.withOffset(CGVector(dx: 0, dy: -max(-window.height * 0.45, min(window.height * 0.45, delta))))
            from.press(forDuration: 0.15, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.6)
            pause(1.2)
        }
        let window = app.windows.firstMatch.frame
        note("AS-1 header y: \(header.exists ? Int(header.frame.minY) : -1) of \(Int(window.height)), header: \(header.exists ? header.label : "none")")
        note("AS-1 accidental: \(accidental.exists ? "\(accidental.label) y \(Int(accidental.frame.minY))-\(Int(accidental.frame.maxY))" : "none")")
        note("AS-1 receipts: \(receipts.exists ? "\(receipts.label) y \(Int(receipts.frame.minY))-\(Int(receipts.frame.maxY))" : "none")")
        let easyWin = app.staticTexts["Easy win: empty Recently Deleted"]
        note("AS-1 Recently Deleted card on screen: \(easyWin.exists && easyWin.frame.minY < window.maxY && easyWin.frame.maxY > window.minY ? "y \(Int(easyWin.frame.minY))" : "no")")
        let hero = app.descendants(matching: .any)["storage-score"].firstMatch
        note("AS-1 storage card: \(hero.exists ? "y \(Int(hero.frame.minY))-\(Int(hero.frame.maxY))" : "none")")
        mark("as1-shelf")
        keep("as1-shelf")
        pause(3.5)
    }

    /// AS-2: Receipts & documents, one receipt previewed with its info, Select all, sign-off, Delete, the second
    /// look, Delete anyway, Apple's dialog, and Delete: the seeded receipts really go (to Recently Deleted).
    func testAS2Receipts() {
        launch(pro: true)
        waitForResults()
        pause(2)
        let row = app.buttons["smart-expired"]
        reveal(row)
        guard row.exists else { note("AS-2: no Receipts & documents row"); keep("as2-no-row"); return }
        note("AS-2 row: \(row.label)")
        mark("as2-tap-receipts")
        row.tap()
        pause(2.5)
        mark("as2-list")
        keep("as2-list")
        pause(2)
        let preview = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "preview-")).firstMatch
        if preview.waitForExistence(timeout: 8) {
            note("AS-2 preview: \(preview.label)")
            preview.tap()
            pause(1.5)
            mark("as2-preview")
            keep("as2-preview")
            let facts = app.descendants(matching: .any)["preview-facts"].firstMatch
            note("AS-2 preview facts: \(facts.exists ? facts.label : "none")")
            pause(2)
            tapIfPresent("preview-info")
            pause(1.5)
            mark("as2-info")
            keep("as2-info")
            let lines = app.staticTexts.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty }
            note("AS-2 info: \(lines.joined(separator: " | "))")
            pause(2)
            tapIfPresent("preview-info-done")
            pause(1.2)
            mark("as2-info-closed")
            tapIfPresent("preview-done")
            pause(1.5)
        } else { note("AS-2: no preview button") }
        mark("as2-select-all")
        tapIfPresent("select-all")
        pause(1.5)
        mark("as2-signoff")
        tapIfPresent("signoff")
        pause(1.5)
        keep("as2-signoff")
        mark("as2-delete")
        tapIfPresent("delete-selected")
        let title = app.descendants(matching: .any)["backup-title"]
        if title.waitForExistence(timeout: 10) {
            mark("as2-card")
            note("AS-2 card: \(title.label)")
            let body = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Recently Deleted")).firstMatch
            note("AS-2 card body: \(body.exists ? body.label : "none")")
            for id in ["backup-have", "backup-missing"] {
                let line = app.descendants(matching: .any)[id].firstMatch
                note("AS-2 \(id): \(line.exists ? line.label : "none")")
            }
            keep("as2-card")
            pause(2.5)
            mark("as2-delete-anyway")
            tapIfPresent("backup-delete-anyway")
        } else { note("AS-2: no second look"); keep("as2-no-card") }
        var alert = springboard.alerts.firstMatch
        if !alert.waitForExistence(timeout: 10) { alert = app.alerts.firstMatch; _ = alert.waitForExistence(timeout: 4) }
        mark("as2-apple")
        note("AS-2 Apple dialog: \(alert.exists ? alert.label : "none"); buttons: \(alert.exists ? alert.buttons.allElementsBoundByIndex.map(\.label).joined(separator: " / ") : "")")
        pause(0.8)
        keep("as2-apple")
        pause(2.2)
        var allowed = false
        for label in ["Delete", "Allow"] where alert.exists && alert.buttons[label].exists {
            mark("as2-allowed")
            alert.buttons[label].tap()
            allowed = true
            break
        }
        note("AS-2 allowed: \(allowed)")
        pause(4)
        keep("as2-after")
        let after = app.staticTexts.allElementsBoundByIndex.prefix(12).map(\.label).filter { !$0.isEmpty }
        note("AS-2 after: \(after.joined(separator: " | "))")
        pause(2)
    }

    /// AS-3: Large videos, the three memory videos ticked by name (toast, graduation, anniversary) 1.8 s apart,
    /// sign-off, Delete, "3 of these aren't backed up" held, Copy first. Nothing is deleted.
    func testAS3SecondLook() {
        launch(pro: true)
        waitForResults()
        pause(2)
        let videos = app.buttons["row-videos"]
        reveal(videos)
        guard videos.exists else { note("AS-3: no large videos row"); keep("as3-no-row"); return }
        note("AS-3 row: \(videos.label)")
        mark("as3-tap-large-videos")
        videos.tap()
        pause(2.5)
        mark("as3-list")
        keep("as3-list")
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier != %@", "select-", "select-all"))
        _ = rows.firstMatch.waitForExistence(timeout: 10)
        note("AS-3 list order: \((0..<min(rows.count, 8)).map { rows.element(boundBy: $0).label }.joined(separator: " | "))")
        pause(2)
        let fallback = selectable()
        for (index, key) in ["AISPOT_TOAST", "AISPOT_GRADUATION", "AISPOT_ANNIVERSARY"].enumerated() {
            let name = env[key] ?? ""
            var item = app.buttons.matching(NSPredicate(format: "label == %@", "Select \(name)")).firstMatch
            if name.isEmpty || !item.exists {
                note("AS-3: \(key) \(name) not found by name; using row \(index + 1)")
                guard index < fallback.count else { continue }
                item = fallback[index]
            }
            mark("as3-tick-\(index + 1)")
            item.tap()
            note("AS-3 tick \(index + 1): \(name)")
            pause(1.8)
        }
        mark("as3-signoff")
        tapIfPresent("signoff")
        pause(1.5)
        keep("as3-signoff")
        mark("as3-delete")
        tapIfPresent("delete-selected")
        let title = app.descendants(matching: .any)["backup-title"]
        guard title.waitForExistence(timeout: 10) else { note("AS-3: no second look"); keep("as3-no-card"); return }
        mark("as3-card")
        note("AS-3 card: \(title.label)")
        let body = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Recently Deleted")).firstMatch
        note("AS-3 card body: \(body.exists ? body.label : "none")")
        for id in ["backup-have", "backup-missing"] {
            let line = app.descendants(matching: .any)[id].firstMatch
            note("AS-3 \(id): \(line.exists ? line.label : "none")")
        }
        keep("as3-card")
        pause(2.8)
        mark("as3-copy-first")
        tapIfPresent("backup-copy-first")
        pause(3)
        mark("as3-basket")
        keep("as3-basket")
        pause(2)
    }

    /// The larger-text take (board question 7): the same screens at a larger Dynamic Type size. Kept only if every
    /// screen still fits; the screenshots decide.
    func testSXLargerText() {
        app = XCUIApplication()
        app.launchArguments += ["--skip-welcome", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXL"]
        app.launch()
        waitForResults()
        app.swipeDown(velocity: .fast)
        mark("sx-free-up")
        pause(4)
        keep("sx-free-up")
        for index in 0..<3 {
            app.swipeUp(velocity: .slow)
            pause(3)
            keep("sx-free-up-\(index)")
        }
        let duplicates = app.buttons["row-duplicates"]
        reveal(duplicates)
        if duplicates.exists {
            duplicates.tap()
            pause(2)
            mark("sx-duplicates")
            pause(3)
            keep("sx-duplicates")
            app.navigationBars.buttons.element(boundBy: 0).tap()
            pause(1.5)
        }
        openTab("Archive")
        pause(2)
        mark("sx-archive")
        pause(3)
        keep("sx-archive")
        tapIfPresent("archive-get-back")
        pause(2.5)
        mark("sx-get-back")
        keep("sx-get-back")
        let day = app.descendants(matching: .any)["archive-day"].firstMatch
        if day.waitForExistence(timeout: 8) {
            day.tap()
            pause(2.5)
            mark("sx-get-back-day")
            keep("sx-get-back-day")
        }
        pause(2)
    }

    // MARK: Seniors helpers

    /// Archive > Move out > Filter "Over 2 years old" > Add all > Next: the copy screen with every destination.
    private func chooseOlderPhotos(_ scene: String, videosFirst: Bool = false) -> Bool {
        pause(1.5)
        openTab("Archive")
        pause(2.5)
        mark("\(scene)-archive-tab")
        keep("\(scene)-archive-tab")
        tapIfPresent("archive-move-out")
        pause(1)
        tapIfPresent("archive-filter", scroll: true)
        pause(2)
        if videosFirst && chooseKind("Videos", scene) {
            let showVideos = app.buttons["Show matching videos"]
            if showVideos.waitForExistence(timeout: 8) {
                reveal(showVideos)
                showVideos.tap()
                pause(3)
                let addVideos = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Add all")).firstMatch
                if addVideos.waitForExistence(timeout: 20) {
                    reveal(addVideos)
                    note("\(scene) add videos: \(addVideos.label)")
                    mark("\(scene)-add-videos")
                    addVideos.tap()
                    pause(2)
                    keep("\(scene)-videos-added")
                } else { note("\(scene): missing Add all for videos") }
            } else { note("\(scene): missing Show matching videos") }
            _ = chooseKind("All photos", scene)
        }
        let show = app.buttons["Show matching photos"]
        guard show.waitForExistence(timeout: 8) else { note("\(scene): missing Show matching photos"); return false }
        show.tap()
        pause(3)
        let addAll = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Add all")).firstMatch
        guard addAll.waitForExistence(timeout: 20) else { note("\(scene): missing Add all"); return false }
        reveal(addAll)
        note("\(scene) add: \(addAll.label)")
        addAll.tap()
        pause(1.5)
        let next = app.buttons["archive-next"]
        reveal(next)
        note("\(scene) next: \(next.exists ? next.label : "none")")
        mark("\(scene)-selection")
        pause(4)
        keep("\(scene)-selection")
        tapIfPresent("archive-next")
        pause(2.5)
        mark("\(scene)-copy-to")
        pause(5)
        keep("\(scene)-copy-to")
        return true
    }

    /// The filter's Kind picker (a menu): opens it and picks `kind`. True when the menu item was there.
    private func chooseKind(_ kind: String, _ scene: String) -> Bool {
        let picker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Kind")).firstMatch
        guard picker.waitForExistence(timeout: 5) else { note("\(scene): no Kind picker"); return false }
        reveal(picker)
        mark("\(scene)-kind-\(kind)")
        picker.tap()
        pause(1.2)
        let inMenu = app.collectionViews.buttons[kind]
        let option = inMenu.waitForExistence(timeout: 3) ? inMenu : app.buttons.matching(NSPredicate(format: "label == %@", kind)).element(boundBy: 0)
        guard option.exists else { note("\(scene): no \(kind) in the Kind menu"); keep("\(scene)-no-kind"); return false }
        option.tap()
        pause(1.5)
        note("\(scene) kind: \(picker.exists ? picker.label : kind)")
        return true
    }

    /// The runner's own full Photos access: asks once (Apple's prompt, accepted off camera) and waits for it.
    private func runnerPhotosAccess() -> Bool {
        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        // With its own Photos usage string (PR #125) the runner can ask, and accept Apple's prompt off camera.
        // A simctl grant alone left it "not determined" (seniors run 1).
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
        return status == .authorized
    }

    /// From the copy screen: Other Files location > On My iPhone > <folder>, then consent, Copy and the completion.
    private func copyToFolder(_ scene: String, folder: String, hold: Double) {
        let files = app.buttons["Other Files location"]
        reveal(files)
        guard files.exists else { note("\(scene): no Other Files location tile"); keep("\(scene)-no-files-tile"); return }
        mark("\(scene)-tap-files")
        files.tap()
        pause(2.5)
        let choose = app.buttons["Choose archive folder in Files"]
        reveal(choose)
        if choose.exists { choose.tap() } else { note("\(scene): missing Choose archive folder in Files") }
        note("\(scene) folder picked: \(pickFilesFolder(folder))")
        _ = finishCopy(scene, hold: hold)
    }

    /// Folder ready, consent, Copy, then "N copied and checked" held. True when the completion screen appeared.
    private func finishCopy(_ scene: String, hold: Double) -> Bool {
        let ready = app.descendants(matching: .any)["folder-ready"]
        _ = ready.waitForExistence(timeout: 30)
        mark("\(scene)-folder-ready")
        pause(3)
        keep("\(scene)-folder-ready")
        let consent = app.buttons["archive-consent"]
        guard consent.waitForExistence(timeout: 15) else { note("\(scene): missing archive-consent"); keep("\(scene)-no-consent"); return false }
        reveal(consent)
        mark("\(scene)-consent")
        consent.tap()
        pause(2)
        keep("\(scene)-consent")
        mark("\(scene)-copy")
        tapIfPresent("archive-copy")
        let title = app.staticTexts["completion-title"]
        guard title.waitForExistence(timeout: 900) else { note("\(scene): no completion screen"); keep("\(scene)-no-completion"); return false }
        note("\(scene) completion: \(title.label)")
        mark("\(scene)-copied-and-checked")
        pause(hold)
        keep("\(scene)-completion")
        app.swipeUp(velocity: .slow)
        pause(3)
        mark("\(scene)-completion-lower")
        keep("\(scene)-completion-lower")
        pause(2)
        return true
    }

    /// In Apple's folder picker: … > Connect to Server, the runner's share, a registered user, then the share's
    /// "TidyAway Archive" folder and Open. Notes the exact step if anything is missing.
    private func connectToShare(host: String, user: String, pass: String) -> Bool {
        let hosts = [app!, XCUIApplication(bundleIdentifier: "com.apple.DocumentManagerUICore.Service")]
        func find(_ labels: [String], timeout: TimeInterval) -> XCUIElement? {
            let deadline = Date().addingTimeInterval(timeout)
            repeat {
                for host in hosts {
                    for label in labels {
                        for element in [host.buttons[label], host.cells[label], host.staticTexts[label], host.menuItems[label]]
                        where element.exists && element.isHittable { return element }
                        let cell = host.cells.containing(.staticText, identifier: label).firstMatch
                        if cell.exists && cell.isHittable { return cell }
                    }
                }
                pause(0.5)
            } while Date() < deadline
            return nil
        }
        func field(_ hints: [String]) -> XCUIElement? {
            for host in hosts {
                for hint in hints {
                    for element in [host.textFields[hint], host.secureTextFields[hint]] where element.exists { return element }
                }
            }
            for host in hosts where host.textFields.firstMatch.exists { return host.textFields.firstMatch }
            return nil
        }
        func fail(_ step: String) -> Bool {
            note("PLAN-A failed: \(step)")
            keep("s4a-fail-\(step.replacingOccurrences(of: " ", with: "-"))")
            for (index, host) in hosts.enumerated() {
                let tree = XCTAttachment(string: String(host.debugDescription.prefix(60000)))
                tree.name = "s4a-tree-\(index)"
                tree.lifetime = .keepAlways
                add(tree)
            }
            if let cancel = find(["Cancel"], timeout: 2) { cancel.tap() }
            return false
        }
        pause(2.5)
        keep("s4a-picker")
        if find(["Connect to Server"], timeout: 2) == nil {
            if let browse = find(["Browse"], timeout: 4) { browse.tap(); pause(1.5) }
            guard let more = find(["More", "ellipsis", "ellipsis.circle", "Show More"], timeout: 8) else { return fail("no More menu") }
            more.tap()
            pause(1.5)
        }
        guard let connect = find(["Connect to Server"], timeout: 8) else { return fail("no Connect to Server") }
        connect.tap()
        pause(2)
        guard let address = field(["Server", "server", "smb://"]) else { return fail("no server field") }
        address.tap()
        address.typeText("smb://\(host)")
        pause(1)
        keep("s4a-server")
        guard let go = find(["Connect", "Next"], timeout: 5) else { return fail("no Connect button") }
        go.tap()
        pause(4)
        if let registered = find(["Registered User"], timeout: 15) { registered.tap(); pause(1) }
        guard let name = field(["Name", "User", "Username"]) else { return fail("no name field") }
        name.tap()
        name.typeText(user)
        var secret: XCUIElement?
        for host in hosts where host.secureTextFields.firstMatch.exists { secret = host.secureTextFields.firstMatch }
        guard let password = secret else { return fail("no password field") }
        password.tap()
        password.typeText(pass)
        guard let next = find(["Next", "Connect"], timeout: 5) else { return fail("no Next after sign-in") }
        next.tap()
        pause(5)
        keep("s4a-connected")
        if let share = find(["TidyAwayShare"], timeout: 30) { share.tap(); pause(2.5) } else { return fail("share not listed") }
        guard let folder = find(["TidyAway Archive"], timeout: 15) else { return fail("no TidyAway Archive folder on the share") }
        folder.tap()
        pause(2.5)
        keep("s4a-in-folder")
        guard let open = find(["Open"], timeout: 8) else { return fail("no Open") }
        mark("s4a-files-open")
        open.tap()
        return true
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
        guard runnerPhotosAccess() else { note("runner has no Photos access; originals not removed"); return }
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
