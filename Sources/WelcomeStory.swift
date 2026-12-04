import Photos
import SwiftUI

/// First launch (dev round items 2 and 3, mockups/1.0.3/walkthrough.html, scenes Welcome 1 to 4).
/// Slide 1 asks for Photos access with one button, which leads straight to Apple's dialog. The moment
/// access is granted the real scan starts, and slides 2 to 4 each show one feature working while a strip
/// at the bottom follows that scan. The last slide opens Free up, where the numbers are ready or nearly so.
/// If access is limited the scan covers the chosen photos; if it is refused the slides carry on and Free up
/// shows its usual "Open Settings" card. No paywall and no trial offer follow the welcome.
struct WelcomeStoryView: View {
    @ObservedObject var model: DashboardModel
    let start: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var slide = 0
    @State private var asking = false

    static let lastSlide = 3

    var body: some View {
        ZStack {
            Brand.background.ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                Group {
                    VStack(alignment: .leading, spacing: 14) {
                        if !typeSize.isAccessibilitySize {
                            art
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(Brand.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Brand.cardEdge))
                                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                                .accessibilityHidden(true)
                        }
                        copy
                    }
                    .id(slide)
                    .transition(slideTransition)
                }
                .frame(maxHeight: .infinity)
                if slide > 0 {
                    WelcomeScanStrip(model: model, lastSlide: slide == Self.lastSlide)
                        .padding(.top, 12)
                        .transition(.opacity)
                }
                WelcomeDots(current: slide, count: Self.lastSlide + 1)
                    .padding(.vertical, 14)
                mainButton
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .easeInOut(duration: 0.45), value: slide)
    }

    private var slideTransition: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                              removal: .move(edge: .leading).combined(with: .opacity))
    }

    // MARK: - Pieces

    private var topBar: some View {
        HStack {
            Spacer()
            // Not on slide 1: that slide leads only to Apple's dialog. Never on the last one.
            if slide > 0 && slide < Self.lastSlide {
                Button("Skip") { show(Self.lastSlide) }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Brand.primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Brand.surface, in: Capsule())
                    .accessibilityIdentifier("welcome-skip")
            }
        }
        .frame(height: 44)
    }

    @ViewBuilder
    private var art: some View {
        switch slide {
        case 0: LibraryArt(animate: !reduceMotion)
        case 1: LookAlikesArt(animate: !reduceMotion)
        case 2: SmallerVideoArt(animate: !reduceMotion)
        default: MoveOutArt(animate: !reduceMotion)
        }
    }

    private var copy: some View {
        let words = Self.words[slide]
        return VStack(alignment: .leading, spacing: 8) {
            Text(words.headline)
                .font(.title.weight(.heavy))
                .foregroundStyle(Brand.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(words.lead)
                .font(.subheadline)
                .foregroundStyle(Brand.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("welcome-slide-\(slide)")
    }

    private var mainButton: some View {
        Button {
            switch slide {
            case 0: askForPhotos()
            case Self.lastSlide: start()
            default: show(slide + 1)
            }
        } label: {
            Group {
                if asking { ProgressView().tint(Brand.onPrimary) } else { Text(buttonTitle) }
            }
            .font(.headline)
            .foregroundStyle(Brand.onPrimary)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Brand.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(asking)
        .accessibilityIdentifier(buttonID)
    }

    private var buttonTitle: String {
        switch slide {
        case 0: return "Allow photo access"
        case Self.lastSlide: return "See what I can clear"
        default: return "Next"
        }
    }

    private var buttonID: String {
        switch slide {
        case 0: return "welcome-allow"
        case Self.lastSlide: return "welcome-finish"
        default: return "welcome-next"
        }
    }

    private func show(_ next: Int) { slide = min(max(next, 0), Self.lastSlide) }

    /// Apple's own dialog, then on to slide 2 whatever the answer. With access, the real scan starts now.
    private func askForPhotos() {
        guard !asking else { return }
        asking = true
        Task { @MainActor in
            let access = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            model.refreshAuthorization()
            if access == .authorized || access == .limited {
                model.startDuplicateScan()
                TrainingVideo.afterPhotoAccess(access)
            }
            asking = false
            show(1)
        }
    }

    struct Words {
        let headline: String
        let lead: String
    }

    static let words: [Words] = [
        Words(headline: "Find the clutter you didn't know you were keeping",
              lead: "TidyAway looks through your photos on this \(Device.name). Nothing is uploaded."),
        Words(headline: "Keep the best shot. Clear the rest.",
              lead: "Copies and look-alikes group themselves, with the best one marked. Favorites are never touched."),
        Words(headline: "Make big videos smaller",
              lead: "Keep them on your \(Device.name) at a fraction of the size. The full-size original goes to your archive first."),
        Words(headline: "Move it out. Get it back.",
              lead: "Copy photos to your own drive, Google Drive, OneDrive or Dropbox, checked file by file. Nothing is deleted without your OK and Apple's confirmation.")
    ]
}

/// The training video (owner, 2026-12-02): a short professional film of the main features that plays
/// right after Photos access is granted, while the scan runs. It isn't made yet. This is its one hook:
/// the welcome calls it the moment access is granted, after the scan has started. Present the video from here.
enum TrainingVideo {
    @MainActor static func afterPhotoAccess(_ access: PHAuthorizationStatus) {}
}

// MARK: - The strip that follows the real scan

/// Slides 2 to 4: the real scan, counting up. Biggest finds come first, so the found figure grows early.
/// Says "found", never "freed": nothing has been removed.
struct WelcomeScanStrip: View {
    @ObservedObject var model: DashboardModel
    let lastSlide: Bool

    private var refused: Bool { model.authorization == .denied || model.authorization == .restricted }
    private var fraction: Double {
        guard model.total > 0 else { return 0 }
        return min(1, Double(model.completed) / Double(model.total))
    }
    private var finished: Bool { !model.isScanning && model.rescue != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if refused {
                Text("Photos access is off").font(.footnote.weight(.bold)).foregroundStyle(Brand.ink)
                Text("You can turn it on from Free up whenever you like.")
                    .font(.footnote).foregroundStyle(Brand.muted)
            } else {
                (Text(title).bold() + Text(counts))
                    .font(.footnote)
                    .foregroundStyle(Brand.ink)
                    .lineLimit(2)
                meter
                Text(found)
                    .font(.footnote)
                    .foregroundStyle(Brand.muted)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(Brand.cardEdge))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("welcome-scan-strip")
    }

    private var title: String {
        if finished { return "Check finished" }
        if !model.isScanning { return "The check carries on in Free up" }
        if model.total == 0 { return "Getting ready" }
        return fraction > 0.8 || lastSlide ? "Almost done" : "Looking through your library"
    }

    private var counts: String {
        guard model.isScanning, model.total > 0 else { return "" }
        return " · \(model.completed.formatted()) of \(model.total.formatted())"
    }

    private var found: String {
        guard let rescue = model.rescue else { return model.isScanning ? "Biggest finds first" : " " }
        let bytes = rescue.upToBytes
        if finished { return bytes > 0 ? "\(bytes.fileSize) to look at" : "Nothing big to clear yet" }
        return "\(bytes.fileSize) found so far"
    }

    private var meter: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Brand.track)
                Capsule().fill(Brand.primary)
                    .frame(width: geo.size.width * (finished ? 1 : fraction))
                    .animation(.linear(duration: 0.25), value: fraction)
            }
        }
        .frame(height: 7)
    }
}

private struct WelcomeDots: View {
    let current: Int
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? Brand.primary : Brand.track)
                    .frame(width: index == current ? 20 : 7, height: 7)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel("Slide \(current + 1) of \(count)")
    }
}

// MARK: - Slide art: drawn sample photos, never real ones

/// A drawn photo: a soft gradient with a pale hill, as in the mockups.
private struct SamplePhoto: View {
    let tone: Int
    var corner: CGFloat = 8

    var body: some View {
        let colors = Brand.samplePhotos[tone % Brand.samplePhotos.count]
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                LinearGradient(colors: [colors.0, colors.1], startPoint: .topLeading, endPoint: .bottomTrailing)
                Ellipse()
                    .fill(Brand.samplePhotoShine.opacity(0.22))
                    .frame(width: geo.size.width * 0.64, height: geo.size.height * 0.84)
                    .offset(y: geo.size.height * 0.42)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

private struct Tick: View {
    let on: Bool

    var body: some View {
        ZStack {
            Circle().fill(on ? Brand.primary : Brand.samplePhotoShade.opacity(0.18))
            Circle().stroke(Brand.onPhotoGlass, lineWidth: 2)
            if on {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(Brand.onPhotoGlass)
            }
        }
        .frame(width: 20, height: 20)
        .scaleEffect(on ? 1.08 : 1)
    }
}

private struct Badge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .heavy))
            .foregroundStyle(Brand.onPhotoGlass)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Brand.savedBadge, in: RoundedRectangle(cornerRadius: 6))
    }
}

/// Slide 1: the library, photo by photo.
private struct LibraryArt: View {
    let animate: Bool
    @State private var shown = 0

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            ForEach(0..<9, id: \.self) { index in
                SamplePhoto(tone: [0, 1, 2, 3, 4, 1, 0, 2, 3][index], corner: 12)
                    .aspectRatio(1, contentMode: .fit)
                    .opacity(index < shown ? 1 : 0)
                    .scaleEffect(index < shown ? 1 : 0.9)
            }
        }
        .padding(20)
        .frame(maxWidth: 300)
        .task {
            guard animate else { shown = 9; return }
            for step in 1...9 {
                try? await Task.sleep(nanoseconds: 120_000_000)
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { shown = step }
            }
        }
    }
}

/// Slide 2: a set of look-alikes with the best shot marked and the rest ticked, then exact copies.
private struct LookAlikesArt: View {
    let animate: Bool
    @State private var ticked = 0

    var body: some View {
        VStack(spacing: 10) {
            set(title: "6 look-alikes", note: "Best shot kept", tone: 0, count: 6, badge: "BEST", offset: 0)
            set(title: "Exact copies", note: "Oldest copy kept", tone: 1, count: 3, badge: "KEPT", offset: 5)
        }
        .padding(14)
        .frame(maxWidth: 280, maxHeight: .infinity, alignment: .top)
        .task {
            guard animate else { ticked = 7; return }
            try? await Task.sleep(nanoseconds: 700_000_000)
            for step in 1...7 {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { ticked = step }
                try? await Task.sleep(nanoseconds: 240_000_000)
            }
        }
    }

    /// `offset` is how many ticks come before this set's, so the ticks run on from one set to the next.
    private func set(title: String, note: String, tone: Int, count: Int, badge: String, offset: Int) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(title)
                Spacer()
                Text(note)
            }
            .font(.caption)
            .foregroundStyle(Brand.muted)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                ForEach(0..<count, id: \.self) { index in
                    SamplePhoto(tone: tone)
                        .aspectRatio(1, contentMode: .fit)
                        .overlay(alignment: .topLeading) {
                            if index == 0 { Badge(text: badge).padding(5) }
                        }
                        .overlay(alignment: .bottomTrailing) {
                            if index > 0 { Tick(on: offset + index <= ticked).padding(5) }
                        }
                }
            }
        }
        .padding(9)
        .background(Brand.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Slide 3: a video shrinks from 437 MB to 120 MB.
private struct SmallerVideoArt: View {
    let animate: Bool
    @State private var megabytes = 437
    @State private var small = false

    static let before = 437
    static let after = 120

    var body: some View {
        VStack(spacing: 16) {
            SamplePhoto(tone: 1, corner: 18)
                .overlay {
                    Image(systemName: "play.fill")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(Brand.onPhotoGlass.opacity(0.9))
                }
                .frame(width: 230, height: 150)
                .scaleEffect(small ? 0.62 : 1)
            Text("\(megabytes) MB")
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .foregroundStyle(Brand.ink)
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(megabytes)))
            Label("Original kept in your archive", systemImage: "checkmark.circle.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Brand.safe)
                .opacity(small ? 1 : 0)
        }
        .padding(20)
        .task {
            guard animate else { megabytes = Self.after; small = true; return }
            try? await Task.sleep(nanoseconds: 600_000_000)
            withAnimation(.easeInOut(duration: 1.2)) { small = true }
            var value = Self.before
            while value > Self.after {
                value = max(Self.after, value - 8)
                withAnimation(.linear(duration: 0.03)) { megabytes = value }
                try? await Task.sleep(nanoseconds: 30_000_000)
            }
        }
    }
}

/// Slide 4: five photos fly to your drive, are checked, and one comes back.
private struct MoveOutArt: View {
    let animate: Bool
    /// 0 on the phone, 1 copied, 2 checked, 3 one brought back.
    @State private var stage = 0

    private static let photos = 5

    var body: some View {
        GeometryReader { geo in
            let drive = CGPoint(x: geo.size.width - 72, y: 52)
            ZStack(alignment: .topLeading) {
                Label("Your drive", systemImage: "externaldrive.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Brand.safe)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Brand.background, in: Capsule())
                    .position(drive)
                ForEach(0..<Self.photos, id: \.self) { index in
                    let away = stage >= 1 && !(index == 0 && stage >= 3)
                    SamplePhoto(tone: index + 1)
                        .frame(width: 46, height: 46)
                        .scaleEffect(away ? 0.3 : 1)
                        .opacity(away ? 0 : 1)
                        .position(away ? drive : spot(index, in: geo.size))
                        .animation(animate ? .easeInOut(duration: 0.8).delay(stage == 1 ? Double(index) * 0.26 : 0) : nil,
                                   value: stage)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Label("5 copied and checked", systemImage: "checkmark")
                        .opacity(stage >= 2 ? 1 : 0)
                    Label("Back any time, free", systemImage: "arrow.uturn.backward")
                        .opacity(stage >= 3 ? 1 : 0)
                }
                .font(.footnote.weight(.bold))
                .foregroundStyle(Brand.safe)
                .padding(.leading, 22)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 20)
            }
        }
        .task {
            guard animate else { stage = 3; return }
            try? await Task.sleep(nanoseconds: 500_000_000)
            stage = 1
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            withAnimation(.easeOut(duration: 0.3)) { stage = 2 }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            withAnimation(.easeInOut(duration: 0.8)) { stage = 3 }
        }
    }

    private func spot(_ index: Int, in size: CGSize) -> CGPoint {
        if index == 0 && stage >= 3 { return CGPoint(x: size.width * 0.5, y: size.height * 0.45) }
        return CGPoint(x: 50 + CGFloat(index) * 14, y: size.height * 0.5 + CGFloat(index) * 6)
    }
}
