import SwiftUI

/// The launch splash: tiles into the logo (approved by Ben 2026-12-04, locked; reference copy in
/// mockups/approved/launch-splash-2026-12-05.html, which has every number used here).
///
/// It plays every time the app opens, over the app (or the welcome), which is already drawn underneath. About 5.2 s (v3, 2026-12-05).
/// Apple's launch screen is plain tangerine, so the first frame matches it.
/// 1. The shuffle: cream tiles pop out of the middle, spinning.
/// 2. Each flows straight on into one smooth curved glide home and breathes up a touch as it lands, the loose
///    tail first, then the 3 by 3 grid in a diagonal wave (v2, 2026-12-05: one continuous motion, no jerk).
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
    static let burstLength = 650.0
    static let firstLanding = 1800.0, landingStep = 75.0   // tile L lands at 1800 + 75·L ms
    static let standAngle = -45.0
    static let bigSpin = -200.0
    /// v3 (owner, 2026-12-05): the big block reaches its corner as the last of the others settles and tips at once.
    static let holdUntil = firstLanding + 11 * landingStep  // 2625
    /// Half a second down, already moving fast (60% of its speed is there from the start) and speeding up.
    static let fallLength = 500.0
    static let fallStartSpeed = 0.6
    static let snapAt = holdUntil + fallLength
    static let zoomAt = snapAt + 1400
    static let wordTop: CGFloat = 128        // the name's top edge, below the screen's centre
    /// The zoom (and the pulse) go through the centre tile.
    static let zoomAnchor = UnitPoint(x: 647.0 / 1024, y: 512.0 / 1024)

    var length: Double { still ? 1300 : Self.zoomAt + 700 }

    // MARK: Curves (CSS cubic-bezier)

    static func outCubic(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
    static func inOutCubic(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
    static func bezier(_ p0: CGFloat, _ p1: CGFloat, _ p2: CGFloat, _ p3: CGFloat, _ u: Double) -> CGFloat {
        let u = CGFloat(u), v = 1 - u
        return v * v * v * p0 + 3 * v * v * u * p1 + 3 * v * u * u * p2 + u * u * u * p3
    }
    static func fallAngle(_ u: Double) -> Double {
        standAngle * (1 - (fallStartSpeed * u + (1 - fallStartSpeed) * u * u))
    }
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
        let q = Self.order[index], u = Self.unit
        if index == Self.hiddenIndex { return Pose(opacity: 0) }
        if still {
            return index == Self.bigIndex ? Self.stand(0) : Pose(turn: q.turn)
        }
        let isBig = index == Self.bigIndex
        // Offset from the tile's home to the mark's centre.
        let hx = (512 - q.x) * u, hy = (512 - q.y) * u
        let a = Self.noise(index, 1) * .pi * 2, dist = 150 + Self.noise(index, 2) * 190
        let spin = isBig ? Self.bigSpin : (Self.noise(index, 3) - 0.5) * 540
        let bx = hx + CGFloat(cos(a) * dist), by = hy + CGFloat(sin(a) * dist)
        // The swirl point: a quarter turn around the centre, the glide's first control point.
        let a2 = a + .pi * 0.55, d2 = dist * 0.45
        let sx = hx + CGFloat(cos(a2) * d2), sy = hy + CGFloat(sin(a2) * d2)
        let b0 = Self.noise(index, 4) * 120, b1 = b0 + Self.burstLength
        let land = isBig ? Self.holdUntil : Self.firstLanding + Double(Self.landing(index)) * Self.landingStep
        let opacity = Self.progress(ms, from: b0, over: Self.burstLength * 0.35)

        // 1. The shuffle: out of the centre, spinning.
        if ms < b1 {
            let e = Self.outCubic(Self.progress(ms, from: b0, over: Self.burstLength))
            let f = CGFloat(e)
            return Pose(dx: hx + (bx - hx) * f, dy: hy + (by - hy) * f, scale: 0.2 + 0.55 * f, turn: spin * e, opacity: opacity)
        }
        let s = Self.progress(ms, from: b1, over: land - b1), e = Self.inOutCubic(s)
        if !isBig {
            // 2. One curved glide home, straight on from the shuffle; a soft breath as it lands.
            let bump = s > 0.6 ? pow(sin(.pi * (s - 0.6) / 0.4), 2) : 0
            return Pose(dx: Self.bezier(bx, sx, sx * 0.3, 0, e), dy: Self.bezier(by, sy, sy * 0.3, 0, e),
                        scale: 0.75 + 0.25 * CGFloat(e) + 0.12 * CGFloat(bump), turn: spin + (q.turn - spin) * e, opacity: opacity)
        }
        // 3. The last block spins in onto its corner and keeps turning; it tips over at once, faster and faster.
        let stand = Self.stand(Self.standAngle)
        if ms < land {
            // Its turn ends at the fall's starting speed, so landing and tipping are one motion.
            let v = Self.fallStartSpeed * (-Self.standAngle) / Self.fallLength * (land - b1) / (Self.standAngle - Self.bigSpin)
            let h = (-2 * s * s * s + 3 * s * s) + v * (s * s * s - s * s)
            return Pose(dx: Self.bezier(bx, sx, stand.dx + (sx - stand.dx) * 0.3, stand.dx, e),
                        dy: Self.bezier(by, sy, stand.dy + (sy - stand.dy) * 0.3, stand.dy, e),
                        scale: 0.75 + (stand.scale - 0.75) * CGFloat(e),
                        turn: Self.bigSpin + (Self.standAngle - Self.bigSpin) * h, opacity: opacity)
        }
        if ms < Self.snapAt {
            var pose = Self.stand(Self.fallAngle(Self.progress(ms, from: land, over: Self.fallLength)))
            pose.opacity = opacity
            return pose
        }
        // The snap: a tiny squash as it lands flat.
        var pose = Self.stand(0)
        let k = Self.easeOut(Self.progress(ms, from: Self.snapAt, over: 260))
        let w = CGFloat(k < 0.35 ? k / 0.35 : 1 - (k - 0.35) / 0.65)
        pose.squashX = 1 + 0.05 * w
        pose.squashY = 1 - 0.05 * w
        pose.opacity = opacity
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
