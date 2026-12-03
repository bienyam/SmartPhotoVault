import StoreKit
import SwiftUI

// MARK: - A Pro feature, on a half sheet

/// What a locked row says about itself when tapped.
struct ProOffer: Identifiable {
    let id: String
    let title: String
    /// Follows the title: "groups look-alike shots…"
    let what: String
    /// The person's own numbers, when there are any.
    let found: String?
    let symbol: String
}

/// "Let TidyAway do the work": the feature that was tapped, the trial timeline, the three plans
/// (yearly first and picked), one button, then Family Sharing, Restore purchases and Not now.
/// Opens only when a PRO item is tapped, never at launch. Prices and the trial come from the App Store.
struct ProFeatureSheet: View {
    let offer: ProOffer
    @EnvironmentObject private var pro: ProStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var showPlans = false
    @State private var choice = ProPlanChoice.yearly

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ProOfferHeader(titleID: "pro-sheet-title")
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: offer.symbol)
                        .font(.title3)
                        .foregroundStyle(Brand.caution)
                        .frame(width: 44, height: 44)
                        .background(Brand.lookTile, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityHidden(true)
                    (Text(offer.title).fontWeight(.bold).foregroundColor(Brand.ink)
                        + Text(" \(offer.what)").foregroundColor(Brand.muted))
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("pro-sheet-feature")
                }
                if let found = offer.found {
                    Label(found, systemImage: "checkmark")
                        .font(.subheadline)
                        .foregroundStyle(Brand.ink)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Brand.safeTile, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .accessibilityIdentifier("pro-sheet-found")
                }
                ProOfferTimeline(text: pro.offerText(for: choice))
                ProPlanPicker(choice: $choice, idPrefix: "pro-sheet-")
                ProStartButton(choice: choice, id: "pro-sheet-start", priceID: "pro-sheet-price")
                ProStoreStatus()
                ProOfferFooter(restoreID: "pro-sheet-restore") {
                    Button("Not now") { dismiss() }
                        .font(.subheadline)
                        .tint(Brand.muted)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("pro-sheet-not-now")
                }
                HStack(spacing: 16) {
                    Button("See all plans") { showPlans = true }
                        .font(.footnote.weight(.semibold))
                        .tint(ArchiveStyle.link)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("pro-sheet-plans")
                    Button("Terms of Use") { openURL(ProPurchaseControls.termsURL) }
                    Button("Privacy Policy") { openURL(ProPurchaseControls.privacyURL) }
                }
                .font(.caption)
                .tint(Brand.muted)
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, 22)
            .padding(.top, 26)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity)
        }
        .background(Brand.background)
        // The timeline and the three plans need the full height; the sheet still swipes away.
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onChange(of: pro.unlocked) { _, unlocked in
            if unlocked { dismiss() }
        }
        // "Not now", a swipe down or leaving the screen: a plan queued here is not bought later.
        .onDisappear { pro.cancelQueuedBuy() }
        .sheet(isPresented: $showPlans) {
            NavigationStack {
                ProUpgradeView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Close") { showPlans = false } }
                    }
            }
            .environmentObject(pro)
        }
    }
}

extension View {
    /// Opens the half sheet for a Pro feature. Used wherever a PRO item can be tapped.
    func proSheet(_ offer: Binding<ProOffer?>, pro: ProStore) -> some View {
        sheet(item: offer) { ProFeatureSheet(offer: $0).environmentObject(pro) }
    }
}

// MARK: - The parts the sheet and the Pro page share

/// PRO badge and "Let TidyAway do the work", centred.
struct ProOfferHeader: View {
    let titleID: String

    var body: some View {
        VStack(spacing: 8) {
            ProBadge()
            Text(ProOfferText.headline)
                .font(.title2.weight(.heavy))
                .foregroundStyle(Brand.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(titleID)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Today, Day 5, Day 7: exactly when billing starts. Only while a free trial applies to the chosen plan.
struct ProOfferTimeline: View {
    let text: ProOfferText

    var body: some View {
        if !text.timeline.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(text.timeline.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 0) {
                            Circle()
                                .fill(index == 0 ? Brand.trialTag : Brand.primary)
                                .frame(width: 12, height: 12)
                                .padding(.top, 4)
                            if index < text.timeline.count - 1 {
                                Rectangle().fill(Brand.track).frame(width: 2).frame(maxHeight: .infinity)
                            }
                        }
                        .frame(width: 12)
                        .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.day).font(.subheadline.weight(.heavy)).foregroundStyle(Brand.ink)
                            Text(step.text).font(.subheadline).foregroundStyle(Brand.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.bottom, index < text.timeline.count - 1 ? 12 : 0)
                    }
                    // The joining line runs the height of the words beside it.
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Brand.cardEdge, lineWidth: 1))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("pro-timeline")
        }
    }
}

/// Yearly (picked, with "7 DAYS FREE" and its price a month), Monthly, Lifetime. Tapping a plan only
/// picks it; the button below buys.
struct ProPlanPicker: View {
    @Binding var choice: ProPlanChoice
    /// "pro-sheet-" on the sheet, "pro-" on the Pro page, so the two never share an identifier.
    var idPrefix = "pro-"
    @EnvironmentObject private var pro: ProStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Monthly, yearly, or once for life. Your choice.")
                .font(.footnote)
                .foregroundStyle(Brand.muted)
            ForEach(ProPlanChoice.allCases) { plan in
                row(plan)
            }
        }
    }

    private func row(_ plan: ProPlanChoice) -> some View {
        let picked = plan == choice
        let product = pro.product(for: plan)
        let trial = pro.trial(for: plan)
        return Button {
            Haptics.light()
            choice = plan
        } label: {
            HStack(spacing: 12) {
                Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(picked ? Brand.primary : Brand.muted)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(plan.title).font(.headline).foregroundStyle(Brand.ink)
                        if let trial { ProTrialTagLabel(text: trial.tag) }
                    }
                    Text(detail(plan, product: product))
                        .font(.caption)
                        .foregroundStyle(Brand.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if let product {
                    Text(plan == .yearly ? ProPricing.perMonthLabel(product) : product.displayPrice)
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(Brand.ink)
                } else if pro.loadingProducts || pro.waitingToBuy == plan.productID {
                    ProgressView().accessibilityLabel("Getting the price")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(picked ? Brand.surface : Brand.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(picked ? Brand.primary : Brand.cardEdge, lineWidth: picked ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(idPrefix + plan.rawValue)
    }

    private func detail(_ plan: ProPlanChoice, product: Product?) -> String {
        switch plan {
        case .yearly: return product.map { "\($0.displayPrice) a year" } ?? "Billed once a year"
        case .monthly: return "Billed each month. Cancel any time."
        case .lifetime: return "Pay once, keep Pro."
        }
    }
}

/// The one button: "Start 7-day free trial" (pulsing) while the trial applies, otherwise the plan
/// and its price. Under it, the terms Apple asks for next to the button.
struct ProStartButton: View {
    let choice: ProPlanChoice
    let id: String
    let priceID: String
    @EnvironmentObject private var pro: ProStore

    var body: some View {
        let text = pro.offerText(for: choice)
        let waiting = pro.product(for: choice) == nil && (pro.loadingProducts || pro.waitingToBuy == choice.productID)
        VStack(spacing: 8) {
            Button {
                Task { await pro.buy(choice.productID) }
            } label: {
                HStack(spacing: 8) {
                    Text(text.button)
                    if waiting {
                        ProgressView().tint(ArchiveStyle.onAction).accessibilityLabel("Getting the price")
                    }
                }
            }
            .buttonStyle(ArchiveButtonStyle())
            .proPulse(cornerRadius: 18, active: text.trial != nil)
            .disabled(pro.busy)
            .accessibilityIdentifier(id)
            Text(text.priceLine ?? (waiting
                ? "Getting the price from the App Store…"
                : "The price is shown by the App Store before you pay."))
                .font(.footnote)
                .foregroundStyle(Brand.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier(priceID)
        }
    }
}

/// "Connecting to the App Store…" and any notice from it.
struct ProStoreStatus: View {
    @EnvironmentObject private var pro: ProStore

    var body: some View {
        if pro.connecting {
            HStack(spacing: 8) {
                ProgressView()
                Text("Connecting to the App Store…")
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Brand.muted)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        }
        if let notice = pro.notice {
            Text(notice).font(.footnote).foregroundStyle(Brand.caution)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
        }
    }
}

/// Family Sharing included · Restore purchases · (Not now on the sheet).
struct ProOfferFooter<Extra: View>: View {
    let restoreID: String
    @ViewBuilder var extra: Extra
    @EnvironmentObject private var pro: ProStore

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) { parts }
            VStack(spacing: 4) { parts }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var parts: some View {
        Label("Family Sharing included", systemImage: "person.2")
            .font(.footnote)
            .foregroundStyle(Brand.muted)
            .accessibilityIdentifier("pro-family")
        Button("Restore purchases") { Task { await pro.restore() } }
            .font(.footnote.weight(.semibold))
            .tint(ArchiveStyle.link)
            .frame(minHeight: 44)
            .disabled(pro.busy)
            .accessibilityIdentifier(restoreID)
        extra
    }
}
