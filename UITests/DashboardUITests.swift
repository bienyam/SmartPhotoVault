import XCTest

final class DashboardUITests: XCTestCase {
    // CI runs this once before the unit/integration suite to initialize PhotoKit's
    // authorization through the real consent UI, not only the simulator TCC preset.
    func testPrepareFullPhotoAccess() {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .photos)
        app.launchArguments += ["--skip-welcome"]
        app.launch()
        let start = app.buttons["free-up-space"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertFalse(springboard.alerts.firstMatch.exists, "Opening the app must not request Photos access.")
        start.tap()
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: 10) else {
            XCTFail("Expected the Photos consent dialog after tapping Free up space.")
            return
        }
        let labels = ["Allow Full Access", "Allow Access to All Photos"]
        guard let allow = labels.map({ alert.buttons[$0] }).first(where: { $0.exists }) else {
            XCTFail("Full-access choice missing: \(alert.debugDescription)")
            return
        }
        allow.tap()
        XCTAssertTrue(app.buttons["check-again"].waitForExistence(timeout: 90), "The check should finish.")
        XCTAssertTrue(app.buttons["row-duplicates"].exists)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Authorized Free up results"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.terminate()
    }

    func testAuthorizedLibraryScanReviewsRealResources() {
        let app = XCUIApplication()
        app.launchArguments += ["--skip-welcome"]
        app.launch()
        let again = app.buttons["check-again"]
        let start = app.buttons["free-up-space"]
        XCTAssertTrue(again.waitForExistence(timeout: 15) || start.exists)
        if again.exists { again.tap() } else { start.tap() }
        XCTAssertTrue(app.buttons["check-again"].waitForExistence(timeout: 90), "The check should finish.")
        let duplicates = app.buttons["row-duplicates"]
        guard duplicates.waitForExistence(timeout: 5) else {
            XCTFail("Real Photos scan did not produce results: \(app.debugDescription)")
            return
        }
        reveal(duplicates, in: app)
        duplicates.tap()
        XCTAssertTrue(app.navigationBars["Duplicates"].waitForExistence(timeout: 10))
        let fixture = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "SPV-test-")).firstMatch
        XCTAssertTrue(fixture.waitForExistence(timeout: 5), "Expected actual simulator-library fixture files in review.")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Real Photos duplicate scan"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.terminate()
    }

    func testDeniedPhotosAccessShowsSettings() {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .photos)
        app.launchArguments += ["--skip-welcome"]
        app.launch()
        let start = app.buttons["free-up-space"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        start.tap()
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 10), "Photo access should be requested only after Free up space is tapped.")
        let curlyApostrophe = alert.buttons["Don’t Allow"]
        let straightApostrophe = alert.buttons["Don't Allow"]
        if curlyApostrophe.exists { curlyApostrophe.tap() }
        else if straightApostrophe.exists { straightApostrophe.tap() }
        else { XCTFail("Expected a deny-access button: \(alert.debugDescription)"); return }
        XCTAssertTrue(app.buttons["Open Settings"].waitForExistence(timeout: 10))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Denied photo permission"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.terminate()
    }

    func testFreeUpLeadsWithOneAction() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Storage full? Get your camera back."].exists || app.staticTexts["hero-bytes"].exists)
        XCTAssertTrue(app.buttons["free-up-space"].exists || app.buttons["check-again"].exists,
                      "One action leads: start a check, or check again after a saved one.")
        XCTAssertEqual(app.tabBars.buttons.count, 4)
    }

    /// Memories 1.1: Memories is second in the bar, Free up is still the tab the app opens on, and the
    /// other tabs keep their places.
    func testFreeUpIsStillTheLaunchTabAndMemoriesIsSecond() {
        let app = launch()
        let tabs = app.tabBars.buttons
        XCTAssertEqual((0..<tabs.count).map { tabs.element(boundBy: $0).label }, ["Free up", "Memories", "Archive", "More"])
        XCTAssertTrue(tabs["Free up"].isSelected)
    }

    /// Set up a child: Continue waits for a name, "Find them for me" is only a "Coming later" note.
    func testAddChildAsksNameThenHowToFindPhotos() {
        let app = launchWithSamples()
        app.tabBars.buttons["Memories"].tap()
        let add = app.buttons["memory-add-child"]
        reveal(add, in: app)
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        XCTAssertTrue(app.staticTexts["Who is this page for?"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["child-continue"].isEnabled, "Continue waits for a name.")
        let name = app.textFields["child-name"]
        name.tap()
        name.typeText("Abby")
        app.buttons["child-continue"].tap()
        XCTAssertTrue(app.staticTexts["How should TidyAway find Abby's photos?"].waitForExistence(timeout: 5))
        app.buttons["child-find-later"].tap()
        XCTAssertTrue(app.staticTexts["Coming in a later version, after a legal review."].waitForExistence(timeout: 3))
        keepScreenshot(of: app, named: "Memories set up a child")
        app.buttons["child-setup-close"].tap()
    }

    /// The sample family: Abby's card opens her page, and a suggested milestone opens the review.
    func testChildPageAndMilestoneReview() {
        let app = XCUIApplication()
        app.launchArguments += ["--skip-welcome", "--demo-memories", "--ui-fast"]
        app.launch()
        app.tabBars.buttons["Memories"].tap()
        let abby = app.descendants(matching: .any)["memory-child-sample-abby"]
        XCTAssertTrue(abby.waitForExistence(timeout: 10))
        abby.tap()
        XCTAssertTrue(app.descendants(matching: .any)["vault"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Milestones"].exists)
        keepScreenshot(of: app, named: "Memories child page")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let suggestion = app.buttons["memory-suggestion"]
        if suggestion.waitForExistence(timeout: 5) {
            suggestion.tap()
            XCTAssertTrue(app.buttons["milestone-confirm"].waitForExistence(timeout: 5) || app.buttons["suggestion-confirm"].exists)
            keepScreenshot(of: app, named: "Memories suggestion")
        }
    }

    /// Save to my drive offers every place the Archive tab does (hard rule: never drop a destination).
    func testSaveToMyDriveOffersEveryDestination() {
        let app = XCUIApplication()
        app.launchArguments += ["--skip-welcome", "--demo-memories", "--ui-fast"]
        app.launch()
        app.tabBars.buttons["Memories"].tap()
        XCTAssertTrue(openFirstYear(in: app), "A year page opens.")
        let save = app.buttons["group-save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        XCTAssertTrue(app.navigationBars["Save to my drive"].waitForExistence(timeout: 5))
        for id in ["drive", "google", "iCloud", "other", "home", "shared"] {
            let row = app.buttons["save-where-\(id)"]
            reveal(row, in: app)
            XCTAssertTrue(row.exists, "\(id) must be offered.")
        }
        XCTAssertFalse(app.buttons["save-go"].isEnabled, "Nothing is saved until a place is chosen and the sign-off is ticked.")
        keepScreenshot(of: app, named: "Memories save")
    }

    /// Hard rule guard for 2.0: More keeps every row it had in 1.0.1.
    func testMoreKeepsEveryRowAfterMemories() {
        let app = launch()
        app.tabBars.buttons["More"].tap()
        for id in ["more-pro", "more-checkins", "more-insights", "more-activity", "more-places", "more-tips", "more-appearance",
                   "more-help", "more-privacy", "more-contact", "more-rate", "more-version"] {
            let row = app.descendants(matching: .any)[id]
            reveal(row, in: app)
            XCTAssertTrue(row.exists, "\(id) must stay in More.")
        }
    }

    /// On Free, a second child is part of Pro: the half sheet opens, nothing else.
    func testSecondChildShowsProSheetOnFree() {
        let app = XCUIApplication()
        app.launchArguments += ["--skip-welcome", "--demo-memories", "--ui-fast"]
        app.launch()
        app.tabBars.buttons["Memories"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["memory-child-sample-abby"].waitForExistence(timeout: 10))
        app.buttons["memories-add"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["pro-sheet-title"].waitForExistence(timeout: 5), "The Pro half sheet opens.")
        XCTAssertFalse(app.staticTexts["Who is this page for?"].exists)
    }

    /// With Pro, the same button opens Set up a child.
    func testSecondChildOpensWithPro() {
        let app = XCUIApplication()
        app.launchArguments += ["--skip-welcome", "--demo-memories", "--pro", "--ui-fast"]
        app.launch()
        app.tabBars.buttons["Memories"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["memory-child-sample-abby"].waitForExistence(timeout: 10))
        app.buttons["memories-add"].tap()
        XCTAssertTrue(app.staticTexts["Who is this page for?"].waitForExistence(timeout: 5))
    }

    /// A suggestion can be confirmed, renamed or turned down, and says why it was suggested.
    func testSuggestionCanBeKeptRenamedOrSkipped() {
        let app = XCUIApplication()
        app.launchArguments += ["--skip-welcome", "--demo-memories", "--ui-fast"]
        app.launch()
        app.tabBars.buttons["Memories"].tap()
        let card = app.buttons["memory-suggestion"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        let confirm = app.buttons["milestone-confirm"].exists ? app.buttons["milestone-confirm"] : app.buttons["suggestion-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Why this one'")).firstMatch.exists
                      || app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Why this one'")).firstMatch.exists)
        app.buttons["Rename"].tap()
        XCTAssertTrue(app.staticTexts["What would you call it?"].waitForExistence(timeout: 5))
        app.buttons["Back"].tap()
        app.buttons["Not this one"].tap()
        XCTAssertTrue(app.staticTexts["Okay, not this one"].waitForExistence(timeout: 5))
    }

    func testMemoriesYearsOpenWithStatusMarks() {
        let app = launchWithSamples()
        app.tabBars.buttons["Memories"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["memories-home"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Where a memory lives, at a glance"].exists)
        XCTAssertTrue(openFirstYear(in: app), "A year page opens.")
        keepScreenshot(of: app, named: "Memories year")
    }

    /// Opens the first year card on Memories and waits for its page. The home may still be finishing its
    /// first read of the sample data when the card appears, which can swallow a tap, so it waits until the
    /// card can be tapped and taps once more if the page didn't open (seen once in CI on unchanged code).
    @discardableResult
    func openFirstYear(in app: XCUIApplication) -> Bool {
        let year = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'memory-year-'")).firstMatch
        guard year.waitForExistence(timeout: 10) else { return false }
        let page = app.descendants(matching: .any)["memory-filter"]
        for _ in 0..<2 {
            let hittable = NSPredicate(format: "isHittable == true")
            _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: hittable, object: year)], timeout: 5)
            if year.exists && year.isHittable { year.tap() }
            if page.waitForExistence(timeout: 10) { return true }
        }
        return false
    }

    func testSampleDuplicateReview() {
        let app = launchWithSamples()
        reveal(app.buttons["row-duplicates"], in: app)
        app.buttons["row-duplicates"].tap()
        XCTAssertTrue(app.navigationBars["Duplicates"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["kept-sample-1"].exists, "The copy to keep is listed, not selectable.")
        XCTAssertTrue(app.staticTexts["Keeping this one"].exists)
        XCTAssertTrue(app.buttons["select-sample-2"].exists)
        XCTAssertFalse(app.buttons["select-sample-4"].exists, "A Live Photo with different motion is not a duplicate.")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Sample duplicate review"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testDuplicateRemovalNeedsSelectionAndSignOff() {
        let app = launchWithSamples()
        reveal(app.buttons["row-duplicates"], in: app)
        app.buttons["row-duplicates"].tap()
        XCTAssertTrue(app.navigationBars["Duplicates"].waitForExistence(timeout: 5))
        // D3: every extra exact copy arrives ticked; the copy that stays and favorites never are.
        let delete = app.buttons["delete-selected"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "Exact copies arrive ticked.")
        XCTAssertFalse(delete.isEnabled, "Removal stays off until the user signs off.")
        let extra = app.buttons["select-sample-2"]
        XCTAssertTrue(extra.label.hasPrefix("Selected"), extra.label)
        XCTAssertFalse(app.buttons["select-sample-1"].exists, "The copy that stays can't be ticked.")
        // Any copy can be unticked, and ticked again.
        extra.tap()
        XCTAssertTrue(app.buttons["select-sample-2"].label.hasPrefix("Select "))
        app.buttons["select-sample-2"].tap()
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        app.buttons["signoff"].tap()
        XCTAssertTrue(delete.isEnabled)
        delete.tap()
        XCTAssertTrue(app.staticTexts["Sample data. Nothing was removed."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["backup-title"].exists, "Duplicates skip the backup check: the kept copy stays.")
        XCTAssertFalse(delete.isEnabled, "Each removal needs a fresh sign-off.")
    }

    func testCategoryRemovalNeedsSelectionAndSignOff() {
        let app = launchWithSamples()
        reveal(app.buttons["row-screenshots"], in: app)
        app.buttons["row-screenshots"].tap()
        XCTAssertTrue(app.navigationBars["Screenshots"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["delete-selected"].exists, "Nothing is selected for you.")
        XCTAssertFalse(app.descendants(matching: .any)["kept-sample-1"].exists || app.buttons["select-sample-1"].exists, "Only screenshots are listed.")
        let pick = app.buttons["select-sample-6"]
        XCTAssertTrue(pick.waitForExistence(timeout: 5))
        pick.tap()
        let delete = app.buttons["delete-selected"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        XCTAssertFalse(delete.isEnabled, "Delete stays off until the sign-off is checked.")
        app.buttons["signoff"].tap()
        XCTAssertTrue(delete.isEnabled)
        delete.tap()
        // Only a screenshot is picked, so the "not backed up" check doesn't ask, though it has no copy.
        XCTAssertTrue(app.staticTexts["Sample data. Nothing was removed."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["backup-title"].exists, "Screenshots skip the backup check.")
    }

    // MARK: - 1.0.1 round 2: the "not backed up" check

    func testDeletingItemsThatAreNotBackedUpAsksFirstAndDeleteAnywayGoesOn() {
        let app = launchWithSamples()
        let videos = app.buttons["row-videos"]
        reveal(videos, in: app)
        videos.tap()
        XCTAssertTrue(app.navigationBars["Large videos"].waitForExistence(timeout: 5))
        app.buttons["select-all"].tap()
        let delete = app.buttons["delete-selected"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["backup-title"].exists, "The alert comes only after the sign-off and Delete.")
        app.buttons["signoff"].tap()
        delete.tap()
        let title = app.staticTexts["backup-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Some selected videos have no verified archive copy.")
        XCTAssertEqual(title.label, "2 of these aren't backed up")
        XCTAssertTrue(app.descendants(matching: .any)["backup-have"].firstMatch.label.contains("0 backed up"))
        XCTAssertTrue(app.descendants(matching: .any)["backup-missing"].firstMatch.label.contains("2 not backed up"))
        XCTAssertTrue(app.buttons["backup-copy-first"].exists)
        XCTAssertFalse(app.staticTexts["Sample data. Nothing was removed."].exists, "Nothing has been handed to Photos yet.")
        keepScreenshot(of: app, named: "Backup alert")
        app.buttons["backup-delete-anyway"].tap()
        XCTAssertTrue(app.staticTexts["Sample data. Nothing was removed."].waitForExistence(timeout: 5),
                      "Delete anyway goes on to the delete itself.")
        XCTAssertFalse(app.staticTexts["backup-title"].exists)
        // No "don't ask again": the same delete asks again.
        app.buttons["signoff"].tap()
        delete.tap()
        XCTAssertTrue(app.staticTexts["backup-title"].waitForExistence(timeout: 5), "It asks every time.")
    }

    func testCopyFirstSendsTheItemsToArchiveAndDeletesNothing() {
        let app = launchWithSamples()
        let videos = app.buttons["row-videos"]
        reveal(videos, in: app)
        videos.tap()
        XCTAssertTrue(app.navigationBars["Large videos"].waitForExistence(timeout: 5))
        app.buttons["select-sample-11"].tap()
        let delete = app.buttons["delete-selected"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        app.buttons["signoff"].tap()
        delete.tap()
        let copy = app.buttons["backup-copy-first"]
        XCTAssertTrue(copy.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["backup-title"].label, "This one isn't backed up")
        copy.tap()
        let summary = app.staticTexts["copy-summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 10), "Copy first opens Archive on its copy screen.")
        XCTAssertTrue(summary.label.hasPrefix("1 item"), summary.label)
        XCTAssertFalse(app.staticTexts["Sample data. Nothing was removed."].exists, "Nothing was handed to Photos.")
        keepScreenshot(of: app, named: "Copy first in Archive")
    }

    func testTappingOutsideTheBackupAlertCancelsAndDeletesNothing() {
        let app = launchWithSamples()
        let videos = app.buttons["row-videos"]
        reveal(videos, in: app)
        videos.tap()
        XCTAssertTrue(app.navigationBars["Large videos"].waitForExistence(timeout: 5))
        app.buttons["select-all"].tap()
        let delete = app.buttons["delete-selected"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        app.buttons["signoff"].tap()
        delete.tap()
        let title = app.staticTexts["backup-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        // Above the card, on the dimmed list.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        let closed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: title)
        wait(for: [closed], timeout: 5)
        XCTAssertFalse(app.staticTexts["Sample data. Nothing was removed."].exists, "Nothing was handed to Photos.")
        XCTAssertFalse(app.staticTexts["copy-summary"].exists, "Nothing was sent to Archive either.")
        XCTAssertTrue(app.navigationBars["Large videos"].waitForExistence(timeout: 5), "Still on the list.")
        XCTAssertTrue(delete.exists)
    }

    // MARK: - Dev round item 5: Make smaller straight from Large videos

    func testMakeSmallerFromLargeVideosOpensTheProSheetForFreeUsers() {
        let app = launchWithSamples()
        let videos = app.buttons["row-videos"]
        reveal(videos, in: app)
        videos.tap()
        XCTAssertTrue(app.navigationBars["Large videos"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["make-selected-smaller"].exists, "Nothing is selected yet.")
        app.buttons["select-all"].tap()
        let make = app.buttons["make-selected-smaller"]
        XCTAssertTrue(make.waitForExistence(timeout: 5))
        XCTAssertTrue(make.label.hasPrefix("Make"), make.label)
        XCTAssertTrue(app.buttons["delete-selected"].exists, "Delete and Archive instead are still there.")
        XCTAssertTrue(app.buttons["archive-selected"].exists)
        make.tap()
        XCTAssertTrue(app.staticTexts["pro-sheet-title"].waitForExistence(timeout: 5), "Free users see the Pro half sheet.")
        XCTAssertFalse(app.otherElements["shrink-sheet"].exists)
    }

    func testMakeSmallerSheetShowsLevelsAndWaitsForTheSignOff() {
        let app = XCUIApplication()
        app.launchArguments += ["--skip-welcome", "--demo", "--pro"]
        app.launch()
        XCTAssertTrue(app.buttons["row-duplicates"].waitForExistence(timeout: 15))
        let videos = app.buttons["row-videos"]
        reveal(videos, in: app)
        videos.tap()
        XCTAssertTrue(app.navigationBars["Large videos"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["videos-make-smaller"].exists, "Make smaller for archived videos is still in the toolbar.")
        app.buttons["select-all"].tap()
        let make = app.buttons["make-selected-smaller"]
        XCTAssertTrue(make.waitForExistence(timeout: 5))
        make.tap()
        let go = app.buttons["shrink-go"]
        XCTAssertTrue(go.waitForExistence(timeout: 5), "Pro opens the Make smaller sheet.")
        for level in ["high", "medium", "small"] {
            let row = app.buttons["shrink-level-\(level)"]
            XCTAssertTrue(row.exists, level)
            XCTAssertTrue(row.label.contains("about") || row.label.contains("won't get smaller"), row.label)
        }
        XCTAssertTrue(app.buttons["shrink-where-change"].exists, "Where the originals go is on the sheet.")
        XCTAssertFalse(go.isEnabled, "No destination and no sign-off yet: nothing can start.")
        XCTAssertFalse(app.buttons["shrink-consent"].exists, "The sign-off comes once a destination is ready.")
        keepScreenshot(of: app, named: "Make smaller sheet")
        app.buttons["Close"].tap()
        XCTAssertTrue(app.navigationBars["Large videos"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["shrink-pill"].exists, "Nothing started.")
    }

    // MARK: - 1.0.1 round 2: Worth a look as picture cards

    func testWorthALookGroupsArePictureCardsWithTheSameGating() {
        let app = launchWithSamples()
        openSmartClean(app)
        let card = app.buttons["smart-screenshots"]
        reveal(card, in: app)
        XCTAssertTrue(card.exists)
        XCTAssertTrue(card.label.contains("Screenshots, read"), card.label)
        XCTAssertTrue(card.label.contains("Pro"), "The PRO badge is on the card. \(card.label)")
        XCTAssertTrue(card.label.contains("screenshots"), "Size and count are on the card. \(card.label)")
        XCTAssertGreaterThanOrEqual(card.frame.height, 95, "Worth a look groups stay picture cards (96 points, give or take rounding).")
        keepScreenshot(of: app, named: "Smart clean cards")
        // Locked: the half sheet, exactly as before.
        card.tap()
        XCTAssertTrue(app.staticTexts["pro-sheet-title"].waitForExistence(timeout: 5))
        app.buttons["pro-sheet-not-now"].tap()
        // A free tile opens its list.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let more = app.buttons["row-more"]
        reveal(more, in: app)
        XCTAssertFalse(more.label.contains("Pro"))
        more.tap()
        XCTAssertTrue(app.navigationBars["More types"].waitForExistence(timeout: 5))
    }

    func testEveryFreeUpRowOpens() {
        let app = launchWithSamples()
        let rows = ["row-videos": "Large videos", "row-duplicates": "Duplicates",
                    "row-screenshots": "Screenshots", "row-live": "Live Photos", "row-more": "More types"]
        let order = ["row-duplicates", "row-screenshots", "row-videos", "row-live", "row-more"]
        for (id, title) in rows.sorted(by: { order.firstIndex(of: $0.key)! < order.firstIndex(of: $1.key)! }) {
            reveal(app.buttons[id], in: app)
            app.buttons[id].tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), "\(id) should open \(title)")
            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: 5))
        }
        // Look-alikes is Pro: without it the tile shows the badge and opens the half sheet.
        let looks = app.buttons["row-lookalikes"]
        reveal(looks, in: app)
        XCTAssertTrue(looks.label.contains("Pro"), looks.label)
        looks.tap()
        XCTAssertTrue(app.staticTexts["pro-sheet-title"].waitForExistence(timeout: 5))
        app.buttons["pro-sheet-not-now"].tap()
        reveal(app.buttons["row-more"], in: app)
        app.buttons["row-more"].tap()
        XCTAssertTrue(app.buttons["category-bursts"].waitForExistence(timeout: 5))
        app.buttons["category-gifs"].tap()
        XCTAssertTrue(app.navigationBars["GIFs"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["category-bursts"].tap()
        XCTAssertTrue(app.navigationBars["Bursts"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["select-all"].exists, "Bursts stay review-only.")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Bursts review only"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// More types › Live Photos to stills: nothing picked to begin with, Turn all is Pro, picking one
    /// by one is free, and the button waits for the sign-off. Sample data changes nothing.
    func testLivePhotosToStillsPicksOneByOneWithSignOff() {
        let app = launchWithSamples()
        reveal(app.buttons["row-more"], in: app)
        app.buttons["row-more"].tap()
        let entry = app.buttons["live-stills"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        entry.tap()
        XCTAssertTrue(app.navigationBars["Live Photos"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["live-make"].exists, "Nothing is pre-selected.")
        let all = app.buttons["live-all"]
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        all.tap()
        XCTAssertTrue(app.staticTexts["pro-sheet-title"].waitForExistence(timeout: 5), "Turn all is Pro for free users.")
        app.buttons["pro-sheet-not-now"].tap()
        let tile = app.descendants(matching: .any)["live-sample-3"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        tile.tap()
        let make = app.buttons["live-make"]
        XCTAssertTrue(make.waitForExistence(timeout: 5))
        XCTAssertFalse(make.isEnabled, "The button waits for the sign-off.")
        app.buttons["signoff"].tap()
        XCTAssertTrue(make.isEnabled)
        make.tap()
        XCTAssertTrue(app.staticTexts["removal-message"].waitForExistence(timeout: 5), "Sample data: nothing is changed.")
    }

    func testEveryMoreRowOpens() {
        let app = launch()
        app.tabBars.buttons["More"].tap()
        // Top to bottom, as the page is laid out.
        let rows = [("more-pro", "TidyAway Pro"), ("more-checkins", "Check-ins"), ("more-insights", "Storage insights"),
                    ("more-activity", "Activity"), ("more-places", "Archive places"), ("more-tips", "Tips"),
                    ("more-appearance", "Appearance"), ("more-help", "Help & FAQ"), ("more-privacy", "Privacy"),
                    ("more-contact", "Contact us")]
        for (id, title) in rows {
            let row = app.buttons[id]
            reveal(row, in: app)
            XCTAssertTrue(row.waitForExistence(timeout: 5), "\(id) is missing")
            row.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), "\(id) should open \(title)")
            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.navigationBars["More"].waitForExistence(timeout: 5))
        }
        XCTAssertTrue(app.buttons["more-restore"].exists, "Restore Purchases is one tap from More.")
        let rate = app.buttons["more-rate"]
        reveal(rate, in: app)
        XCTAssertTrue(rate.exists)
        XCTAssertTrue(app.staticTexts["more-version"].label.range(of: #"^TidyAway \d"#, options: .regularExpression) != nil, "The version line closes the page.")
        keepScreenshot(of: app, named: "More tab")
    }

    /// Regression guard: every tip that shipped is still there, behind the one Tips row.
    func testEveryTipIsStillUnderTips() {
        let app = launch()
        app.tabBars.buttons["More"].tap()
        let tips = app.buttons["more-tips"]
        reveal(tips, in: app)
        XCTAssertTrue(tips.label.contains("This week:"), "The row previews one tip. \(tips.label)")
        tips.tap()
        XCTAssertTrue(app.navigationBars["Tips"].waitForExistence(timeout: 5))
        let rows = [("guide-messages", "Messages attachments"), ("more-explainer", "Where your storage goes"),
                    ("more-optimize", "Keep smaller copies"), ("more-icloud-downloads", "Remove a file download")]
        for (id, title) in rows {
            let row = app.buttons[id]
            XCTAssertTrue(row.waitForExistence(timeout: 5), "\(id) is missing")
            row.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), "\(id) should open \(title)")
            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.navigationBars["Tips"].waitForExistence(timeout: 5))
        }
        XCTAssertTrue(app.buttons["Free iCloud Drive downloads"].exists || app.staticTexts["Free iCloud Drive downloads"].exists,
                      "The iCloud Drive tool keeps its own label.")
    }

    func testAppearanceIsChosenAndKept() {
        var app = launch()
        app.tabBars.buttons["More"].tap()
        var row = app.buttons["more-appearance"]
        reveal(row, in: app)
        row.tap()
        XCTAssertTrue(app.navigationBars["Appearance"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["More"].exists, "The tab bar stays on Appearance.")
        app.buttons["appearance-dark"].tap()
        XCTAssertTrue(app.buttons["appearance-dark"].isSelected)
        XCTAssertFalse(app.buttons["appearance-system"].isSelected)
        keepScreenshot(of: app, named: "Appearance dark")
        app.terminate()

        app = launch()
        keepScreenshot(of: app, named: "Home dark")
        app.tabBars.buttons["More"].tap()
        row = app.buttons["more-appearance"]
        reveal(row, in: app)
        XCTAssertTrue(row.label.contains("Dark"), "The choice is kept between launches. \(row.label)")
        keepScreenshot(of: app, named: "More dark")
        row.tap()
        // Back to the default, so later tests and pictures follow the iPhone again.
        app.buttons["appearance-system"].tap()
        XCTAssertTrue(app.buttons["appearance-system"].isSelected)
    }

    func testHelpAndPrivacyOpenInPlaceAndKeepEveryParagraph() {
        let app = launch()
        app.tabBars.buttons["More"].tap()
        let help = app.buttons["more-help"]
        reveal(help, in: app)
        help.tap()
        XCTAssertTrue(app.navigationBars["Help & FAQ"].waitForExistence(timeout: 5))
        // Six short titles, every answer closed to begin with.
        let questions = [("faq-free-up", "Free up finds the biggest things"),
                         ("faq-archive", "Archive copies photos and files from your"),
                         ("faq-space", "Deleted photos and videos wait in Recently Deleted"),
                         ("faq-favorites", "No. Favorites are never offered for deletion"),
                         ("faq-score", "One number from free space alone"),
                         ("faq-apps", "No app can. The Storage Checkup shows the steps")]
        for (id, _) in questions {
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: 5), "\(id) is missing")
            XCTAssertFalse(app.staticTexts["\(id)-answer"].exists, "\(id) starts closed.")
        }
        XCTAssertEqual(app.buttons["faq-free-up"].label, "Free up")
        XCTAssertEqual(app.buttons["faq-archive"].label, "Archive")
        keepScreenshot(of: app, named: "Help closed")
        var last: String?
        for (id, start) in questions {
            app.buttons[id].tap()
            let answer = app.staticTexts["\(id)-answer"]
            XCTAssertTrue(answer.waitForExistence(timeout: 5), "\(id) opens in place.")
            XCTAssertTrue(answer.label.hasPrefix(start), answer.label)
            if let last { XCTAssertFalse(app.staticTexts["\(last)-answer"].exists, "One open at a time.") }
            last = id
        }
        // The Archive answer says where the photos come from.
        app.buttons["faq-archive"].tap()
        XCTAssertTrue(app.staticTexts["faq-archive-answer"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["faq-archive-answer"].label.contains("and iCloud to a place you choose and checks every copy."))
        keepScreenshot(of: app, named: "Help one open")
        // Tapping an open title closes it again.
        app.buttons["faq-archive"].tap()
        XCTAssertFalse(app.staticTexts["faq-archive-answer"].exists)

        app.navigationBars.buttons.element(boundBy: 0).tap()
        let privacy = app.buttons["more-privacy"]
        reveal(privacy, in: app)
        privacy.tap()
        XCTAssertTrue(app.navigationBars["Privacy"].waitForExistence(timeout: 5))
        let topics = [("privacy-reads", "TidyAway reads the Apple Photos items you authorize"),
                      ("privacy-keeps", "The app stores the latest completed check"),
                      ("privacy-maps", "When you choose a place on the Archive tab"),
                      ("privacy-checkins", "Check-ins, if you turn them on"),
                      ("privacy-google", "If you connect Google Drive"),
                      ("privacy-copies", "Checks read originals already available"),
                      ("privacy-list", "After a verified archive copy"),
                      ("privacy-delete", "If you approve deleting items"),
                      ("privacy-controls", "You can change Photos access in Settings"),
                      ("privacy-purchases", "Apple handles in-app purchases."),
                      ("privacy-history", "The Storage Checkup and Storage insights keep a short history")]
        XCTAssertFalse(app.staticTexts["privacy-reads-answer"].exists, "Privacy starts closed too.")
        for (id, start) in topics {
            let title = app.buttons[id]
            reveal(title, in: app)
            XCTAssertTrue(title.waitForExistence(timeout: 5), "\(id) is missing")
            title.tap()
            let answer = app.staticTexts["\(id)-answer"]
            XCTAssertTrue(answer.waitForExistence(timeout: 5), "\(id) opens in place.")
            XCTAssertTrue(answer.label.hasPrefix(start), answer.label)
        }
        keepScreenshot(of: app, named: "Privacy one open")
    }

    func testProUnlockedShowsAsUnlocked() {
        let app = XCUIApplication()
        app.launchArguments += ["--skip-welcome", "--pro"]
        app.launch()
        app.tabBars.buttons["More"].tap()
        app.buttons["more-pro"].tap()
        XCTAssertTrue(app.navigationBars["TidyAway Pro"].waitForExistence(timeout: 5))
        // The Pro list is longer than one screen now; the purchase part sits below the features.
        reveal(app.staticTexts["Pro is unlocked."], in: app)
        XCTAssertTrue(app.staticTexts["Pro is unlocked."].waitForExistence(timeout: 5))
    }

    func testCheckInsOpensFromMoreWithProRowsLocked() {
        let app = XCUIApplication()
        app.launchArguments += ["--skip-welcome", "--demo"]
        app.launch()
        app.tabBars.buttons["More"].tap()
        let row = app.buttons["more-checkins"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.navigationBars["Check-ins"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["checkins-monthly"].exists, "Monthly is offered to everyone.")
        XCTAssertTrue(app.buttons["checkins-weekly"].exists)
        let note = app.descendants(matching: .any)["checkins-note"]
        reveal(note, in: app)
        XCTAssertTrue(note.exists, "The reminders-arrive-on-time note is shown.")
        // Without Pro, a Pro row opens the Pro screen instead of switching on.
        let low = app.buttons["checkins-low"]
        reveal(low, in: app)
        low.tap()
        XCTAssertTrue(app.buttons["Not now"].waitForExistence(timeout: 5), "A locked row offers Pro.")
        app.buttons["Not now"].tap()
        let report = app.buttons["checkins-report"]
        reveal(report, in: app)
        report.tap()
        XCTAssertTrue(app.navigationBars["Check-in"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["report-headline"].exists)
    }

    func testCheckInsProRowsAreSwitchesWithPro() {
        let app = XCUIApplication()
        app.launchArguments += ["--skip-welcome", "--demo", "--pro"]
        app.launch()
        app.tabBars.buttons["More"].tap()
        app.buttons["more-checkins"].tap()
        XCTAssertTrue(app.navigationBars["Check-ins"].waitForExistence(timeout: 5))
        let calendar = app.switches["checkins-calendar"]
        reveal(calendar, in: app)
        XCTAssertTrue(calendar.exists, "With Pro the calendar row is a switch.")
        app.buttons["checkins-daily"].tap()
        XCTAssertTrue(app.buttons["checkins-daily"].isSelected)
    }

    func testMessagesAttachmentsGuideOpensWithoutAScan() {
        let app = launch()
        app.tabBars.buttons["More"].tap()
        let tips = app.buttons["more-tips"]
        reveal(tips, in: app)
        tips.tap()
        app.buttons["guide-messages"].tap()
        XCTAssertTrue(app.navigationBars["Messages attachments"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Wait for the list to load, then tap Messages."].exists)
    }

    func testProOpensFromMore() {
        let app = launch()
        app.tabBars.buttons["More"].tap()
        app.buttons["more-pro"].tap()
        XCTAssertTrue(app.navigationBars["TidyAway Pro"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Monthly, yearly, or once for life. Your choice."].exists)
        XCTAssertEqual(app.staticTexts["pro-title"].label, "Let TidyAway do the work")
        XCTAssertTrue(app.buttons["pro-start"].exists, "The start button is pinned below the lists.")
        XCTAssertTrue(app.staticTexts["Archive up to 5 GB, with every copy checked"].exists)
        // The Pro list is longer than one screen now; the purchase part sits below the features.
        reveal(app.buttons["pro-monthly"], in: app)
        XCTAssertTrue(app.buttons["pro-monthly"].waitForExistence(timeout: 5), "The monthly option is offered.")
        reveal(app.buttons["pro-lifetime"], in: app)
        XCTAssertTrue(app.buttons["pro-lifetime"].exists, "The lifetime option is offered.")
        reveal(app.buttons["Terms of Use"], in: app)
        XCTAssertTrue(app.buttons["Terms of Use"].exists, "Subscription terms are linked.")
        XCTAssertTrue(app.buttons["Privacy Policy"].exists)
        reveal(app.buttons["pro-restore"], in: app)
        XCTAssertTrue(app.buttons["pro-restore"].waitForExistence(timeout: 15))
    }

    func testArchiveTabHasMoveOutAndGetBack() {
        let app = launch()
        app.tabBars.buttons["Archive"].tap()
        let moveOut = app.buttons["archive-move-out"], getBack = app.buttons["archive-get-back"]
        XCTAssertTrue(moveOut.waitForExistence(timeout: 10))
        XCTAssertTrue(getBack.exists)
        XCTAssertGreaterThan(moveOut.frame.height, 80, "Move out and Get back are large buttons.")
        XCTAssertGreaterThan(getBack.frame.height, 80)
        XCTAssertTrue(moveOut.isSelected)
        let promise = app.descendants(matching: .any)["archive-write-only"].firstMatch
        reveal(promise, in: app)
        XCTAssertTrue(promise.exists)
        let files = app.buttons["Pick files myself"]
        reveal(files, in: app)
        XCTAssertTrue(files.waitForExistence(timeout: 5))
        keepScreenshot(of: app, named: "Archive move out")
        getBack.tap()
        XCTAssertTrue(app.staticTexts["Nothing archived yet."].waitForExistence(timeout: 5)
                      || app.descendants(matching: .any)["archive-day"].firstMatch.exists)
        keepScreenshot(of: app, named: "Archive get back")
        moveOut.tap()
        XCTAssertTrue(promise.waitForExistence(timeout: 5))
    }

    func testGoogleDriveAsksToConnectInsteadOfShowingFolders() {
        let app = launch()
        app.tabBars.buttons["Archive"].tap()
        let picker = app.buttons["storage-location"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        reveal(picker, in: app)
        picker.tap()
        let google = app.buttons["Google Drive"].firstMatch
        XCTAssertTrue(google.waitForExistence(timeout: 5))
        google.tap()
        let connect = app.buttons["google-connect"]
        reveal(connect, in: app)
        XCTAssertTrue(connect.waitForExistence(timeout: 5), "Google Drive offers a sign-in, not a folder list.")
        XCTAssertFalse(app.buttons["Choose archive folder in Files"].exists)
    }

    func testOneDriveOffersASignIn() { cloudOffersASignIn("OneDrive") }

    func testDropboxOffersASignIn() { cloudOffersASignIn("Dropbox") }

    private func cloudOffersASignIn(_ name: String) {
        let app = launch()
        app.tabBars.buttons["Archive"].tap()
        let picker = app.buttons["storage-location"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        reveal(picker, in: app)
        picker.tap()
        let tile = app.buttons[name].firstMatch
        reveal(tile, in: app)
        XCTAssertTrue(tile.waitForExistence(timeout: 5), "\(name) is offered once TidyAway is registered there.")
        tile.tap()
        let connect = app.buttons["cloud-connect"]
        reveal(connect, in: app)
        XCTAssertTrue(connect.waitForExistence(timeout: 5), "\(name) offers a sign-in, not a folder list.")
        XCTAssertFalse(app.buttons["Choose archive folder in Files"].exists)
        keepScreenshot(of: app, named: "\(name) destination")
    }

    /// Regression guard: every archive destination that has shipped stays available.
    func testEveryArchiveDestinationIsStillOffered() {
        let app = launch()
        app.tabBars.buttons["Archive"].tap()
        let picker = app.buttons["storage-location"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        reveal(picker, in: app)
        picker.tap()
        for name in ["Drive plugged into this iPhone", "Google Drive", "iCloud Drive", "Other Files location",
                     "Home file server", "Another Apple Account"] {
            XCTAssertTrue(app.buttons[name].firstMatch.waitForExistence(timeout: 5), "\(name) must stay available.")
        }
        app.buttons["Drive plugged into this iPhone"].firstMatch.tap()
        reveal(app.buttons["Choose archive folder in Files"], in: app)
        XCTAssertTrue(app.buttons["Choose archive folder in Files"].waitForExistence(timeout: 5))
        keepScreenshot(of: app, named: "Archive destinations")
        let help = app.buttons["drive-help"]
        reveal(help, in: app)
        help.tap()
        XCTAssertTrue(app.staticTexts["Where to find it"].waitForExistence(timeout: 5))
        keepScreenshot(of: app, named: "Drive help")
        app.buttons["drive-help-done"].tap()
    }

    private func launchArchiveGroups(pro: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["--skip-welcome", "--demo-archive"] + (pro ? ["--pro"] : [])
        app.launch()
        app.tabBars.buttons["Archive"].tap()
        return app
    }

    func testAGroupOpensSelectedAndGoesToCopyInOneShot() {
        let app = launchArchiveGroups(pro: true)
        let group = app.buttons["group-large-videos"]
        XCTAssertTrue(group.waitForExistence(timeout: 15), "Very large videos is offered.")
        keepScreenshot(of: app, named: "Archive groups")
        XCTAssertTrue(app.buttons["group-pick-10"].exists, "A pick for 10 GB is ready.")
        app.buttons["goal-5"].tap()
        XCTAssertTrue(app.buttons["group-pick-5"].waitForExistence(timeout: 5), "Choosing a goal changes the pick.")
        app.buttons["section-topics"].tap()
        XCTAssertTrue(app.buttons["group-topic-food"].waitForExistence(timeout: 5), "Food is a topic.")
        keepScreenshot(of: app, named: "Archive topics")
        app.buttons["section-videos"].tap()
        XCTAssertTrue(app.buttons["group-large-videos"].waitForExistence(timeout: 5))
        app.buttons["section-moments"].tap()
        let trip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'group-trip'")).firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: 5), "The trip is offered.")
        XCTAssertTrue(trip.label.contains("Beach trip"), "Named by what it shows. \(trip.label)")
        let party = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'group-event'")).firstMatch
        XCTAssertTrue(party.label.contains("Birthday party"), party.label)
        keepScreenshot(of: app, named: "Archive moments")
        trip.tap()
        let next = app.buttons["skim-next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        XCTAssertTrue(next.label.contains("120 items"), next.label)
        keepScreenshot(of: app, named: "Archive skim")
        XCTAssertFalse(app.staticTexts["Seen 120 of 120"].exists, "Only what has been on screen counts as seen.")
        app.buttons["skim-sample-trip0-0"].tap()
        XCTAssertTrue(next.label.contains("119 items"), "One tap leaves one out. \(next.label)")
        next.tap()
        XCTAssertTrue(app.staticTexts["copy-summary"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["copy-summary"].label.contains("119 items"))
        XCTAssertFalse(app.buttons["archive-copy"].isEnabled, "Nothing copies without a destination and sign-off.")
        keepScreenshot(of: app, named: "Archive copy")
    }

    func testGroupsNeedProButEveryoneSeesThem() {
        let app = launchArchiveGroups(pro: false)
        let group = app.buttons["group-large-videos"]
        XCTAssertTrue(group.waitForExistence(timeout: 15))
        group.tap()
        XCTAssertTrue(app.staticTexts["pro-sheet-title"].waitForExistence(timeout: 5), "Opening a group shows the Pro half sheet.")
        app.buttons["pro-sheet-plans"].tap()
        XCTAssertTrue(app.navigationBars["TidyAway Pro"].waitForExistence(timeout: 5), "See all plans opens the Pro page.")
        reveal(app.buttons["pro-monthly"], in: app)
        XCTAssertTrue(app.buttons["pro-monthly"].waitForExistence(timeout: 5), "Opening a group shows Pro.")
    }

    /// Regression guard: the filters that shipped stay available, free.
    func testArchiveFiltersAreStillAvailable() {
        let app = launchArchiveGroups(pro: false)
        let filter = app.buttons["archive-filter"]
        XCTAssertTrue(filter.waitForExistence(timeout: 15))
        reveal(filter, in: app)
        filter.tap()
        XCTAssertTrue(app.buttons["Show matching photos"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["archive-filters-pro"].exists)
        XCTAssertTrue(app.buttons["archive-suggest-videos"].exists)
    }

    /// Regression guard: restored features stay reachable.
    func testScanDetailsAndUnreadableItemsAreAvailable() {
        let app = launchWithSamples()
        let details = app.buttons["scan-details"]
        reveal(details, in: app)
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        details.tap()
        XCTAssertTrue(app.navigationBars["Scan details"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Items checked"].exists)
        app.buttons["scan-unreadable"].tap()
        XCTAssertTrue(app.navigationBars["Couldn't read"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Cloud-only.heic"].exists)
    }

    /// Dev round items 2 and 3: four slides, Photos access asked on the first, the real scan behind the rest.
    func testFirstLaunchWelcomeLeadsToFreeUp() {
        let app = XCUIApplication()
        app.launchArguments += ["--reset-welcome", "--ui-fast"]
        app.launch()
        let allow = app.buttons["welcome-allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Find the clutter you didn't know you were keeping"].exists)
        XCTAssertEqual(allow.label, "Allow photo access")
        XCTAssertFalse(app.buttons["welcome-skip"].exists, "Slide 1 leads only to Apple's dialog.")
        XCTAssertFalse(app.descendants(matching: .any)["welcome-scan-strip"].exists, "No scan before access.")
        keepScreenshot(of: app, named: "Welcome 1")
        allow.tap()
        answerPhotosDialog(allow: true)

        let next = app.buttons["welcome-next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Keep the best shot. Clear the rest."].exists)
        XCTAssertTrue(app.descendants(matching: .any)["welcome-scan-strip"].exists, "The scan strip follows the real scan.")
        XCTAssertTrue(app.buttons["welcome-skip"].exists)
        keepScreenshot(of: app, named: "Welcome 2")
        next.tap()
        XCTAssertTrue(app.staticTexts["Make big videos smaller"].waitForExistence(timeout: 5))
        keepScreenshot(of: app, named: "Welcome 3")
        app.buttons["welcome-next"].tap()
        let finish = app.buttons["welcome-finish"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        XCTAssertEqual(finish.label, "See what I can clear")
        XCTAssertTrue(app.staticTexts["Move it out. Get it back."].exists)
        XCTAssertFalse(app.buttons["welcome-skip"].exists, "Skip goes away on the last slide.")
        keepScreenshot(of: app, named: "Welcome 4")
        finish.tap()
        XCTAssertTrue(app.tabBars.buttons["Free up"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.tabBars.buttons["Free up"].isSelected)
        XCTAssertFalse(app.buttons["pro-sheet-start"].exists, "No paywall or trial offer after the welcome.")
        XCTAssertFalse(app.buttons["try-samples"].exists)
    }

    func testWelcomeSkipLandsOnTheLastSlide() {
        let app = XCUIApplication()
        app.launchArguments += ["--reset-welcome", "--ui-fast"]
        app.launch()
        let allow = app.buttons["welcome-allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 15))
        allow.tap()
        answerPhotosDialog(allow: true)
        let skip = app.buttons["welcome-skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10), "Skip appears once access has been asked.")
        skip.tap()
        XCTAssertTrue(app.buttons["welcome-finish"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Move it out. Get it back."].exists)
        XCTAssertFalse(app.buttons["welcome-skip"].exists)
        app.buttons["welcome-finish"].tap()
        XCTAssertTrue(app.tabBars.buttons["Archive"].waitForExistence(timeout: 10))
    }

    /// Refused access: the slides carry on and Free up shows the usual Settings card.
    func testWelcomeWithoutPhotosAccessCarriesOn() {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .photos)
        app.launchArguments += ["--reset-welcome", "--ui-fast"]
        app.launch()
        let allow = app.buttons["welcome-allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 15))
        allow.tap()
        answerPhotosDialog(allow: false)
        XCTAssertTrue(app.buttons["welcome-next"].waitForExistence(timeout: 10), "The slides carry on without access.")
        XCTAssertTrue(app.staticTexts["Photos access is off"].exists)
        keepScreenshot(of: app, named: "Welcome without access")
        app.buttons["welcome-skip"].tap()
        XCTAssertTrue(app.buttons["welcome-finish"].waitForExistence(timeout: 5))
        app.buttons["welcome-finish"].tap()
        XCTAssertTrue(app.buttons["Open Settings"].waitForExistence(timeout: 10))
    }

    /// Opener v4: the full one plays on first launch and after each update; a tap skips to the end.
    /// (UI tests skip the opener unless `--show-opener` asks for it, because they tap straight away.)
    func testOpenerPlaysInFullOnceAndATapSkipsIt() {
        var app = XCUIApplication()
        app.launchArguments += ["--skip-welcome", "--show-opener", "--reset-opener"]
        app.launch()
        let opener = app.descendants(matching: .any)["opener"]
        XCTAssertTrue(opener.waitForExistence(timeout: 5), "The full opener plays.")
        sleep(2)
        keepScreenshot(of: app, named: "Opener, the mess")
        XCTAssertTrue(opener.exists, "About 7 seconds: still playing at 2 s.")
        opener.tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: opener)
        waitForExpectations(timeout: 3)
        XCTAssertTrue(app.tabBars.buttons["Free up"].isHittable)
        app.terminate()

        // The next launch of the same version gets the quick one, about a second.
        app = XCUIApplication()
        app.launchArguments += ["--skip-welcome", "--show-opener"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Free up"].waitForExistence(timeout: 10))
        let quick = app.descendants(matching: .any)["opener"]
        expectation(for: gone, evaluatedWith: quick)
        waitForExpectations(timeout: 4)
    }

    /// Answers Apple's Photos dialog if it shows. It doesn't when this simulator already has an answer.
    private func answerPhotosDialog(allow: Bool) {
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        // It shows within a second of the tap when it is coming at all; most CI runs already have an answer.
        guard alert.waitForExistence(timeout: 3) else { return }
        let labels = allow ? ["Allow Full Access", "Allow Access to All Photos"] : ["Don’t Allow", "Don't Allow"]
        if let button = labels.map({ alert.buttons[$0] }).first(where: { $0.exists }) {
            button.tap()
        } else {
            XCTFail("Expected \(labels.first ?? "") in the Photos dialog: \(alert.debugDescription)")
        }
    }

    func testLandingPageShowsTheDialAndEveryFind() {
        let before = launch()
        XCTAssertTrue(before.buttons["free-up-space"].waitForExistence(timeout: 10) || before.buttons["check-again"].exists)
        if before.buttons["free-up-space"].exists {
            XCTAssertGreaterThan(before.buttons["free-up-space"].frame.width, 150, "Free up space is the biggest button on the page.")
        }
        keepScreenshot(of: before, named: "Landing before scan")
        before.terminate()

        let app = launchWithSamples()
        XCTAssertTrue(app.staticTexts["hero-bytes"].waitForExistence(timeout: 5), "One number leads the page.")
        XCTAssertTrue(app.staticTexts["hero-room"].label.hasPrefix("room for about"))
        keepScreenshot(of: app, named: "Landing results")
        // D2: six tiles, each with its name, count and size.
        for (id, name) in ["row-duplicates": "Duplicates", "row-lookalikes": "Look-alikes", "row-screenshots": "Screenshots",
                           "row-videos": "Large videos", "row-live": "Live Photos", "row-more": "More types"] {
            XCTAssertTrue(app.buttons[id].exists, "\(id) must be a tile.")
            XCTAssertTrue(app.buttons[id].label.hasPrefix(name), app.buttons[id].label)
        }
        for id in ["review-next", "score-info", "open-analysis", "home-settings"] {
            XCTAssertTrue(app.buttons[id].exists, "\(id) must stay available.")
        }
        XCTAssertTrue(app.buttons["review-next"].label.hasPrefix("Start with Duplicates"), app.buttons["review-next"].label)
        XCTAssertFalse(app.buttons["freeup-byType"].exists, "The pills are gone: the tiles are By type, Smart clean holds the rest.")
        // Everything else that was on the page, in Smart clean and the slim row.
        for id in ["smart-clean", "recently-deleted-card", "storage-checkup", "scan-details", "check-again", "whats-using"] {
            reveal(app.buttons[id], in: app)
            XCTAssertTrue(app.buttons[id].exists, "\(id) must stay available.")
        }
        keepScreenshot(of: app, named: "Landing results scrolled")
        app.buttons["review-next"].tap()
        XCTAssertTrue(app.navigationBars["Duplicates"].waitForExistence(timeout: 5), "The next step opens the safest group first.")
        XCTAssertTrue(app.descendants(matching: .any)["pinned-clear"].firstMatch.exists, "The number stays pinned on the group screen.")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let using = app.buttons["whats-using"]
        reveal(using, in: app)
        using.tap()
        XCTAssertTrue(app.staticTexts["What's using your iPhone"].waitForExistence(timeout: 5))
    }

    func testAnalysisShowsTheScoreWhatCanBeClearedAndTheArchive() {
        let app = launchWithSamples()
        let open = app.buttons["open-analysis"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        XCTAssertTrue(app.navigationBars["Analysis"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["storage-score"].firstMatch.exists, "The score ring is here.")
        XCTAssertTrue(app.staticTexts["storage-used"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["storage-band"].firstMatch.exists)
        XCTAssertTrue(app.staticTexts["analysis-outlook"].exists)
        for group in ["duplicates", "lookAlikes", "screenshots", "videos", "livePhotos", "moreTypes"] {
            XCTAssertTrue(app.descendants(matching: .any)["analysis-\(group)"].firstMatch.exists, group)
        }
        XCTAssertTrue(app.staticTexts["analysis-archived"].waitForExistence(timeout: 5))
        let deleteWord = NSPredicate(format: "label CONTAINS[c] %@", "delete")
        XCTAssertEqual(app.buttons.matching(deleteWord).count, 0, "Analysis is read-only.")
        keepScreenshot(of: app, named: "Analysis")
        app.buttons["analysis-score-info"].tap()
        XCTAssertTrue(app.navigationBars["How the Storage Score works"].waitForExistence(timeout: 5))
    }

    func testRecentlyDeletedGuideOpensWithClearStepsAndMeasures() {
        let app = launch()
        let card = app.buttons["recently-deleted-card"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        let measure = app.buttons["recently-deleted-measure"]
        XCTAssertTrue(app.staticTexts["Empty Recently Deleted"].waitForExistence(timeout: 5))
        keepScreenshot(of: app, named: "Recently Deleted guide")
        for _ in 0..<5 where !measure.isHittable { app.swipeUp() }
        measure.tap()
        XCTAssertTrue(app.descendants(matching: .any)["recently-deleted-result"].waitForExistence(timeout: 5))
        app.buttons["recently-deleted-done"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
    }

    func testFreeUpSelectionGoesStraightToArchiveCopy() {
        let app = launchWithSamples()
        let videos = app.buttons["row-videos"]
        reveal(videos, in: app)
        videos.tap()
        XCTAssertTrue(app.navigationBars["Large videos"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["archive-selected"].exists, "Nothing selected, nothing to archive.")
        app.buttons["select-sample-11"].tap()
        let archive = app.buttons["archive-selected"]
        XCTAssertTrue(archive.waitForExistence(timeout: 5), "Selected items can be archived from here.")
        keepScreenshot(of: app, named: "Free up archive selected")
        archive.tap()
        XCTAssertTrue(app.tabBars.buttons["Archive"].waitForExistence(timeout: 5))
        let summary = app.staticTexts["copy-summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 10), "Archive opens on its copy screen.")
        XCTAssertTrue(summary.label.hasPrefix("1 item"), summary.label)
        XCTAssertTrue(app.buttons["Drive plugged into this iPhone"].firstMatch.exists, "Every destination is offered.")
        keepScreenshot(of: app, named: "Archive copy from Free up")
        let clear = app.buttons["copy-clear"]
        reveal(clear, in: app)
        clear.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: summary)
        waitForExpectations(timeout: 5)
        XCTAssertFalse(app.buttons["archive-next"].exists, "Cleared: nothing left selected.")
    }

    // MARK: - 1.0.1 home, Pro sheet and Storage Checkup

    func testStorageScoreInfoExplainsTheScore() {
        let app = launchWithSamples()
        let info = app.buttons["score-info"]
        for _ in 0..<4 where !info.isHittable { app.swipeDown() }
        let meaning = NSPredicate(format: "label BEGINSWITH %@", "Storage Score, based only on free space")
        let iosNote = NSPredicate(format: "label BEGINSWITH %@", "iOS doesn't share how the rest is split")
        XCTAssertEqual(app.staticTexts.matching(meaning).count, 0, "The card carries no explanation sentence.")
        XCTAssertEqual(app.staticTexts.matching(iosNote).count, 0)
        XCTAssertTrue(info.label.hasPrefix("Storage Score"), "The grade badge says the score. \(info.label)")
        info.tap()
        XCTAssertTrue(app.navigationBars["How the Storage Score works"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["score-meaning"].waitForExistence(timeout: 5), "The score sentence moved here.")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Score = free space")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["score-yours"].exists, "It works the score out with this iPhone's own numbers.")
        let barPart = app.buttons["score-part-bar"]
        for _ in 0..<3 where !barPart.isHittable { app.swipeUp() }
        barPart.tap()
        XCTAssertTrue(app.staticTexts["score-bar-note"].waitForExistence(timeout: 5), "Measured, worked out and the iOS note are here.")
        XCTAssertFalse(app.staticTexts["score-yours"].exists, "One section open at a time.")
        keepScreenshot(of: app, named: "Storage Score info")
        app.buttons["score-info-done"].tap()
        XCTAssertTrue(app.buttons["row-duplicates"].waitForExistence(timeout: 5))
    }

    func testSmartCleanHoldsTheSmartRowsWithTheirBadges() {
        let app = launchWithSamples()
        XCTAssertFalse(app.buttons["freeup-byType"].exists, "The pills are gone.")
        let row = app.buttons["smart-clean"]
        reveal(row, in: app)
        XCTAssertTrue(row.label.contains("Smart clean"), row.label)
        XCTAssertTrue(row.label.contains("Pro"), "Smart picks are Pro. \(row.label)")
        row.tap()
        XCTAssertTrue(app.navigationBars["Smart clean"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["smart-screenshots"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["pinned-clear"].firstMatch.exists, "The number stays pinned.")
    }

    func testTilesShowCountAndSizeAndPullDownKeepsResults() {
        let app = launchWithSamples()
        let duplicates = app.buttons["row-duplicates"]
        XCTAssertTrue(duplicates.label.contains("cop"), "Count on the tile. \(duplicates.label)")
        XCTAssertTrue(duplicates.label.contains("byte") || duplicates.label.contains("B"), "Size on the tile. \(duplicates.label)")
        // Sample data: pulling down never starts a real check.
        app.swipeDown()
        XCTAssertTrue(app.buttons["row-duplicates"].waitForExistence(timeout: 5))
    }

    func testSwipeReviewOnlyMarksAndTheListStillAsksForTheSignOff() {
        let app = launchWithSamples()
        let shots = app.buttons["row-screenshots"]
        reveal(shots, in: app)
        shots.tap()
        XCTAssertTrue(app.navigationBars["Screenshots"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["delete-selected"].exists, "Screenshots arrive unticked.")
        app.buttons["swipe-review"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["swipe-card"].firstMatch.waitForExistence(timeout: 5))
        let deleteWord = NSPredicate(format: "label ==[c] %@", "delete")
        XCTAssertEqual(app.buttons.matching(deleteWord).count, 0, "Swiping marks; it never deletes.")
        app.buttons["swipe-delete"].tap()
        XCTAssertTrue(app.staticTexts["swipe-count"].label.hasPrefix("1 to delete"), app.staticTexts["swipe-count"].label)
        app.buttons["swipe-undo"].tap()
        XCTAssertTrue(app.staticTexts["swipe-count"].label.hasPrefix("0 to delete"))
        app.buttons["swipe-delete"].tap()
        keepScreenshot(of: app, named: "Swipe review")
        app.buttons["swipe-done"].tap()
        let delete = app.buttons["delete-selected"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "The mark comes back as a tick.")
        XCTAssertFalse(delete.isEnabled, "Deleting still needs the sign-off.")
    }

    func testAProRowOpensTheHalfSheetAndNotNowClosesIt() {
        let app = launchWithSamples()
        openSmartClean(app)
        let row = app.buttons["smart-screenshots"]
        reveal(row, in: app)
        XCTAssertTrue(row.label.contains("Pro"), "A Pro row stays visible, with its badge. \(row.label)")
        row.tap()
        XCTAssertTrue(app.staticTexts["pro-sheet-title"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["pro-sheet-title"].label, "Let TidyAway do the work")
        XCTAssertTrue(app.buttons["pro-sheet-start"].exists)
        XCTAssertTrue(app.buttons["pro-sheet-plans"].exists)
        // No trial from the App Store (it never answers in CI): plain wording, no timeline, no tag.
        XCTAssertFalse(app.buttons["pro-sheet-start"].label.contains("free trial"), app.buttons["pro-sheet-start"].label)
        XCTAssertFalse(app.descendants(matching: .any)["pro-timeline"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["pro-trial-tag"].exists)
        XCTAssertTrue(app.buttons["pro-sheet-yearly"].exists && app.buttons["pro-sheet-monthly"].exists && app.buttons["pro-sheet-lifetime"].exists)
        XCTAssertTrue(app.buttons["pro-sheet-restore"].exists, "Restore purchases is on the sheet.")
        keepScreenshot(of: app, named: "Pro half sheet")
        app.buttons["pro-sheet-not-now"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["pro-sheet-title"].exists)
        // The free lists never ask.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["row-duplicates"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["row-duplicates"].label.contains("Pro"))
    }

    /// With a free trial on offer (`--trial` stands in for the App Store): the timeline, the tag on
    /// the yearly plan and on Pro cards, and "Start 7-day free trial". Picking monthly drops the trial wording.
    func testTrialEligibleSheetShowsTheTimeline() {
        let app = XCUIApplication()
        app.launchArguments += ["--skip-welcome", "--demo", "--trial"]
        app.launch()
        // The Pro entry points on the new Free up: the Look-alikes tile and the Smart clean row.
        let clean = app.buttons["smart-clean"]
        XCTAssertTrue(clean.waitForExistence(timeout: 15))
        reveal(clean, in: app)
        XCTAssertTrue(clean.label.contains("7 DAYS FREE"), "Smart clean shows the trial. \(clean.label)")
        let row = app.buttons["row-lookalikes"]
        reveal(row, in: app)
        XCTAssertTrue(row.label.contains("7 DAYS FREE"), "The Look-alikes tile shows the trial. \(row.label)")
        row.tap()
        let start = app.buttons["pro-sheet-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertTrue(start.label.hasPrefix("Start 7-day free trial"), start.label)
        XCTAssertTrue(app.descendants(matching: .any)["pro-timeline"].exists)
        XCTAssertTrue(app.staticTexts["Day 5"].exists)
        XCTAssertTrue(app.staticTexts["Day 7"].exists)
        XCTAssertTrue(app.buttons["pro-sheet-yearly"].label.contains("7 DAYS FREE"), app.buttons["pro-sheet-yearly"].label)
        XCTAssertTrue(app.buttons["pro-sheet-yearly"].isSelected, "Yearly is picked to begin with.")
        keepScreenshot(of: app, named: "Pro sheet with trial")
        app.buttons["pro-sheet-monthly"].tap()
        XCTAssertFalse(start.label.contains("free trial"), start.label)
        XCTAssertFalse(app.descendants(matching: .any)["pro-timeline"].exists)
        app.buttons["pro-sheet-not-now"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
    }

    func testSeeAllPlansOpensTheProPageFromTheSheet() {
        let app = launchWithSamples()
        openSmartClean(app)
        let row = app.buttons["smart-screenshots"]
        reveal(row, in: app)
        row.tap()
        XCTAssertTrue(app.buttons["pro-sheet-plans"].waitForExistence(timeout: 5))
        app.buttons["pro-sheet-plans"].tap()
        XCTAssertTrue(app.navigationBars["TidyAway Pro"].waitForExistence(timeout: 5))
    }

    func testWithProTheSameRowOpensItsList() {
        let app = XCUIApplication()
        app.launchArguments += ["--skip-welcome", "--demo", "--pro"]
        app.launch()
        XCTAssertTrue(app.buttons["smart-clean"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["smart-clean"].label.contains("Pro"), "With Pro there is no badge.")
        openSmartClean(app)
        let row = app.buttons["smart-screenshots"]
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        reveal(row, in: app)
        row.tap()
        XCTAssertTrue(app.navigationBars["Screenshots, read"].waitForExistence(timeout: 5))
    }

    func testTheGearOpensMore() {
        let app = launch()
        app.buttons["home-settings"].tap()
        XCTAssertTrue(app.navigationBars["More"].waitForExistence(timeout: 5))
    }

    func testStorageCheckupGuidesStepsAndMeasures() {
        let app = XCUIApplication()
        app.launchArguments += ["--skip-welcome", "--reset-checkup"]
        app.launch()
        let link = app.buttons["storage-checkup"]
        XCTAssertTrue(link.waitForExistence(timeout: 15))
        link.tap()
        XCTAssertTrue(app.navigationBars["Storage Checkup"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.tabBars.buttons["More"].isHittable, "The tab bar steps aside for the guided flow.")
        XCTAssertEqual(app.staticTexts["checkup-count"].label, "0 of 7 done")
        let path = app.staticTexts["checkup-path"]
        XCTAssertTrue(path.exists, "Each step gives its Settings path as text.")
        XCTAssertTrue(path.label.contains("Software Update"), path.label)
        XCTAssertFalse(app.buttons["Open Settings"].exists, "No links into Settings.")
        keepScreenshot(of: app, named: "Storage Checkup")
        let measure = app.buttons["checkup-measure"]
        for _ in 0..<5 where !measure.isHittable { app.swipeUp() }
        measure.tap()
        XCTAssertTrue(app.descendants(matching: .any)["checkup-result"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["checkup-count"].label, "1 of 7 done", "Measuring marks the step.")
        let skip = app.buttons["checkup-skip"]
        for _ in 0..<5 where !skip.isHittable { app.swipeUp() }
        skip.tap()
        XCTAssertTrue(app.staticTexts["checkup-path"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["checkup-path"].label.contains("WhatsApp"), "The next step opens.")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "restart")).firstMatch.exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.tabBars.buttons["More"].waitForExistence(timeout: 5))
    }

    func testStorageTipHasNoRestartAdvice() {
        let app = launch()
        app.tabBars.buttons["More"].tap()
        let tips = app.buttons["more-tips"]
        reveal(tips, in: app)
        tips.tap()
        let row = app.buttons["more-explainer"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.navigationBars["Where your storage goes"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "restart")).firstMatch.exists,
                       "Apps must not suggest restarting the iPhone.")
    }

    // MARK: - Preview before delete

    func testAPictureOpensThePreviewAndSelectingThereNeverDeletes() {
        let app = launchWithSamples()
        let videos = app.buttons["row-videos"]
        reveal(videos, in: app)
        videos.tap()
        XCTAssertTrue(app.navigationBars["Large videos"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["preview-hint"].firstMatch.exists, "The list says how looking and choosing work.")
        let picture = app.buttons["preview-sample-11"]
        XCTAssertTrue(picture.waitForExistence(timeout: 5), "The picture is its own button.")
        picture.tap()
        let select = app.buttons["preview-select"]
        XCTAssertTrue(select.waitForExistence(timeout: 5), "The viewer opens full screen.")
        XCTAssertTrue(app.buttons["preview-keep"].isSelected, "Nothing is selected for you.")
        XCTAssertTrue(app.descendants(matching: .any)["preview-position"].firstMatch.label.contains(" of "))
        let viewer = app.descendants(matching: .any)["preview-viewer"].firstMatch
        XCTAssertTrue(viewer.exists, "The viewer is one container.")
        let deleteWord = NSPredicate(format: "label CONTAINS[c] %@", "delete")
        // Inside the viewer there is never a Delete, and nothing behind it can be reached while it is open:
        // the list's own "Delete 1 item" button appears once something is ticked, and it must stay hidden.
        let deletingInViewer = viewer.buttons.matching(deleteWord)
        let deletingAnywhere = app.buttons.matching(deleteWord)
        XCTAssertEqual(deletingInViewer.count, 0, "There is no Delete in the viewer.")
        XCTAssertEqual(deletingAnywhere.count, 0, "Nothing behind the viewer can be reached.")
        keepScreenshot(of: app, named: "Preview viewer")
        select.tap()
        XCTAssertTrue(select.isSelected)
        XCTAssertEqual(deletingInViewer.count, 0, "Selecting in the viewer deletes nothing.")
        // The full-screen cover leaves the list in the hierarchy XCUITest sees, so check what a person can do:
        // the list's Delete must be neither tappable nor enabled while the viewer is open.
        let listDelete = app.buttons["delete-selected"]
        if listDelete.exists {
            XCTAssertFalse(listDelete.isHittable, "The list's Delete can't be tapped from the viewer.")
            XCTAssertFalse(listDelete.isEnabled, "Deleting still needs the sign-off.")
        }
        app.buttons["preview-info"].tap()
        XCTAssertTrue(app.navigationBars["File info"].waitForExistence(timeout: 5))
        keepScreenshot(of: app, named: "Preview file info")
        app.buttons["preview-info-done"].tap()
        app.buttons["preview-done"].tap()
        // Back on the list: the item is ticked, and deleting still needs the sign-off.
        let delete = app.buttons["delete-selected"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "The tick made in the viewer shows on the list.")
        XCTAssertFalse(delete.isEnabled, "Deleting still needs the sign-off.")
        XCTAssertTrue(app.buttons["select-sample-11"].label.hasPrefix("Selected"))
    }

    func testKeepInThePreviewUnticksAndClearsTheSignOff() {
        let app = launchWithSamples()
        let videos = app.buttons["row-videos"]
        reveal(videos, in: app)
        videos.tap()
        XCTAssertTrue(app.navigationBars["Large videos"].waitForExistence(timeout: 5))
        app.buttons["select-sample-11"].tap()
        let delete = app.buttons["delete-selected"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        app.buttons["signoff"].tap()
        XCTAssertTrue(delete.isEnabled)
        app.buttons["preview-sample-11"].tap()
        let keep = app.buttons["preview-keep"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["preview-select"].isSelected, "The viewer shows what is ticked on the list.")
        keep.tap()
        XCTAssertTrue(keep.isSelected)
        app.buttons["preview-done"].tap()
        XCTAssertTrue(app.buttons["select-sample-11"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["select-sample-11"].label.hasPrefix("Select "), "Keep unticked it.")
        XCTAssertFalse(app.buttons["delete-selected"].exists, "Nothing selected, nothing to delete.")
    }

    func testAKeptCopyOpensViewOnly() {
        let app = launchWithSamples()
        reveal(app.buttons["row-duplicates"], in: app)
        app.buttons["row-duplicates"].tap()
        XCTAssertTrue(app.navigationBars["Duplicates"].waitForExistence(timeout: 5))
        let kept = app.buttons["preview-sample-1"]
        XCTAssertTrue(kept.waitForExistence(timeout: 5), "The copy that stays can still be looked at.")
        kept.tap()
        XCTAssertTrue(app.descendants(matching: .any)["preview-stays"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["preview-select"].exists, "The copy that stays can't be selected in the viewer either.")
        app.buttons["preview-done"].tap()
        XCTAssertTrue(app.navigationBars["Duplicates"].waitForExistence(timeout: 5))
        let delete = app.buttons["delete-selected"]
        XCTAssertTrue(!delete.exists || !delete.isEnabled, "Nothing is deleted without the sign-off.")
    }

    private func keepScreenshot(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["--skip-welcome"]
        app.launch()
        XCTAssertTrue(app.navigationBars["TidyAway"].waitForExistence(timeout: 15)
                      || app.tabBars.buttons["Free up"].exists)
        return app
    }

    private func launchWithSamples() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["--skip-welcome", "--demo"]
        app.launch()
        XCTAssertTrue(app.buttons["row-duplicates"].waitForExistence(timeout: 15), "Sample results should load.")
        return app
    }

    private func openSmartClean(_ app: XCUIApplication) {
        let row = app.buttons["smart-clean"]
        reveal(row, in: app)
        row.tap()
        XCTAssertTrue(app.navigationBars["Smart clean"].waitForExistence(timeout: 5))
    }

    private func reveal(_ query: XCUIElement, in app: XCUIApplication) {
        let element = query.firstMatch
        // Other tabs stay alive behind the tab bar: the pinned card and dock count only on Free up.
        let tab = app.tabBars.buttons["Free up"]
        for _ in 0..<12 {
            let onFreeUp = !tab.exists || tab.isSelected
            guard element.exists else {
                // Lists scroll as collection views; Free up is a plain scroll view.
                let list = app.collectionViews.firstMatch
                if list.exists { list.swipeUp(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
                continue
            }
            let id = element.identifier
            // The pinned card at the top covers what scrolls under it: drag just far enough to clear it.
            let hero = app.descendants(matching: .any)["pinned-hero"].firstMatch
            if onFreeUp, hero.exists, !id.isEmpty, id != "pinned-hero", !hero.descendants(matching: .any)[id].exists,
               element.frame.minY < hero.frame.maxY + 4 {
                nudge(app, by: hero.frame.maxY - element.frame.minY + 24)
                continue
            }
            // The landing page's bottom button floats over the page; what is under it isn't really reachable.
            let bar = app.buttons["review-next"]
            if onFreeUp, bar.exists, id != "review-next", element.frame.maxY > bar.frame.minY - 8 {
                nudge(app, by: -(element.frame.maxY - bar.frame.minY + 24))
                continue
            }
            if element.isHittable { return }
            let list = app.collectionViews.firstMatch
            if list.exists { list.swipeUp(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
        }
    }

    /// Drags the page by about `dy` points: positive brings content above into view, negative below.
    private func nudge(_ app: XCUIApplication, by dy: CGFloat) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: max(-300, min(300, dy)))))
    }
}
