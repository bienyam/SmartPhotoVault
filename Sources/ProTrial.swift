import Foundation
import StoreKit
import SwiftUI
import UserNotifications

// The free trial, as the Pro sheet and Pro page present it (dev round item 8).
// Length, prices and eligibility all come from StoreKit; nothing here is hard-coded but the wording.

/// A free trial the App Store offers this Apple Account, such as 7 days.
struct TrialTerms: Equatable {
    let value: Int
    let unit: Product.SubscriptionPeriod.Unit

    /// The trial in days, for the timeline. Months count as 30 days and years as 365.
    var days: Int {
        switch unit {
        case .day: return value
        case .week: return value * 7
        case .month: return value * 30
        case .year: return value * 365
        @unknown default: return value
        }
    }

    /// "7-day", as in "Start 7-day free trial".
    var name: String { ProStore.trialName(value, unit) }
    /// "7 days", as in "7 days free, then…".
    var length: String { ProStore.trialLength(value, unit) }
    /// The tag on the yearly plan and on PRO entry cards: "7 DAYS FREE".
    var tag: String { "\(length.uppercased()) FREE" }
    /// The day of the trial the reminder arrives on (day 5 of 7). None for trials too short to remind.
    var reminderDay: Int? {
        days > TrialReminder.daysBefore ? days - TrialReminder.daysBefore : nil
    }
}

/// The three ways to get Pro, in the order the sheet lists them. Yearly comes first and is picked.
enum ProPlanChoice: String, CaseIterable, Identifiable {
    case yearly, monthly, lifetime

    var id: String { rawValue }

    var productID: String {
        switch self {
        case .yearly: return ProStore.yearlyID
        case .monthly: return ProStore.monthlyID
        case .lifetime: return ProStore.lifetimeID
        }
    }

    var title: String {
        switch self {
        case .yearly: return "Yearly"
        case .monthly: return "Monthly"
        case .lifetime: return "Lifetime"
        }
    }

    /// "year" or "month"; nil for lifetime.
    var period: String? {
        switch self {
        case .yearly: return "year"
        case .monthly: return "month"
        case .lifetime: return nil
        }
    }
}

/// Every sentence the Pro sheet and page say about the chosen plan. Pure, so the trial and
/// no-trial wording can be tested without the App Store.
struct ProOfferText: Equatable {
    struct Step: Equatable {
        let day: String
        let text: String
    }

    let choice: ProPlanChoice
    /// The free trial for the chosen plan. Nil when the App Store offers none or this account had one.
    let trial: TrialTerms?
    /// The chosen plan's price from the App Store, such as "$24.99". Nil until it arrives.
    let price: String?

    static let headline = "Let TidyAway do the work"

    var button: String {
        if let trial { return "Start \(trial.name) free trial" }
        guard let price else { return "Get TidyAway Pro" }
        switch choice {
        case .yearly: return "Get Pro · \(price) a year"
        case .monthly: return "Get Pro · \(price) a month"
        case .lifetime: return "Get Pro once · \(price)"
        }
    }

    /// The terms right under the button. Nil while the price is on its way.
    var priceLine: String? {
        guard let price else { return nil }
        if let trial, let period = choice.period {
            return "\(trial.length) free, then \(price) a \(period). Cancel any time in Settings."
        }
        switch choice {
        case .yearly: return "\(price) a year, renewing each year until you cancel. Cancel any time in Settings."
        case .monthly: return "\(price) a month, renewing each month until you cancel. Cancel any time in Settings."
        case .lifetime: return "\(price) once. No subscription."
        }
    }

    /// Today, the reminder, and the day the plan starts. Empty without a trial.
    var timeline: [Step] {
        guard let trial, let period = choice.period else { return [] }
        var steps = [Step(day: "Today", text: "Every Pro feature opens")]
        if let reminder = trial.reminderDay {
            steps.append(Step(day: "Day \(reminder)", text: "We remind you the trial ends soon"))
        }
        let starts = price.map { "\($0) a \(period) starts" } ?? "Your \(choice.title.lowercased()) plan starts"
        steps.append(Step(day: "Day \(trial.days)", text: "\(starts). Cancel any time before."))
        return steps
    }
}

enum ProPricing {
    /// The yearly price as a month, rounded down to the cent so it never reads higher than it is:
    /// $24.99 a year is $2.08 a month.
    static func perMonth(yearly: Decimal) -> Decimal {
        var month = yearly / 12
        var rounded = Decimal()
        NSDecimalRound(&rounded, &month, 2, .down)
        return rounded
    }

    /// "$2.08/mo", in the App Store's currency.
    static func perMonthLabel(_ yearly: Product) -> String {
        "\(perMonth(yearly: yearly.price).formatted(yearly.priceFormatStyle))/mo"
    }
}

/// The reminder two days before a free trial ends. A local notification, sent only when
/// notifications are allowed. Permission is never asked at launch: only right after a trial starts,
/// the moment the reminder is promised, and only if it was never asked before.
enum TrialReminder {
    static let id = "pro-trial-reminder"
    static let daysBefore = 2
    /// Reminders land in the day, not the small hours.
    static let earliestHour = 9
    static let latestHour = 21
    static let fallbackHour = 10

    /// When the reminder goes off: two days before the trial ends, moved to 10 am when that would
    /// be at night. Nil when that moment has already passed.
    static func fireDate(trialEnds: Date, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard var date = calendar.date(byAdding: .day, value: -daysBefore, to: trialEnds) else { return nil }
        let hour = calendar.component(.hour, from: date)
        if hour < earliestHour || hour >= latestHour,
           let daytime = calendar.date(bySettingHour: fallbackHour, minute: 0, second: 0, of: date) {
            date = daytime
        }
        return date > now.addingTimeInterval(60) ? date : nil
    }

    static func body(trialEnds: Date, price: String?, period: String?, calendar: Calendar = .current) -> String {
        let style = Date.FormatStyle(date: .long, time: .omitted, locale: calendar.locale ?? .current,
                                     calendar: calendar, timeZone: calendar.timeZone)
        let day = trialEnds.formatted(style)
        let plan = price.flatMap { price in period.map { "\(price) a \($0)" } } ?? "your plan"
        return "On \(day), \(plan) starts. To stop it, cancel before then in Settings, your name, Subscriptions."
    }

    /// Schedules the reminder for a trial that has just started.
    static func schedule(trialEnds: Date, price: String?, period: String?) async {
        guard !LaunchFlags.has("--demo"), let fire = fireDate(trialEnds: trialEnds) else { return }
        let center = UNUserNotificationCenter.current()
        var status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            status = await center.notificationSettings().authorizationStatus
        }
        guard status == .authorized || status == .provisional || status == .ephemeral else { return }
        let content = UNMutableNotificationContent()
        content.title = "Your TidyAway Pro trial ends in \(daysBefore) days"
        content.body = body(trialEnds: trialEnds, price: price, period: period)
        content.sound = .default
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    /// The trial was cancelled, or became lifetime: nothing to remind about.
    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }
}

/// The trial the App Store offers this account on the yearly plan, for the "7 DAYS FREE" tags on
/// PRO entry cards. Set once at the root; nil (no tag) everywhere else and once the trial is used.
private struct ProTrialKey: EnvironmentKey {
    static let defaultValue: TrialTerms? = nil
}

extension EnvironmentValues {
    var proTrial: TrialTerms? {
        get { self[ProTrialKey.self] }
        set { self[ProTrialKey.self] = newValue }
    }
}

/// The gentle pulse that makes the trial stand out: a tangerine ring that grows out of the edge and
/// fades. Never with Reduce Motion, and never in UI tests, where an endless animation slows every step.
struct ProPulse: ViewModifier {
    var cornerRadius: CGFloat
    var active: Bool
    /// How many times it pulses when it comes on screen. Nil keeps it going.
    var repeats: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var out = false

    static func shouldPulse(active: Bool, reduceMotion: Bool, uiTest: Bool = LaunchFlags.has("--skip-welcome")) -> Bool {
        active && !reduceMotion && !uiTest
    }

    func body(content: Content) -> some View {
        content.overlay {
            if Self.shouldPulse(active: active, reduceMotion: reduceMotion) {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Brand.primary, lineWidth: 2)
                    .padding(out ? -9 : 0)
                    .opacity(out ? 0 : 0.6)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .onAppear {
                        out = false
                        let base = Animation.easeOut(duration: 1.6)
                        let animation = repeats.map { base.repeatCount($0, autoreverses: false) } ?? base.repeatForever(autoreverses: false)
                        withAnimation(animation) { out = true }
                    }
            }
        }
    }
}

extension View {
    func proPulse(cornerRadius: CGFloat, active: Bool = true, repeats: Int? = nil) -> some View {
        modifier(ProPulse(cornerRadius: cornerRadius, active: active, repeats: repeats))
    }
}

/// "7 DAYS FREE": green, because it costs nothing.
struct ProTrialTagLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption2.weight(.heavy))
            .tracking(0.4)
            .lineLimit(1)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .foregroundStyle(Brand.onTrialTag)
            .background(Brand.trialTag, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .accessibilityIdentifier("pro-trial-tag")
    }
}

/// The trial tag beside a PRO badge. Shows nothing when there is no trial for this account.
struct ProTrialTag: View {
    @Environment(\.proTrial) private var trial

    var body: some View {
        if let trial { ProTrialTagLabel(text: trial.tag) }
    }
}

/// A PRO entry card placed next to the group it acts on, such as "Clear all 312 but the best".
/// PRO badge, the action, "7 DAYS FREE" when the trial is open to this account, and a short pulse
/// when it comes on screen. The caller decides what a tap does (usually the Pro half sheet).
struct ProEntryCard: View {
    let title: String
    var detail: String? = nil
    var accessibilityID = "pro-entry"
    let action: () -> Void
    @Environment(\.proTrial) private var trial

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        ProBadge()
                        Text(title).font(.headline).foregroundStyle(Brand.ink)
                            .multilineTextAlignment(.leading)
                    }
                    if let detail {
                        Text(detail).font(.footnote).foregroundStyle(Brand.muted)
                            .multilineTextAlignment(.leading)
                    }
                    if let trial { ProTrialTagLabel(text: trial.tag) }
                }
                Spacer(minLength: 8)
                Text(trial == nil ? "See ›" : "Try ›")
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(Brand.primary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Brand.primary, lineWidth: 1.5))
            .proPulse(cornerRadius: 16, active: trial != nil, repeats: 3)
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Available in TidyAway Pro")
        .accessibilityIdentifier(accessibilityID)
    }
}
