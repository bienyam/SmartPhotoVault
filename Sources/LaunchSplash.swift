import SwiftUI

/// The launch splash: tiles into the logo (approved by Ben 2026-12-04, locked; reference copy in
/// mockups/approved/launch-splash-2026-12-04.html, which has every number used here).
///
/// It plays every time the app opens, about 6 s, over the app (or the welcome), which is already drawn underneath.
/// Apple's launch screen is plain tangerine, so the first frame matches it.
/// 1. The clutter bursts out: cream tiles pop out of the middle, spinning.
/// 2. The sweep: each swirls back around the centre and lands in its place with a small bounce, the loose tail
///    first, then the 3 by 3 grid in a diagonal wave.
/// 3. The last block lands standing on one corner in the grid's empty top-left spot. The logo holds a beat, then
///    the block tips over without leaving its spot, falls flat and snaps in with a tiny squash; a cream ripple
///    rings out and the logo pulses once.
/// 4. "TidyAway" types in, letter by letter.
/// 5. The mark zooms through its centre tile until cream fills the screen, and the splash fades to the app.
/// Tap anywhere to skip. The tiles are the logo's own squares: no photos, no other colours.
struct LaunchSplash: View {
    let finished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var done = false

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { context in
                let ms = context.date.timeIntervalSince(start) * 1000
                let plan = TileSplash(still: reduceMotion)
                ZStack {
                    Brand.launchBackground
                    plan.mark(at: ms)
                        .frame(width: Brand.launchMarkSize, height: Brand.launchMarkSize)
                        .scaleEffect(plan.markScale(at: ms), anchor: TileSplash.zoomAnchor)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    plan.word(at: ms)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2 + TileSplash.wordTop + 18)
                }
                .opacity(plan.splashOpacity(at: ms))
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("TidyAway")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Skips the opening")
        .accessibilityIdentifier("opener")
        .task {
            let length = TileSplash(still: reduceMotion).length
            while !Task.isCancelled {
                if Date().timeIntervalSince(start) * 1000 >= length { break }
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            finish()
        }
    }

    private func finish() {
        guard !done else { return }
        done = true
        finished()
    }
}

// MARK: - When it plays

enum LaunchOpener {
    /// No splash at all: `--ui-fast`, and UI tests that start past or at the welcome (they tap straight away),
    /// unless `--show-opener` asks for it.
    static var skipped: Bool {
        if LaunchFlags.has("--show-opener") { return false }
        return LaunchFlags.has("--ui-fast") || LaunchFlags.has("--skip-welcome") || LaunchFlags.has("--reset-welcome")
    }
}

// MARK: - The timeline, as pure functions of time in milliseconds

/// Everything the splash draws at time `ms`. The numbers are the approved mockup's (`play(1)`).
struct TileSplash {
    /// Reduce Motion: nothing moves. The finished mark and the name show, then fade.
    let still: Bool

    struct Square {
        let x: CGFloat, y: CGFloat, size: CGFloat, turn: Double
    }

    // The mark on a 1024 canvas (mockups/1.0.3/logo-final/make_icon.py). Angles clockwise, as in CSS and SwiftUI.
    static let grid: [Square] = (0..<9).map { cell in
        Square(x: 388 + CGFloat(cell % 3) * 184 + 75, y: 253 + CGFloat(cell / 3) * 184 + 75, size: 150, turn: 0)
    }
    static let loose: [Square] = [
        Square(x: 330, y: 300, size: 124, turn: -14), Square(x: 222, y: 420, size: 96, turn: 16),
        Square(x: 272, y: 560, size: 80, turn: -24), Square(x: 170, y: 640, size: 62, turn: 10),
        Square(x: 232, y: 744, size: 48, turn: -30)
    ]
    /// The finished logo: the full grid and the four smaller loose squares (the biggest one became the corner).
    static let finishedMark = grid + Array(loose.dropFirst())

    /// Landing order: the loose tail from the smallest up, the grid in a diagonal wave from bottom-left, the big
    /// loose tile last. The grid's top-left cell keeps its place in the list but is never drawn: the big tile fills it.
    static let order: [Square] = Array(loose.dropFirst().reversed()) + [6, 3, 7, 0, 4, 8, 1, 5, 2].map { grid[$0] } + [loose[0]]
    static let hiddenIndex = 4 + 3          // grid[0], fourth in the wave
    static let bigIndex = order.count - 1   // loose[0]

    static let unit = Brand.launchMarkSize / 1024
    static let k = 1.6                       // the burst and the sweep, slowed (Ben: "too fast")
    static let standAngle = -45.0
    static let holdUntil = 2650.0            // T3: it tips as soon as it lands (Ben, 2026-12-04: no pause)
    static let fallLength = 1500.0
    static let snapAt = holdUntil + fallLength
    static let zoomAt = snapAt + 1400
    static let wordTop: CGFloat = 128        // the name's top edge, below the screen's centre
    /// The zoom (and the pulse) go through the centre tile.
    static let zoomAnchor = UnitPoint(x: 647.0 / 1024, y: 512.0 / 1024)

    var length: Double { still ? 1300 : Self.zoomAt + 700 }

    // MARK: Curves (CSS cubic-bezier)

    static func burstEase(_ x: Double) -> Double { Ease.bezier(0.15, 0.9, 0.3, 1, x) }
    static func swirlEase(_ x: Double) -> Double { Ease.bezier(0.4, 0, 0.2, 1, x) }
    static func outEase(_ x: Double) -> Double { Ease.bezier(0.22, 0.8, 0.25, 1, x) }
    static func easeOut(_ x: Double) -> Double { Ease.bezier(0, 0, 0.58, 1, x) }
    static func zoomEase(_ x: Double) -> Double { Ease.bezier(0.6, 0, 0.85, 0.4, x) }

    static func progress(_ ms: Double, from start: Double, over duration: Double) -> Double {
        min(1, max(0, (ms - start) / duration))
    }

    /// The mockup's repeatable "random": fract(sin(i·127.1 + k·311.7)·43758.5453).
    static func noise(_ index: Int, _ k: Int) -> Double {
        let value = sin(Double(index) * 127.1 + Double(k) * 311.7) * 43758.5453
        return value - value.rounded(.down)
    }

    // MARK: A tile's pose

    /// Offset from the tile's home (points), size factor, extra squash, angle and opacity.
    struct Pose: Equatable {
        var dx: CGFloat = 0, dy: CGFloat = 0
        var scale: CGFloat = 1
        var squashX: CGFloat = 1, squashY: CGFloat = 1
        var turn: Double = 0
        var opacity: Double = 1

        static func mix(_ a: Pose, _ b: Pose, _ t: Double) -> Pose {
            let f = CGFloat(t)
            return Pose(dx: a.dx + (b.dx - a.dx) * f, dy: a.dy + (b.dy - a.dy) * f,
                        scale: a.scale + (b.scale - a.scale) * f,
                        squashX: a.squashX + (b.squashX - a.squashX) * f, squashY: a.squashY + (b.squashY - a.squashY) * f,
                        turn: a.turn + (b.turn - a.turn) * t, opacity: a.opacity + (b.opacity - a.opacity) * t)
        }
    }

    /// Keyframes at offsets, the eased progress interpolated linearly between them (as Web Animations does).
    static func keyframes(_ frames: [(Double, Pose)], _ p: Double) -> Pose {
        for i in 1..<frames.count where p <= frames[i].0 {
            let (a, b) = (frames[i - 1], frames[i])
            return Pose.mix(a.1, b.1, b.0 > a.0 ? (p - a.0) / (b.0 - a.0) : 1)
        }
        return frames[frames.count - 1].1
    }

    /// The big loose tile standing on the bottom-left corner of the grid's top-left slot, turned by `degrees`.
    /// At 0 it lies flat in the slot. The corner never moves.
    static func stand(_ degrees: Double) -> Pose {
        let slot = grid[0], big = loose[0]
        let pivot = (x: Double(slot.x - slot.size / 2), y: Double(slot.y + slot.size / 2))
        let half = Double(slot.size / 2)
        let r = degrees * .pi / 180, ox = half, oy = -half
        let cx = pivot.x + ox * cos(r) - oy * sin(r), cy = pivot.y + ox * sin(r) + oy * cos(r)
        return Pose(dx: CGFloat(cx - Double(big.x)) * unit, dy: CGFloat(cy - Double(big.y)) * unit,
                    scale: slot.size / big.size, turn: degrees)
    }

    /// The order the tiles land in, skipping the hidden one.
    static func landing(_ index: Int) -> Int { index > hiddenIndex ? index - 1 : index }

    func pose(_ index: Int, at ms: Double) -> Pose {
        let q = Self.order[index], k = Self.k, u = Self.unit
        if index == Self.hiddenIndex { return Pose(opacity: 0) }
        if still {
            return index == Self.bigIndex ? Self.stand(0) : Pose(turn: q.turn)
        }
        let isBig = index == Self.bigIndex
        // Offset from the tile's home to the mark's centre.
        let hx = (512 - q.x) * u, hy = (512 - q.y) * u
        // 1. Burst: out of the centre, spinning.
        let a = Self.noise(index, 1) * .pi * 2, dist = 150 + Self.noise(index, 2) * 190
        let spin = (Self.noise(index, 3) - 0.5) * 540
        let bx = hx + CGFloat(cos(a) * dist), by = hy + CGFloat(sin(a) * dist)
        // 2. Swirl: a quarter turn around the centre on the way home.
        let a2 = a + .pi * 0.55, d2 = dist * 0.45
        let sx = hx + CGFloat(cos(a2) * d2), sy = hy + CGFloat(sin(a2) * d2)
        let burstStart = Self.noise(index, 4) * 80 * k, burstLength = 380 * k
        let home = (560 + Double(Self.landing(index)) * 55) * k
        let swirlStart = home - 620 * k + 420 * k, swirlLength = 620 * k

        let burstP = Self.burstEase(Self.progress(ms, from: burstStart, over: burstLength))
        let burstFrom = Pose(dx: hx, dy: hy, scale: 0.2, turn: 0, opacity: 0)
        let burstTo = Pose(dx: bx, dy: by, scale: 0.75, turn: spin, opacity: 1)
        let burst = Pose.mix(burstFrom, burstTo, burstP)

        var pose: Pose
        if isBig && ms >= Self.snapAt {
            // The snap: a tiny squash as it lands flat.
            let flat = Self.stand(0)
            var squashed = flat
            squashed.squashX = 1.05
            squashed.squashY = 0.95
            let p = Self.easeOut(Self.progress(ms, from: Self.snapAt, over: 260))
            pose = Self.keyframes([(0, flat), (0.35, squashed), (1, flat)], p)
        } else if isBig && ms >= Self.holdUntil {
            // The fall: gravity, sampled at 31 keyframes as in the mockup, played linearly.
            let p = Self.progress(ms, from: Self.holdUntil, over: Self.fallLength)
            let frames = (0...30).map { i -> (Double, Pose) in
                let t = Double(i) / 30
                return (t, Self.stand(Self.standAngle * (1 - t * t * t)))
            }
            pose = Self.keyframes(frames, p)
        } else if ms >= swirlStart {
            let p = Self.swirlEase(Self.progress(ms, from: swirlStart, over: swirlLength))
            let landed = isBig ? Self.stand(Self.standAngle) : Pose(turn: q.turn)
            var overshoot = landed
            if !isBig { overshoot.scale = 1.14 }
            pose = Self.keyframes([(0, Pose(dx: bx, dy: by, scale: 0.75, turn: spin)),
                                   (0.55, Pose(dx: sx, dy: sy, scale: 0.9, turn: spin / 3)),
                                   (0.86, overshoot), (1, landed)], p)
        } else {
            pose = burst
        }
        pose.opacity = burst.opacity
        return pose
    }

    // MARK: Drawing

    func mark(at ms: Double) -> some View {
        let u = Self.unit
        return ZStack {
            ForEach(Self.order.indices, id: \.self) { index in
                let q = Self.order[index], pose = pose(index, at: ms)
                RoundedRectangle(cornerRadius: q.size * 0.22 * u, style: .continuous)
                    .fill(Brand.markCream)
                    .frame(width: q.size * u, height: q.size * u)
                    .scaleEffect(x: pose.scale * pose.squashX, y: pose.scale * pose.squashY)
                    .rotationEffect(.degrees(pose.turn))
                    .opacity(pose.opacity)
                    .position(x: q.x * u + pose.dx, y: q.y * u + pose.dy)
            }
            ripple(at: ms)
        }
    }

    /// A cream ring from the corner slot as the block snaps in.
    private func ripple(at ms: Double) -> some View {
        let slot = Self.grid[0], u = Self.unit
        let started = !still && ms >= Self.snapAt
        let p = Self.outEase(Self.progress(ms, from: Self.snapAt, over: 700))
        return RoundedRectangle(cornerRadius: slot.size * 0.22 * u, style: .continuous)
            .strokeBorder(Brand.markCream, lineWidth: 3)
            .frame(width: slot.size * u, height: slot.size * u)
            .scaleEffect(1 + 2.2 * p)
            .opacity(started ? 0.9 * (1 - p) : 0)
            .position(x: slot.x * u, y: slot.y * u)
    }

    /// The name, typed in letter by letter.
    func word(at ms: Double) -> some View {
        let letters = Array("TidyAway")
        let fade = still ? 1 : 1 - Self.outEase(Self.progress(ms, from: Self.zoomAt, over: 150))
        return HStack(spacing: 0) {
            ForEach(letters.indices, id: \.self) { j in
                let p = still ? 1 : Self.outEase(Self.progress(ms, from: Self.snapAt + 250 + Double(j) * 60, over: 300))
                Text(String(letters[j]))
                    .opacity(p)
                    .offset(y: 10 * (1 - p))
            }
        }
        .font(.system(size: 30, weight: .black))
        .tracking(-0.4)
        .foregroundStyle(Brand.markCream)
        .opacity(fade)
    }

    /// The pulse at the snap, then the zoom through the centre tile.
    func markScale(at ms: Double) -> CGFloat {
        if still { return 1 }
        if ms >= Self.zoomAt {
            return 1 + 33 * CGFloat(Self.zoomEase(Self.progress(ms, from: Self.zoomAt, over: 520)))
        }
        if ms >= Self.snapAt && ms < Self.snapAt + 340 {
            let p = Self.outEase(Self.progress(ms, from: Self.snapAt, over: 340))
            return p < 0.4 ? 1 + 0.06 * CGFloat(p / 0.4) : 1.06 - 0.06 * CGFloat((p - 0.4) / 0.6)
        }
        return 1
    }

    func splashOpacity(at ms: Double) -> Double {
        if still { return 1 - Self.progress(ms, from: 1000, over: 300) }
        return 1 - Self.progress(ms, from: Self.zoomAt + 450, over: 220)
    }
}

/// Cubic-bezier eases, as in CSS.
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
