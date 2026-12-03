import XCTest
@testable import SmartPhotoVault

/// Dev round item 8: the trial wording, the reminder date and the pulse.
@MainActor
final class ProTrialTests: XCTestCase {
    private let week = TrialTerms(value: 7, unit: .day)

    // MARK: Trial-eligible vs not

    func testEligibleYearlyReadsAsTheTrial() {
        let text = ProOfferText(choice: .yearly, trial: week, price: "$24.99")
        XCTAssertEqual(text.button, "Start 7-day free trial")
        XCTAssertEqual(text.priceLine, "7 days free, then $24.99 a year. Cancel any time in Settings.")
        XCTAssertEqual(text.timeline, [
            .init(day: "Today", text: "Every Pro feature opens"),
            .init(day: "Day 5", text: "We remind you the trial ends soon"),
            .init(day: "Day 7", text: "$24.99 a year starts. Cancel any time before.")
        ])
    }

    func testNotEligibleYearlyHasNoTrialWording() {
        let text = ProOfferText(choice: .yearly, trial: nil, price: "$24.99")
        XCTAssertEqual(text.button, "Get Pro · $24.99 a year")
        XCTAssertEqual(text.priceLine, "$24.99 a year, renewing each year until you cancel. Cancel any time in Settings.")
        XCTAssertTrue(text.timeline.isEmpty)
        for line in [text.button, text.priceLine ?? ""] {
            XCTAssertFalse(line.lowercased().contains("free"), line)
            XCTAssertFalse(line.lowercased().contains("trial"), line)
        }
    }

    func testMonthlyAndLifetimeWording() {
        XCTAssertEqual(ProOfferText(choice: .monthly, trial: nil, price: "$7.99").button, "Get Pro · $7.99 a month")
        let lifetime = ProOfferText(choice: .lifetime, trial: nil, price: "$39.99")
        XCTAssertEqual(lifetime.button, "Get Pro once · $39.99")
        XCTAssertEqual(lifetime.priceLine, "$39.99 once. No subscription.")
        XCTAssertTrue(lifetime.timeline.isEmpty)
    }

    func testBeforeThePriceArrivesNothingIsMadeUp() {
        let text = ProOfferText(choice: .yearly, trial: week, price: nil)
        XCTAssertEqual(text.button, "Start 7-day free trial")
        XCTAssertNil(text.priceLine, "The sheet says it is getting the price instead.")
        XCTAssertEqual(text.timeline.last, .init(day: "Day 7", text: "Your yearly plan starts. Cancel any time before."))
        XCTAssertFalse(text.timeline.map(\.text).joined().contains("$"))
        XCTAssertEqual(ProOfferText(choice: .monthly, trial: nil, price: nil).button, "Get TidyAway Pro")
    }

    func testTrialTagAndNamesFollowTheAppStoreLength() {
        XCTAssertEqual(week.tag, "7 DAYS FREE")
        XCTAssertEqual(week.name, "7-day")
        XCTAssertEqual(week.reminderDay, 5)
        let oneWeek = TrialTerms(value: 1, unit: .week)
        XCTAssertEqual(oneWeek.tag, "1 WEEK FREE")
        XCTAssertEqual(oneWeek.days, 7)
        XCTAssertEqual(TrialTerms(value: 3, unit: .day).reminderDay, 1)
        XCTAssertNil(TrialTerms(value: 2, unit: .day).reminderDay, "Too short to remind two days before.")
        let short = ProOfferText(choice: .yearly, trial: TrialTerms(value: 2, unit: .day), price: "$24.99")
        XCTAssertEqual(short.timeline.map(\.day), ["Today", "Day 2"])
    }

    func testYearlyIsListedFirstAndNoWeeklyPlanExists() {
        XCTAssertEqual(ProPlanChoice.allCases, [.yearly, .monthly, .lifetime])
        XCTAssertEqual(Set(ProPlanChoice.allCases.map(\.productID)), ProStore.productIDs)
        XCTAssertFalse(ProStore.productIDs.contains { $0.lowercased().contains("week") })
    }

    func testPerMonthRoundsDown() {
        XCTAssertEqual(ProPricing.perMonth(yearly: Decimal(string: "24.99")!), Decimal(string: "2.08")!)
        XCTAssertEqual(ProPricing.perMonth(yearly: Decimal(string: "39.99")!), Decimal(string: "3.33")!)
        XCTAssertEqual(ProPricing.perMonth(yearly: 12), 1)
    }

    // MARK: Reminder date

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func testReminderIsTwoDaysBeforeTheTrialEnds() {
        // Trial started Dec 2 at 2:30 pm, ends Dec 9 at 2:30 pm: reminder Dec 7 at 2:30 pm (day 5).
        let fire = TrialReminder.fireDate(trialEnds: date(9, 14, 30), now: date(2, 14, 30), calendar: calendar)
        XCTAssertEqual(fire, date(7, 14, 30))
    }

    func testANightReminderMovesToTheMorning() {
        XCTAssertEqual(TrialReminder.fireDate(trialEnds: date(9, 2, 15), now: date(2, 2, 15), calendar: calendar), date(7, 10))
        XCTAssertEqual(TrialReminder.fireDate(trialEnds: date(9, 23, 40), now: date(2, 23, 40), calendar: calendar), date(7, 10))
        XCTAssertEqual(TrialReminder.fireDate(trialEnds: date(9, 21, 0), now: date(2, 21, 0), calendar: calendar), date(7, 10))
        XCTAssertEqual(TrialReminder.fireDate(trialEnds: date(9, 9, 0), now: date(2, 9, 0), calendar: calendar), date(7, 9))
    }

    func testAlwaysAtLeastADayAndAHalfBeforeTheEnd() {
        for hour in 0..<24 {
            let ends = date(9, hour, 30)
            guard let fire = TrialReminder.fireDate(trialEnds: ends, now: date(2, hour, 30), calendar: calendar) else {
                return XCTFail("No reminder for a trial ending at \(hour):30")
            }
            XCTAssertGreaterThanOrEqual(ends.timeIntervalSince(fire), 36 * 3600, "hour \(hour)")
        }
    }

    func testNoReminderWhenItIsAlreadyTooLate() {
        XCTAssertNil(TrialReminder.fireDate(trialEnds: date(9, 14), now: date(8, 14), calendar: calendar))
        XCTAssertNil(TrialReminder.fireDate(trialEnds: date(9, 14), now: date(7, 14), calendar: calendar))
    }

    func testReminderBodySaysWhenAndHowMuch() {
        let body = TrialReminder.body(trialEnds: date(9, 14), price: "$24.99", period: "year", calendar: calendar)
        XCTAssertEqual(body, "On December 9, 2026, $24.99 a year starts. To stop it, cancel before then in Settings, your name, Subscriptions.")
        XCTAssertTrue(TrialReminder.body(trialEnds: date(9, 14), price: nil, period: "year", calendar: calendar).contains("your plan starts"))
    }

    // MARK: Reduce Motion

    func testNoPulseWithReduceMotion() {
        XCTAssertTrue(ProPulse.shouldPulse(active: true, reduceMotion: false, uiTest: false))
        XCTAssertFalse(ProPulse.shouldPulse(active: true, reduceMotion: true, uiTest: false), "Reduce Motion: still.")
        XCTAssertFalse(ProPulse.shouldPulse(active: false, reduceMotion: false, uiTest: false), "No trial: no pulse.")
        XCTAssertFalse(ProPulse.shouldPulse(active: true, reduceMotion: false, uiTest: true), "UI tests: still.")
    }
}
