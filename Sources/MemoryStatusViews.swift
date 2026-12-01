import SwiftUI

/// Words and symbols for where a memory lives (mockup legend: On phone, Saved, Both).
extension MemoryStatus {
    var chipTitle: String {
        switch self {
        case .onPhone, .gone: "On phone"
        case .onPhoneAndSaved: "Both"
        case .saved: "Saved"
        }
    }

    /// What VoiceOver says for a chip. Colour is never the only signal.
    var chipAccessibility: String {
        switch self {
        case .onPhone, .gone: "Only on your phone"
        case .onPhoneAndSaved: "On your phone and saved to your drive"
        case .saved: "Saved to your drive, not on your phone"
        }
    }

    /// What VoiceOver says for a thumbnail.
    func thumbnailAccessibility(video: Bool, protected: Bool) -> String {
        let kind = video ? "Video" : "Photo"
        let place: String = switch self {
        case .onPhone, .gone: "only on your phone"
        case .onPhoneAndSaved: "on your phone and saved"
        case .saved: "saved to your drive only"
        }
        return "\(kind), \(place)" + (protected ? ", protected best" : "")
    }
}

/// The status chip (mockup `.chip`): On phone, Saved or Both. `onPhoto` is the frosted version over a picture.
struct MemoryStatusChip: View {
    let status: MemoryStatus
    var onPhoto = false

    var body: some View {
        HStack(spacing: 4) {
            switch status {
            case .onPhone, .gone:
                Image(systemName: "iphone")
            case .onPhoneAndSaved:
                Image(systemName: "iphone")
                Image(systemName: "checkmark")
            case .saved:
                Image(systemName: "cloud")
            }
            Text(status.chipTitle)
        }
        .font(.caption.weight(.semibold))
        .imageScale(.small)
        .padding(.leading, 7)
        .padding(.trailing, 9)
        .padding(.vertical, 5)
        .foregroundStyle(foreground)
        .background(background, in: Capsule())
        .overlay {
            if status == .saved && !onPhoto { Capsule().strokeBorder(Brand.safe, lineWidth: 1.5) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(status.chipAccessibility)
    }

    private var foreground: Color {
        if onPhoto { return Brand.onPhotoGlass }
        return status == .onPhone || status == .gone ? Brand.ink : Brand.safe
    }

    private var background: AnyShapeStyle {
        if onPhoto { return AnyShapeStyle(Brand.photoGlass.opacity(0.42)) }
        switch status {
        case .onPhone, .gone: return AnyShapeStyle(Brand.surface)
        case .onPhoneAndSaved: return AnyShapeStyle(Brand.safeTile)
        case .saved: return AnyShapeStyle(Color.clear)
        }
    }
}

/// Marks over a thumbnail (mockup grid): nothing when only on the phone (the calm default), a green check
/// when also saved, a cloud and a softened picture when only on the drive, and a shield for protected best.
struct MemoryThumbnailMarks: ViewModifier {
    let status: MemoryStatus
    let isProtected: Bool
    var isVideo = false

    func body(content: Content) -> some View {
        content
            .saturation(status == .saved ? 0.35 : 1)
            .brightness(status == .saved ? 0.05 : 0)
            .opacity(status == .saved ? 0.6 : 1)
            .background(status == .saved ? Brand.track : Color.clear)
            .overlay(alignment: .bottomTrailing) {
                switch status {
                case .onPhoneAndSaved:
                    badge("checkmark", fill: AnyShapeStyle(Brand.savedBadge))
                case .saved:
                    badge("cloud", fill: AnyShapeStyle(Brand.photoGlass.opacity(0.5)))
                case .onPhone, .gone:
                    EmptyView()
                }
            }
            .overlay(alignment: .topLeading) {
                if isProtected {
                    Image(systemName: "checkmark.shield")
                        .font(.memory(12, .semibold))
                        .foregroundStyle(Brand.shield)
                        .frame(width: 20, height: 20)
                        .background(Brand.onPhotoGlass.opacity(0.92), in: Circle())
                        .padding(5)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(status.thumbnailAccessibility(video: isVideo, protected: isProtected))
    }

    private func badge(_ symbol: String, fill: AnyShapeStyle) -> some View {
        Image(systemName: symbol)
            .font(.memory(12, .bold))
            .foregroundStyle(Brand.onPhotoGlass)
            .frame(minWidth: 22, minHeight: 22)
            .background(fill, in: Capsule())
            .padding(6)
    }
}

extension View {
    func memoryMarks(_ status: MemoryStatus, protected: Bool, video: Bool = false) -> some View {
        modifier(MemoryThumbnailMarks(status: status, isProtected: protected, isVideo: video))
    }
}

/// "Where a memory lives, at a glance" (mockup legend at the foot of Memories home).
struct MemoryStatusLegend: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Where a memory lives, at a glance")
                .font(.footnote.weight(.semibold)).foregroundStyle(Brand.muted)
            HStack(spacing: 8) {
                MemoryStatusChip(status: .onPhone)
                MemoryStatusChip(status: .saved)
                MemoryStatusChip(status: .onPhoneAndSaved)
            }
            Text("On phone: only on this \(Device.name). Saved: a checked copy is on your own drive, with a small preview here. Both: on your phone and saved.")
                .font(.footnote).foregroundStyle(Brand.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("memory-legend")
    }
}

extension Font {
    /// The mockup's sizes, at the default text size, growing with Dynamic Type so the largest sizes work.
    static func memory(_ size: CGFloat, _ weight: Font.Weight, design: Font.Design = .default) -> Font {
        .system(size: UIFontMetrics.default.scaledValue(for: size), weight: weight, design: design)
    }
}
