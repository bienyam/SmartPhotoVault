import SwiftUI

/// What is free and what Pro adds, in one place, so the Pro page and its tests read the same lists.
enum ProPlanLists {
    /// What stays free, word for word what the app does.
    static let alwaysFree: [(text: String, icon: String)] = [
        ("Find and clear large videos, duplicates, screenshots and more", "sparkles"),
        ("Preview any photo or video before you choose it", "eye"),
        ("Archive up to 5 GB, with every copy checked", "archivebox"),
        ("Every archive destination: a drive, Files, iCloud Drive and cloud services", "externaldrive"),
        ("Nothing is deleted without your sign-off and the iOS confirmation", "checkmark.shield"),
        ("Get archived items back, always", "arrow.uturn.backward"),
        ("Favorites are never deleted", "heart"),
        ("Activity record and storage analysis", "list.bullet.rectangle"),
        ("Storage Score and the Storage Checkup", "gauge.with.dots.needle.67percent"),
        ("A monthly check-in reminder", "bell"),
        ("Memories: years, events, one child's page with milestones, this year's best, saving, bringing back and making room", "photo.on.rectangle.angled")
    ]

    static var addedWithPro: [(text: String, icon: String)] {
        [("Smart picks on Free up: look-alike shots, blurry, accidental and more, with one suggestion to review", "sparkles.rectangle.stack"),
         ("Archive without a limit", "infinity"),
         ("Archive groups by event, trip and topic", "rectangle.stack"),
         ("Choose what to archive by album, place and size", "line.3.horizontal.decrease.circle"),
         ("Daily or weekly check-ins, space alerts and reminders before big events", "bell.badge"),
         ("Make archived videos smaller: a smaller copy on this \(Device.name), the full size in your archive", "arrow.down.right.and.arrow.up.left"),
         ("Smart Pro on this \(Device.name): best shots with the reason, screenshots sorted by what they say, and photos already archived", "wand.and.stars"),
         ("Memories: a page for each of your children", "person.2"),
         ("Memories: the best of every year, not just this one", "star"),
         ("Memories: play a year full screen with slow, gentle motion", "play")]
    }
}

/// The one place that explains TidyAway Pro. It never interrupts: people open it from More,
/// or from "See all plans" on the half sheet where a Pro feature starts.
/// Before Pro: "Let TidyAway do the work", the trial timeline when the App Store offers one, the three
/// plans (yearly first), then what stays free and what Pro adds, with the start button pinned below.
struct ProUpgradeView: View {
    @EnvironmentObject private var pro: ProStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var choice = ProPlanChoice.yearly

    /// The lists are longer than one screen, so the button stays pinned at the bottom. At the largest
    /// text sizes it would cover the page, so it sits in the page instead.
    private var pinned: Bool { !typeSize.isAccessibilitySize }
    /// Nothing bought yet (testers included): offer the plans. Otherwise show what is unlocked.
    private var offering: Bool { pro.plan == .none }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    ProOfferHeader(titleID: "pro-title")
                    Text("One-tap clean, Make smaller, unlimited archive.")
                        .font(.subheadline)
                        .foregroundStyle(Brand.muted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                    if offering { ProOfferTimeline(text: pro.offerText(for: choice)) }
                }
                .padding(.vertical, 4)
            }
            Section {
                if offering {
                    if pro.testerAccess {
                        Label("Pro is on for testers. Buying below is free in TestFlight.", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(Brand.safe)
                            .accessibilityIdentifier("pro-tester")
                    }
                    ProPlanPicker(choice: $choice, idPrefix: "pro-")
                        .buttonStyle(.borderless)
                    if !pinned {
                        ProStartButton(choice: choice, id: "pro-start", priceID: "pro-price")
                        ProStoreStatus()
                    }
                    Label("Family Sharing included", systemImage: "person.2")
                        .font(.footnote)
                        .foregroundStyle(Brand.muted)
                        .accessibilityIdentifier("pro-family")
                } else {
                    ProPurchaseControls(part: .plans)
                }
            }
            Section("Always free") {
                ForEach(ProPlanLists.alwaysFree, id: \.text) { item in
                    Label(item.text, systemImage: item.icon)
                }
            }
            Section {
                ForEach(ProPlanLists.addedWithPro, id: \.text) { item in
                    Label(item.text, systemImage: item.icon)
                }
            } header: {
                Text("Added with Pro")
            } footer: {
                if pro.grandfathered && !pro.unlocked {
                    Text("You started on TidyAway 1.0, so smart picks on Free up stay free for you.")
                        .accessibilityIdentifier("pro-grandfathered")
                }
            }
            Section {
                ProPurchaseControls(part: .terms)
            } footer: {
                Text("Pro is optional. Cleaning up your \(Device.name) and getting your photos back stay free.")
            }
        }
        .navigationTitle("TidyAway Pro")
        .navigationBarTitleDisplayMode(.inline)
        // A plan tapped before its price arrived is not bought after this page has gone.
        .onDisappear { pro.cancelQueuedBuy() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pinned && offering {
                VStack(spacing: 6) {
                    ProStartButton(choice: choice, id: "pro-start", priceID: "pro-price")
                    ProStoreStatus()
                }
                .frame(maxWidth: 520)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
                .background(.regularMaterial)
                .overlay(alignment: .top) { Divider() }
            }
        }
    }
}
