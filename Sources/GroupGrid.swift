import SwiftUI

// Group screens as photo grids (1.0.3, D2): pictures, not file names. Tapping a picture that can be
// picked ticks it; the small corner button opens the full-screen preview. The copy that stays is
// locked and marked. Nothing here deletes: the sign-off and Apple's confirmation still follow.

/// The grid's columns: about four pictures across on an iPhone.
enum GroupGrid {
    static let columns = [GridItem(.adaptive(minimum: 84, maximum: 140), spacing: 4)]
}

/// "27 copies · 2.1 GB" at the top of a group screen.
struct GroupSummaryLine: View {
    let text: String
    var note: String? = nil
    /// The detail behind the note's (i) (short-copy rule, owner 2026-12-05).
    var info: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
                .font(.headline).monospacedDigit()
                .foregroundStyle(Brand.ink)
                .accessibilityIdentifier("group-summary")
            if let note, let info {
                ShortLine(text: note, info: info)
                    .accessibilityIdentifier("group-note")
            } else if let note {
                Text(note).font(.footnote).foregroundStyle(Brand.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("group-note")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A section heading in a grid: "3 copies · 48 MB" with "Keep 1" on the right.
struct GridSectionHeader: View {
    let title: String
    var trailing: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Brand.ink)
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing).font(.footnote.weight(.semibold)).foregroundStyle(ArchiveStyle.safeText)
            }
        }
        .padding(.top, 10)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// One photo or video in a group grid.
struct AssetTile: View {
    let asset: AssetRecord
    let selectable: Bool
    let selected: Bool
    /// Set for the copy that stays: "Keeping this one". The tile is locked.
    var keptNote: String? = nil
    /// Opens the full-screen preview at this item.
    var preview: (() -> Void)? = nil
    /// Opens the preview with the file info showing.
    var info: (() -> Void)? = nil
    /// One more action in the touch-and-hold menu (Large videos: Make smaller).
    var extra: PreviewMenuAction? = nil
    let toggle: () -> Void

    private var sizeText: String {
        asset.inICloud ? "\(asset.displayBytes.fileSize) · iCloud"
            : asset.fingerprint == nil ? "Size unknown" : asset.bytes.fileSize
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ZStack(alignment: .topTrailing) {
                picture
                badge
                    .padding(5)
                    .allowsHitTesting(false)
                if let preview {
                    Button(action: preview) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Brand.onViewer)
                            .padding(6)
                            .background(Brand.viewer.opacity(0.55), in: Circle())
                            .frame(minWidth: 36, minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .accessibilityLabel("Preview \(asset.filename)")
                    .accessibilityIdentifier("preview-\(asset.id)")
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(selected ? Brand.primary : (keptNote != nil ? Brand.safe : Color.clear), lineWidth: 3)
            }
            if let keptNote {
                Text(keptNote).font(.caption2.weight(.semibold)).foregroundStyle(ArchiveStyle.safeText)
                    .lineLimit(2)
            } else {
                Text(sizeText).font(.caption2).monospacedDigit().foregroundStyle(Brand.muted).lineLimit(1)
            }
        }
        .previewMenu(assetID: asset.id, tick: tick, open: preview, info: info, extra: extra)
    }

    private var tick: PreviewTick? {
        selectable ? PreviewTick(title: selected ? "Deselect" : "Select", action: toggle) : nil
    }

    /// Picking tiles tick; the kept copy and review-only items open the preview instead.
    @ViewBuilder
    private var picture: some View {
        if selectable {
            Button(action: toggle) {
                AssetCover(assetID: asset.id, side: 300)
                    .overlay { if selected { Brand.primary.opacity(0.18) } }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(selected ? "Selected \(asset.filename)" : "Select \(asset.filename)")
            .accessibilityValue(sizeText)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("select-\(asset.id)")
        } else {
            Button(action: { preview?() }) {
                AssetCover(assetID: asset.id, side: 300)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(keptNote != nil ? "\(asset.filename), kept" : asset.filename)
            .accessibilityValue(keptNote ?? (asset.favorite ? "Favorite, kept" : (asset.keptForGood ? Protection.keptLabel : sizeText)))
            .accessibilityIdentifier("kept-\(asset.id)")
        }
    }

    @ViewBuilder
    private var badge: some View {
        if selectable {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(selected ? Brand.primary : Brand.onViewer)
                .background(Circle().fill(selected ? Brand.onViewer : Brand.viewer.opacity(0.25)))
                .accessibilityHidden(true)
        } else if keptNote != nil {
            Label("KEPT", systemImage: "lock.fill")
                .font(.caption2.weight(.heavy))
                .padding(.horizontal, 6).padding(.vertical, 3)
                .foregroundStyle(Brand.onScoreGood)
                .background(Brand.safe, in: Capsule())
                .accessibilityHidden(true)
        } else if asset.favorite {
            Image(systemName: "heart.fill").font(.footnote).foregroundStyle(Brand.onViewer)
                .padding(5).background(Brand.viewer.opacity(0.45), in: Circle())
                .accessibilityHidden(true)
        } else if asset.keptForGood {
            Image(systemName: Protection.symbol).font(.footnote).foregroundStyle(Brand.onViewer)
                .padding(5).background(Brand.viewer.opacity(0.45), in: Circle())
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Swipe review

/// One by one: swipe right to mark for deleting, left to keep. Swiping only marks; the marks go back
/// to the list's selection, and nothing is deleted until the sign-off and Apple's confirmation there.
struct SwipeReviewView: View {
    let title: String
    let items: [AssetRecord]
    @Binding var selected: Set<String>
    /// Called when the marks change the selection, so the list asks for a fresh sign-off.
    let changed: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// One swipe: the item and whether it was marked for deleting.
    private struct Decision {
        let id: String
        let delete: Bool
    }

    /// Each decision in order, for Undo.
    @State private var decisions: [Decision] = []
    @State private var drag: CGSize = .zero

    private var index: Int { decisions.count }
    private var current: AssetRecord? { index < items.count ? items[index] : nil }
    private var marked: [AssetRecord] {
        let ids = Set(decisions.filter { $0.delete }.map { $0.id })
        return items.filter { ids.contains($0.id) }
    }
    private var markedBytes: Int64 { marked.reduce(0) { $0 + $1.displayBytes } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text(current == nil ? "All \(items.count.formatted()) looked at" : "\(min(index + 1, items.count).formatted()) of \(items.count.formatted())")
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(Brand.muted)
                    .accessibilityIdentifier("swipe-position")
                ZStack {
                    if let current {
                        card(current)
                            .id(current.id)
                            .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.asymmetric(insertion: AnyTransition.scale(scale: 0.95).combined(with: AnyTransition.opacity), removal: AnyTransition.opacity))
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 54)).foregroundStyle(Brand.safe)
                            Text("Tap Done to take your picks back to the list.")
                                .font(.subheadline).foregroundStyle(Brand.muted)
                                .multilineTextAlignment(.center)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 12) {
                    Button { decide(false) } label: {
                        Label("Keep", systemImage: "arrow.left")
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(ArchiveOutlineStyle())
                    .disabled(current == nil)
                    .accessibilityIdentifier("swipe-keep")
                    Button { decide(true) } label: {
                        Label("Delete", systemImage: "arrow.right")
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(ArchiveButtonStyle())
                    .disabled(current == nil)
                    .accessibilityLabel("Mark to delete")
                    .accessibilityIdentifier("swipe-delete")
                }
                HStack(spacing: 6) {
                    Text("\(marked.count.formatted()) to delete · \(markedBytes.fileSize)")
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(Brand.ink)
                        .accessibilityIdentifier("swipe-count")
                    Spacer()
                    Button("Undo") {
                        guard !decisions.isEmpty else { return }
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { _ = decisions.removeLast() }
                    }
                    .font(.subheadline.weight(.bold))
                    .tint(ArchiveStyle.link)
                    .disabled(decisions.isEmpty)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("swipe-undo")
                }
                Text("Swiping only marks. Nothing is deleted until you sign off and Apple confirms.")
                    .font(.footnote).foregroundStyle(Brand.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
            .background(Brand.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("swipe-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { finish() }.accessibilityIdentifier("swipe-done")
                }
            }
        }
    }

    private func card(_ asset: AssetRecord) -> some View {
        AssetCover(assetID: asset.id, side: 900)
            .aspectRatio(3 / 4, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(alignment: .top) {
                if abs(drag.width) > 30 {
                    Text(drag.width > 0 ? "DELETE" : "KEEP")
                        .font(.title3.weight(.heavy))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .foregroundStyle(drag.width > 0 ? Brand.primary : Brand.safe)
                        .background(Brand.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(14)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottomLeading) {
                Text(asset.displayBytes.fileSize)
                    .font(.footnote.weight(.bold)).monospacedDigit()
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .foregroundStyle(Brand.onPhotoGlass)
                    .background(Brand.photoGlass.opacity(0.6), in: Capsule())
                    .padding(12)
            }
            .offset(x: drag.width, y: drag.height * 0.2)
            .rotationEffect(.degrees(reduceMotion ? 0 : Double(drag.width / 25)))
            .gesture(
                DragGesture()
                    .onChanged { drag = $0.translation }
                    .onEnded { value in
                        if value.translation.width > 110 { decide(true) }
                        else if value.translation.width < -110 { decide(false) }
                        else { withAnimation(.spring()) { drag = .zero } }
                    }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(asset.filename), \(asset.displayBytes.fileSize)")
            .accessibilityHint("Swipe right to mark it for deleting, left to keep it")
            .accessibilityIdentifier("swipe-card")
    }

    private func decide(_ delete: Bool) {
        guard let current else { return }
        drag = .zero
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            decisions.append(Decision(id: current.id, delete: delete))
        }
    }

    /// The marks go back to the list: delete marks are ticked, keep marks unticked.
    private func finish() {
        guard !decisions.isEmpty else {
            dismiss()
            return
        }
        var picked = selected
        for decision in decisions {
            if decision.delete { picked.insert(decision.id) } else { picked.remove(decision.id) }
        }
        if picked != selected {
            selected = picked
            changed()
        }
        dismiss()
    }
}
