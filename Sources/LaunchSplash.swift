import SwiftUI

/// The opener (v4, approved by Ben 2026-12-03; mockups/1.0.3/launch-mockup-v4.html has the reference numbers).
/// It starts from the launch screen's picture (cream "tidy grid" mark on solid tangerine), so there is no jump.
///
/// Full, about 7 s, on first launch and on the first launch after each update: thirteen stock photos (bundled,
/// never the person's own) drift in and scatter while the mark dims to a ghost, then glide one by one into the
/// mark's squares, the empty corner included, and straighten. A wave turns them cream, the finished mark
/// stays, "TidyAway" and "We just keep it tidy." rise in, and the splash fades over the app or the welcome.
/// Every other launch: about 1 s (mark, name, fade). Tap anywhere to skip to the end. Reduce Motion gets the
/// short one, where nothing moves. Smooth eases only, and only position, angle, size and opacity change.
struct LaunchSplash: View {
    let full: Bool
    let finished: () -> Void

    @State private var start = Date()
    /// Seconds added by a tap, so the timeline jumps to its end.
    @State private var jump: Double = 0
    @State private var done = false

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSince(start) + jump
                let plan = Opener(full: full, screen: geo.size)
                ZStack {
                    Brand.launchBackground
                    plan.scene(at: t)
                }
                .opacity(plan.splashOpacity(at: t))
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { skip() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("TidyAway")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Skips the opening")
        .accessibilityIdentifier("opener")
        .task {
            // Ends the splash when its timeline does; a tap shortens it.
            while !Task.isCancelled {
                let t = Date().timeIntervalSince(start) + jump
                if t >= Opener.length(full: full) { break }
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            finish()
        }
    }

    private func skip() {
        let now = Date().timeIntervalSince(start) + jump
        let end = Opener.fadeStart(full: full)
        if now < end { jump += end - now }
    }

    private func finish() {
        guard !done else { return }
        done = true
        finished()
    }
}

// MARK: - When it plays

enum LaunchOpener {
    /// The version that last played the full opener.
    static let playedKey = "openerPlayedVersion"

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    /// No splash at all: `--ui-fast`, and UI tests that start past or at the welcome (they tap straight away),
    /// unless `--show-opener` asks for it.
    static var skipped: Bool {
        if LaunchFlags.has("--show-opener") { return false }
        return LaunchFlags.has("--ui-fast") || LaunchFlags.has("--skip-welcome") || LaunchFlags.has("--reset-welcome")
    }

    /// The full opener on first launch and after each update; `--reset-opener` forces it for tests.
    static func playsFull(played: String, reduceMotion: Bool) -> Bool {
        if reduceMotion { return false }
        if LaunchFlags.has("--reset-opener") { return true }
        return played != version
    }
}

// MARK: - The timeline, as pure functions of time

/// Everything the opener draws at time `t`, in seconds. The numbers are the mockup's.
struct Opener {
    let full: Bool
    let screen: CGSize

    static func length(full: Bool) -> Double { full ? 7.0 : 1.05 }
    static func fadeStart(full: Bool) -> Double { full ? 6.3 : 0.6 }
    static let photoCount = 13
    /// Bundled licensed stock crops (Adobe Stock 379533224, 109692836, 535605807).
    static let photos = (1...photoCount).map { "OpenerPhoto\($0)" }

    // The mark on a 1024 canvas, from mockups/1.0.3/logo-final/make_icon.py. Angles are SwiftUI's (clockwise).
    struct Square {
        let x: CGFloat, y: CGFloat, size: CGFloat, turn: Double
    }

    static let grid: [Square] = (0..<9).map { cell in
        Square(x: 388 + CGFloat(cell % 3) * 184 + 75, y: 253 + CGFloat(cell / 3) * 184 + 75, size: 150, turn: 0)
    }
    static let loose: [Square] = [
        Square(x: 330, y: 300, size: 124, turn: -14), Square(x: 222, y: 420, size: 96, turn: 16),
        Square(x: 272, y: 560, size: 80, turn: -24), Square(x: 170, y: 640, size: 62, turn: 10),
        Square(x: 232, y: 744, size: 48, turn: -30)
    ]
    /// The launch mark: the grid without its top-left corner, and all five loose squares.
    static let flatMark = Array(grid.dropFirst()) + loose
    /// The finished mark: the corner filled; the biggest loose square has "moved into the corner".
    static let finishedMark = grid + Array(loose.dropFirst())
    /// Where the photos land, in order: the four smaller loose squares (from the smallest), then the grid.
    static let targets = Array(loose.dropFirst().reversed()) + grid

    private var unit: CGFloat { Brand.launchMarkSize / 1024 }
    /// The mark's top-left corner, with the mark centred on the screen as on the launch screen.
    private var origin: CGPoint {
        CGPoint(x: screen.width / 2 - Brand.launchMarkSize / 2, y: screen.height / 2 - Brand.launchMarkSize / 2)
    }

    // MARK: Drawing

    @ViewBuilder
    func scene(at t: Double) -> some View {
        if full {
            mark(Self.flatMark).opacity(ghostOpacity(at: t))
            mark(Self.finishedMark).opacity(t >= 4.8 ? 1 : 0)
            if t < 4.81 {
                ForEach(0..<Self.photoCount, id: \.self) { index in photo(index, at: t) }
            }
            Text("Tap to skip")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Brand.markCream)
                .opacity(skipOpacity(at: t))
                .position(x: screen.width - 56, y: 62)
                .accessibilityIdentifier("opener-skip")
        } else {
            mark(Self.flatMark)
        }
        words(at: t)
    }

    private func mark(_ squares: [Square]) -> some View {
        ZStack {
            ForEach(Array(squares.enumerated()), id: \.offset) { _, square in
                RoundedRectangle(cornerRadius: square.size * 0.22 * unit, style: .continuous)
                    .fill(Brand.markCream)
                    .frame(width: square.size * unit, height: square.size * unit)
                    .rotationEffect(.degrees(square.turn))
                    .position(x: origin.x + square.x * unit, y: origin.y + square.y * unit)
            }
        }
    }

    private func photo(_ index: Int, at t: Double) -> some View {
        let state = photoState(index, at: t)
        let target = Self.targets[index]
        let side = target.size * unit
        return Image(Self.photos[index])
            .resizable()
            .scaledToFill()
            .frame(width: side, height: side)
            .overlay { Brand.markCream.opacity(state.cream) }
            .clipShape(RoundedRectangle(cornerRadius: side * 0.22, style: .continuous))
            .shadow(color: Brand.samplePhotoShade.opacity(0.28 * state.cream.complement), radius: 7, y: 3)
            .scaleEffect(state.size / side)
            .rotationEffect(.degrees(state.turn))
            .opacity(state.opacity)
            .position(state.center)
    }

    private func words(at t: Double) -> some View {
        let name = full ? Ease.out(progress(t, from: 4.6, over: 0.9)) : Ease.out(progress(t, from: 0.1, over: 0.3))
        let tag = full ? Ease.out(progress(t, from: 5.1, over: 0.9)) : Ease.out(progress(t, from: 0.15, over: 0.3))
        return VStack(spacing: 4) {
            Text("TidyAway")
                .font(.system(size: 30, weight: .black))
                .opacity(name)
                .offset(y: full ? 14 * (1 - name) : 0)
            Text("We just keep it tidy.")
                .font(.subheadline)
                .opacity(0.9 * tag)
                .offset(y: full ? 10 * (1 - tag) : 0)
        }
        .foregroundStyle(Brand.markCream)
        .position(x: screen.width / 2, y: screen.height / 2 + Brand.launchMarkSize / 2 + 34)
    }

    // MARK: Values

    func splashOpacity(at t: Double) -> Double {
        let fade = full ? 0.7 : 0.45
        return 1 - Ease.calm(progress(t, from: Self.fadeStart(full: full), over: fade))
    }

    func ghostOpacity(at t: Double) -> Double {
        if t < 4.2 { return 1 - 0.82 * Ease.calm(progress(t, from: 0.6, over: 0.9)) }
        return 0.18 * (1 - progress(t, from: 4.2, over: 0.4))
    }

    func skipOpacity(at t: Double) -> Double { 0.7 * (1 - progress(t, from: 4.6, over: 0.3)) }

    struct PhotoState {
        var center: CGPoint
        var size: CGFloat
        var turn: Double
        var opacity: Double
        var cream: Double
    }

    func photoState(_ index: Int, at t: Double) -> PhotoState {
        let target = Self.targets[index]
        let home = CGPoint(x: origin.x + target.x * unit, y: origin.y + target.y * unit)
        let mess = messSpot(index)
        // Drift in from off-screen, fading in over the first 30%.
        let drift = Ease.out(progress(t, from: 0.6 + Double(index) * 0.095, over: 1.3))
        let from = offScreen(index)
        var center = CGPoint(x: mess.center.x + from.x * (1 - drift), y: mess.center.y + from.y * (1 - drift))
        // Glide to its square and straighten.
        let glide = Ease.calm(progress(t, from: 2.4 + Double(index) * 0.06, over: 1.0))
        center = CGPoint(x: center.x + (home.x - center.x) * glide, y: center.y + (home.y - center.y) * glide)
        let size = mess.size + (target.size * unit - mess.size) * glide
        let turn = mess.turn + (target.turn - mess.turn) * glide
        let wave = 4.2 + Double(target.x / 1024) * 0.5
        return PhotoState(center: center, size: size, turn: turn,
                          opacity: min(1, drift / 0.3),
                          cream: Ease.calm(progress(t, from: wave, over: 0.45)))
    }

    /// The scatter: four columns across the whole screen, the mockup's pseudo-random spots, ±30°, 58 to 80 pt.
    private func messSpot(_ index: Int) -> (center: CGPoint, size: CGFloat, turn: Double) {
        let col = CGFloat(index % 4), row = CGFloat(index / 4)
        let size = 58 + Self.noise(index, 4) * 22
        // Laid out on the mockup's 280 × 630 screen with the mark at (30, 175), then stretched to this one.
        let x = 30 - 20 + col * 72 + Self.noise(index, 1) * 26 + size / 2
        let y = 175 - 150 + row * 118 + Self.noise(index, 2) * 40 + size / 2
        return (CGPoint(x: x * screen.width / 280, y: y * screen.height / 630), size, (Self.noise(index, 3) - 0.5) * 60)
    }

    /// Each photo comes from its own direction, well off the screen.
    private func offScreen(_ index: Int) -> CGPoint {
        let angle = Self.noise(index, 5) * 2 * .pi
        return CGPoint(x: cos(angle) * 420 * screen.width / 280, y: sin(angle) * 520 * screen.height / 630)
    }

    /// The mockup's repeatable "random": fract(sin(i·12.9898 + k·78.233)·43758.5453).
    static func noise(_ index: Int, _ k: Int) -> CGFloat {
        let value = sin(Double(index) * 12.9898 + Double(k) * 78.233) * 43758.5453
        return CGFloat(value - value.rounded(.down))
    }

    private func progress(_ t: Double, from start: Double, over duration: Double) -> Double {
        min(1, max(0, (t - start) / duration))
    }
}

private extension Double {
    var complement: Double { 1 - self }
}

/// Cubic-bezier eases, as in CSS. No springs, nothing bounces.
enum Ease {
    /// cubic-bezier(.16, 1, .3, 1): arrivals.
    static func out(_ x: Double) -> Double { bezier(0.16, 1, 0.3, 1, x) }
    /// cubic-bezier(.45, 0, .25, 1): moves and fades.
    static func calm(_ x: Double) -> Double { bezier(0.45, 0, 0.25, 1, x) }

    static func bezier(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ x: Double) -> Double {
        guard x > 0 else { return 0 }
        guard x < 1 else { return 1 }
        func curve(_ a: Double, _ b: Double, _ s: Double) -> Double {
            3 * a * s * (1 - s) * (1 - s) + 3 * b * s * s * (1 - s) + s * s * s
        }
        // Find s where the curve's x is x (bisection: steady and exact enough), then read its y.
        var low = 0.0, high = 1.0, s = x
        for _ in 0..<24 {
            s = (low + high) / 2
            if curve(x1, x2, s) < x { low = s } else { high = s }
        }
        return curve(y1, y2, s)
    }
}
