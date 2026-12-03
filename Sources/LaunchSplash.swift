import SwiftUI

/// About one second after the launch screen: the same mark on the same colour, so there is no jump.
/// The mark pops, a little storage bar under it empties once, the wordmark comes in, then it all fades
/// away over the app, which is already drawn underneath. With Reduce Motion nothing moves: the
/// wordmark is simply there and the splash fades. UI tests with `--ui-fast` skip it.
struct LaunchSplash: View {
    let finished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var popped = false
    @State private var drained = false
    @State private var wordIn = false

    /// How full the bar starts, and how full it ends: the whole promise in one second.
    static let fullBar: CGFloat = 0.92
    static let emptyBar: CGFloat = 0.30
    static let seconds: Double = 1.1

    var body: some View {
        ZStack {
            Brand.background.ignoresSafeArea()
            // The mark sits in the middle of the whole screen, exactly where the launch screen put it.
            Image(Brand.launchMarkImage)
                .resizable()
                .frame(width: Brand.launchMarkSize, height: Brand.launchMarkSize)
                .scaleEffect(popped ? 1.06 : 1)
            VStack(spacing: 14) {
                bar
                VStack(spacing: 4) {
                    Text("TidyAway")
                        .font(.system(size: 32, weight: .heavy))
                        .foregroundStyle(Brand.ink)
                    Text("Room for what matters")
                        .font(.subheadline)
                        .foregroundStyle(Brand.muted)
                }
                .opacity(wordIn ? 1 : 0)
                .offset(y: wordIn ? 0 : 8)
            }
            .offset(y: Brand.launchMarkSize / 2 + 70)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .task { await play() }
    }

    private var bar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Brand.track)
                Capsule().fill(Brand.primary)
                    .frame(width: geo.size.width * (drained ? Self.emptyBar : Self.fullBar))
            }
        }
        .frame(width: Brand.launchMarkSize * 0.8, height: 8)
    }

    private func play() async {
        if reduceMotion {
            drained = true
            wordIn = true
            try? await Task.sleep(nanoseconds: 600_000_000)
        } else {
            // Starts at the launch screen's size, swells a touch and settles back.
            withAnimation(.easeOut(duration: 0.18)) { popped = true }
            withAnimation(.easeOut(duration: 0.4).delay(0.1)) { wordIn = true }
            withAnimation(.easeInOut(duration: 0.7).delay(0.2)) { drained = true }
            try? await Task.sleep(nanoseconds: 180_000_000)
            withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { popped = false }
            try? await Task.sleep(nanoseconds: UInt64((Self.seconds - 0.18) * 1_000_000_000))
        }
        finished()
    }
}
