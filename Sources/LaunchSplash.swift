import SwiftUI

/// About one second after the launch screen, drawn from the same "tidy grid" mark on the same solid
/// tangerine, so there is no jump and no white or cream flash. The mark's loose squares become stock
/// photos (bundled samples, never the person's own) that fly in; the nearest snaps into the grid's empty
/// cell; then everything settles back into the flat mark and the splash fades over the app, which is
/// already drawn underneath. With Reduce Motion nothing moves. UI tests with `--ui-fast` skip it.
struct LaunchSplash: View {
    let finished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 0 the flat mark, 1 photos flown in, 2 the nearest snapped into the empty cell, 3 settled flat again.
    @State private var stage = 0
    @State private var wordIn = false

    static let seconds: Double = 1.3

    var body: some View {
        ZStack {
            Brand.launchBackground.ignoresSafeArea()
            // In the middle of the whole screen, exactly where the launch screen put `LaunchMark`.
            mark
            VStack(spacing: 4) {
                Text("TidyAway")
                    .font(.system(size: 32, weight: .heavy))
                Text("Room for what matters")
                    .font(.subheadline)
                    .opacity(0.85)
            }
            .foregroundStyle(Brand.markCream)
            .opacity(wordIn ? 1 : 0)
            .offset(y: Brand.launchMarkSize / 2 + (wordIn ? 36 : 44))
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .task { await play() }
    }

    // MARK: - The mark, square by square (same numbers as mockups/1.0.3/logo-final/make_icon.py)

    private struct Square {
        let x: CGFloat, y: CGFloat, size: CGFloat, turn: Double
    }

    /// On a 1024 canvas. PIL turns anticlockwise, SwiftUI clockwise, hence the minus.
    private static let grid: [Square] = (1..<9).map { cell in
        Square(x: 388 + CGFloat(cell % 3) * 184 + 75, y: 253 + CGFloat(cell / 3) * 184 + 75, size: 150, turn: 0)
    }
    private static let loose: [Square] = [
        Square(x: 330, y: 300, size: 124, turn: -14), Square(x: 222, y: 420, size: 96, turn: 16),
        Square(x: 272, y: 560, size: 80, turn: -24), Square(x: 170, y: 640, size: 62, turn: 10),
        Square(x: 232, y: 744, size: 48, turn: -30)
    ]
    /// The grid's empty top-left cell.
    private static let emptyCell = Square(x: 388 + 75, y: 253 + 75, size: 150, turn: 0)

    private var unit: CGFloat { Brand.launchMarkSize / 1024 }

    private var mark: some View {
        ZStack {
            ForEach(Array(Self.grid.enumerated()), id: \.offset) { _, square in
                tile(square) { cream(square) }
            }
            ForEach(Array(Self.loose.enumerated()), id: \.offset) { index, square in
                // The flat square, there at the start and the end.
                tile(square) { cream(square) }
                    .opacity(stage == 0 || stage == 3 ? 1 : 0)
                // Its photo: flies in from the left, the first one on into the empty cell.
                let target = index == 0 && stage >= 2 ? Self.emptyCell : square
                tile(target) { photo(index, size: target.size) }
                    .offset(x: stage == 0 ? -Brand.launchMarkSize * 1.4 : 0)
                    .opacity(stage == 1 || stage == 2 ? 1 : 0)
                    .animation(stage == 1 ? .easeOut(duration: 0.45).delay(Double(index) * 0.05)
                                           : .spring(response: 0.3, dampingFraction: 0.62), value: stage)
            }
        }
        .frame(width: Brand.launchMarkSize, height: Brand.launchMarkSize)
    }

    private func cream(_ square: Square) -> some View {
        RoundedRectangle(cornerRadius: square.size * 0.22 * unit, style: .continuous).fill(Brand.markCream)
    }

    private func tile<Content: View>(_ square: Square, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(width: square.size * unit, height: square.size * unit)
            .rotationEffect(.degrees(square.turn))
            .position(x: square.x * unit, y: square.y * unit)
    }

    private func photo(_ index: Int, size: CGFloat) -> some View {
        let names = Brand.stockPhotos
        return Image(names[index % names.count])
            .resizable()
            .scaledToFill()
            .frame(width: size * unit, height: size * unit)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.22 * unit, style: .continuous))
    }

    private func play() async {
        if reduceMotion {
            wordIn = true
            try? await Task.sleep(nanoseconds: 600_000_000)
            finished()
            return
        }
        try? await Task.sleep(nanoseconds: 60_000_000)
        stage = 1
        withAnimation(.easeOut(duration: 0.4).delay(0.15)) { wordIn = true }
        try? await Task.sleep(nanoseconds: 500_000_000)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.62)) { stage = 2 }
        try? await Task.sleep(nanoseconds: 380_000_000)
        withAnimation(.easeInOut(duration: 0.3)) { stage = 3 }
        try? await Task.sleep(nanoseconds: UInt64(max(0, Self.seconds - 0.94) * 1_000_000_000))
        finished()
    }
}
