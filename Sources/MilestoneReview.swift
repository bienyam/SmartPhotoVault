import SwiftUI
import Photos

/// "AI suggests, you decide" for milestones (mockup screen 4): one at a time, a plain reason, and three
/// answers. Keeping protects the cover; "Not this one" is remembered and never asked again.
struct MilestoneReview: View {
    enum Phase { case asking, renaming, kept, skipped }

    let milestones: [MemoryMilestone]
    let children: [MemoryChild]
    let demo: Bool
    var openChild: ((String) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var phase = Phase.asking
    @State private var name = ""
    @State private var keptName = ""

    private var current: MemoryMilestone? { milestones.indices.contains(index) ? milestones[index] : nil }
    private func child(_ milestone: MemoryMilestone) -> MemoryChild? { children.first { $0.id == milestone.childID } }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let current {
                    VStack(alignment: .leading, spacing: 14) {
                        switch phase {
                        case .asking, .renaming:
                            MemoryPhoto(photoID: current.coverPhotoID)
                                .frame(height: 330)
                                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                            if phase == .asking { asking(current) } else { renaming(current) }
                        case .kept:
                            VStack(spacing: 12) {
                                MemoryDoneMark().padding(.top, 30)
                                Text("Kept as a milestone").font(.title2.weight(.bold)).foregroundStyle(Brand.ink)
                                Text(keptName).font(.headline).foregroundStyle(Brand.ink)
                                if let line = dateLine(current, old: true) { Text(line).font(.callout).foregroundStyle(Brand.muted) }
                            }
                            .frame(maxWidth: .infinity)
                            .multilineTextAlignment(.center)
                            MemoryInfoCard(symbol: "checkmark.shield", title: "Now protected",
                                           text: "It stays on your phone in full quality and is never suggested for deleting.")
                        case .skipped:
                            VStack(spacing: 12) {
                                MemoryDoneMark(soft: true).padding(.top, 30)
                                Text("Okay, not this one").font(.title2.weight(.bold)).foregroundStyle(Brand.ink)
                                Text("TidyAway won't suggest it again. The pictures stay right where they are.")
                                    .font(.callout).foregroundStyle(Brand.muted)
                            }
                            .frame(maxWidth: .infinity)
                            .multilineTextAlignment(.center)
                        }
                    }
                    .padding(20)
                }
            }
            .safeAreaInset(edge: .bottom) { footer.padding(.horizontal, 20).padding(.top, 10).background(Brand.backdrop) }
            .background(Brand.backdrop.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Label("Suggestion \(min(index + 1, milestones.count)) of \(milestones.count)", systemImage: "sparkle")
                        .labelStyle(.titleAndIcon)
                        .font(.caption.weight(.bold)).foregroundStyle(Brand.primary)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .accessibilityIdentifier("milestone-review")
    }

    @ViewBuilder private func asking(_ milestone: MemoryMilestone) -> some View {
        Text(MilestoneReview.heading(milestone)).font(.system(size: 28, weight: .bold)).foregroundStyle(Brand.ink)
        if let line = dateLine(milestone, old: false) { Text(line).font(.callout).foregroundStyle(Brand.muted) }
        Text("Keep as a milestone?").font(.headline).foregroundStyle(Brand.ink)
        if let reason = milestone.reason {
            Label("Why this one: \(reason.prefix(1).lowercased() + reason.dropFirst())", systemImage: "info.circle")
                .font(.footnote).foregroundStyle(Brand.muted)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Brand.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    @ViewBuilder private func renaming(_ milestone: MemoryMilestone) -> some View {
        Text("What would you call it?").font(.system(size: 28, weight: .bold)).foregroundStyle(Brand.ink)
        TextField(milestone.title, text: $name)
            .font(.title3.weight(.semibold))
            .padding(14)
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Brand.primary, lineWidth: 1.5))
            .onChange(of: name) { _, value in if value.count > 40 { name = String(value.prefix(40)) } }
            .accessibilityIdentifier("milestone-name")
    }

    @ViewBuilder private var footer: some View {
        VStack(spacing: 8) {
            switch phase {
            case .asking:
                MemoryPrimaryButton(title: "Confirm", systemImage: "checkmark") { decide(keep: true, title: nil) }
                    .accessibilityIdentifier("milestone-confirm")
                HStack(spacing: 8) {
                    MemorySoftButton(title: "Rename", systemImage: "pencil") {
                        name = current?.title ?? ""
                        phase = .renaming
                    }
                    MemorySoftButton(title: "Not this one") { decide(keep: false, title: nil) }
                        .accessibilityIdentifier("milestone-skip")
                }
            case .renaming:
                MemoryPrimaryButton(title: "Keep with this name") {
                    let trimmed = name.trimmingCharacters(in: .whitespaces)
                    decide(keep: true, title: trimmed.isEmpty ? nil : trimmed)
                }
                Button("Back") { phase = .asking }
                    .font(.callout.weight(.semibold)).foregroundStyle(Brand.primary).frame(maxWidth: .infinity, minHeight: 46)
            case .kept:
                if let current, let child = child(current), let openChild {
                    MemoryPrimaryButton(title: "See \(child.name)'s page") {
                        dismiss()
                        openChild(child.id)
                    }
                } else {
                    MemoryPrimaryButton(title: "Done") { dismiss() }
                }
                if index + 1 < milestones.count {
                    let left = milestones.count - index - 1
                    Button(left == 1 ? "1 more suggestion" : "\(left) more suggestions") { next() }
                        .font(.callout.weight(.semibold)).foregroundStyle(Brand.primary).frame(maxWidth: .infinity, minHeight: 46)
                        .accessibilityIdentifier("milestone-next")
                }
            case .skipped:
                MemoryPrimaryButton(title: index + 1 < milestones.count ? "Next suggestion" : "Done") { next() }
                    .accessibilityIdentifier("milestone-next")
            }
        }
        .padding(.bottom, 10)
    }

    /// "Looks like Abby's first steps" for a guess; the plain name otherwise.
    static func heading(_ milestone: MemoryMilestone) -> String {
        MilestoneRules.isGuess(milestone.ruleID) ? "Looks like \(milestone.title)" : milestone.title
    }

    /// "Jun 12, 2025 · Abby was 9 months old", or after keeping "Jun 12, 2025 · 9 months old".
    private func dateLine(_ milestone: MemoryMilestone, old: Bool) -> String? {
        guard let date = milestone.date else { return nil }
        let day = date.formatted(.dateTime.month(.abbreviated).day().year())
        guard let child = child(milestone), let age = ChildAge.long(born: child.birthDate, at: date) else { return day }
        return old ? "\(day) · \(age) old" : "\(day) · \(child.name) was \(age) old"
    }

    private func decide(keep: Bool, title: String?) {
        guard let current else { return }
        keptName = title ?? current.title
        if !demo {
            let id = current.id
            Task.detached(priority: .userInitiated) {
                guard let store = try? MemoryStore.openDefault() else { return }
                try? store.decide(milestoneID: id, keep: keep, title: title)
                try? Protection.reload(from: store)
            }
        }
        phase = keep ? .kept : .skipped
    }

    private func next() {
        if index + 1 < milestones.count {
            index += 1
            phase = .asking
        } else {
            dismiss()
        }
    }
}
