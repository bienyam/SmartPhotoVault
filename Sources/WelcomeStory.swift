import Photos
import SwiftUI

/// First launch (approved 2026-12-04, locked: mockups/approved/welcome-film-2026-12-04.html and the whole-flow mockup).
/// The welcome slide asks for Photos access with one button, which leads straight to Apple's dialog. Whatever the
/// answer, the approved film plays next (`WelcomeFilmView`); with access, the real scan starts silently first, and
/// Free up shows where it is after the film's "Get started". If access is refused, Free up shows its usual
/// "Open Settings" card. No paywall and no trial offer follow the welcome.
struct WelcomeStoryView: View {
    @ObservedObject var model: DashboardModel
    let start: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var film = false
    @State private var asking = false

    static let headline = "Find the clutter you didn't know you were keeping"
    static var lead: String { "TidyAway looks through your photos on this \(Device.name). Nothing is uploaded." }

    var body: some View {
        if film {
            WelcomeFilmView(start: start)
                .ignoresSafeArea()
                .transition(.opacity)
        } else {
            welcome
        }
    }

    private var welcome: some View {
        ZStack {
            Brand.background.ignoresSafeArea()
            VStack(spacing: 0) {
                Color.clear.frame(height: 44)
                VStack(alignment: .leading, spacing: 14) {
                    if !typeSize.isAccessibilitySize {
                        LibraryArt(animate: !reduceMotion)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Brand.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Brand.cardEdge))
                            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                            .accessibilityHidden(true)
                    }
                    copy
                }
                .frame(maxHeight: .infinity)
                // One slide now, so no page dots (whole-flow mockup).
                mainButton
                    .padding(.top, 14)
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
        }
    }

    private var copy: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Self.headline)
                .font(.title.weight(.heavy))
                .foregroundStyle(Brand.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(Self.lead)
                .font(.subheadline)
                .foregroundStyle(Brand.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("welcome-slide-0")
    }

    private var mainButton: some View {
        Button {
            askForPhotos()
        } label: {
            Group {
                if asking { ProgressView().tint(Brand.onPrimary) } else { Text("Allow photo access") }
            }
            .font(.headline)
            .foregroundStyle(Brand.onPrimary)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Brand.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(asking)
        .accessibilityIdentifier("welcome-allow")
    }

    /// Apple's own dialog, then the film whatever the answer. With access, the real scan starts now.
    private func askForPhotos() {
        guard !asking else { return }
        asking = true
        Task { @MainActor in
            let access = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            model.refreshAuthorization()
            if access == .authorized || access == .limited {
                model.startDuplicateScan()
            }
            asking = false
            withAnimation(.easeInOut(duration: 0.4)) { film = true }
        }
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
