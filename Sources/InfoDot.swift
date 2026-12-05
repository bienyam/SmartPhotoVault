import SwiftUI

/// The small (i) after a short line (HARD RULE, owner 2026-12-05: less text, punchy lines, the detail
/// behind an (i); approved copy in mockups/approved/copy-less-text-2026-12-05.html). Tap it for the full
/// explanation in a popover. Nothing is lost: every sentence that used to sit on the screen is in here.
struct InfoDot: View {
    let text: String
    var title: String? = nil
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            Image(systemName: "info.circle")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Brand.primary)
                .padding(6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .padding(-6)
        .accessibilityLabel(title.map { "More about \($0)" } ?? "More info")
        .accessibilityHint(text)
        .popover(isPresented: $showing) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let title { Text(title).font(.headline).foregroundStyle(Brand.ink) }
                    Text(text).font(.subheadline).foregroundStyle(Brand.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(18)
                .frame(maxWidth: 340, alignment: .leading)
            }
            .presentationCompactAdaptation(.popover)
        }
    }
}

/// A short line with its (i) right after it, the pattern every screen uses.
struct ShortLine: View {
    let text: String
    let info: String
    var font: Font = .footnote
    var color: Color = Brand.muted

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(text).font(font).foregroundStyle(color)
                .fixedSize(horizontal: false, vertical: true)
            InfoDot(text: info)
        }
    }
}
