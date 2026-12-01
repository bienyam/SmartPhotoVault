import SwiftUI
import Photos

extension MemoryItem: Identifiable {}

/// One picture in the viewer, with its caption.
struct MemorySlide: Identifiable, Equatable {
    let id: String
    let photoID: String?
    var preview: String? = nil
    let title: String
    /// "Jan 18, 2026 · Abby, 1 yr 4 mos"
    let meta: String
    let status: MemoryStatus
    /// Only on the drive: the memory item, so the viewer can offer Bring back (spec M11).
    var awayItem: MemoryItem? = nil
}

/// Full-screen viewer (mockup screen 5). Browsing is free: tap the sides to move, the middle to hide
/// everything. Play (PRO) moves on by itself with slow, gentle motion; with Reduce Motion it cross-fades only.
/// No music in 2.0.
struct MemoryViewer: View {
    let who: String
    let slides: [MemorySlide]
    /// Small line and big title shown before Play starts ("Abby · age 1 to 2" / "Abby's 2026").
    var intro: (small: String, big: String)? = nil
    /// Needed to bring a Saved-only picture back from here.
    var memories: MemoriesModel? = nil
    @State private var bringingBack: MemoryItem?
    @State var index: Int
    @State var playing: Bool
    @EnvironmentObject private var pro: ProStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var chromeHidden = false
    @State private var paused = false
    @State private var showingIntro = false
    @State private var progress: Double = 0
    @State private var zoomed = false
    @State private var offer: ProOffer?

    init(who: String, slides: [MemorySlide], intro: (small: String, big: String)? = nil, start: Int = 0, play: Bool = false,
         memories: MemoriesModel? = nil) {
        self.who = who
        self.slides = slides
        self.intro = intro
        self.memories = memories
        _index = State(initialValue: min(max(start, 0), max(slides.count - 1, 0)))
        _playing = State(initialValue: play)
    }

    static let slideSeconds = 5.6

    private var slide: MemorySlide? { slides.indices.contains(index) ? slides[index] : nil }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Brand.viewer.ignoresSafeArea()
                if let slide {
                    MemoryPhoto(photoID: slide.photoID, preview: slide.preview)
                        .blur(radius: 34)
                        .brightness(-0.3)
                        .saturation(1.2)
                        .scaleEffect(1.24)
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                    MemoryPhoto(photoID: slide.photoID, preview: slide.preview)
                        .frame(width: geometry.size.width, height: min(548, geometry.size.height * 0.65))
                        .clipped()
                        .scaleEffect(playing && !reduceMotion && zoomed ? 1.12 : 1, anchor: index % 2 == 0 ? .topLeading : .bottomTrailing)
                        .animation(playing && !reduceMotion && !paused ? .easeOut(duration: 9) : .none, value: zoomed)
                        .id(slide.id)
                        .transition(.opacity.animation(.easeInOut(duration: reduceMotion ? 0.2 : 1.3)))
                        .accessibilityElement()
                        .accessibilityLabel("\(slide.title), \(slide.meta)")
                }
                LinearGradient(stops: [.init(color: Brand.viewer.opacity(0.45), location: 0), .init(color: .clear, location: 0.16),
                                       .init(color: .clear, location: 0.62), .init(color: Brand.viewer.opacity(0.78), location: 0.88)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                    .opacity(chromeHidden ? 0 : 1)
                    .allowsHitTesting(false)
                tapZones
                if !chromeHidden { chrome }
                if showingIntro, let intro { introOverlay(intro) }
            }
        }
        .foregroundStyle(Brand.onViewer)
        .statusBarHidden(chromeHidden)
        .animation(.easeInOut(duration: 0.45), value: chromeHidden)
        .task(id: "\(playing)-\(index)-\(paused)") { await run() }
        .proSheet($offer, pro: pro)
        .sheet(item: $bringingBack) { item in
            if let memories {
                NavigationStack { MemoryBringBackPage(title: slide?.title ?? "Bring back", items: [item], memories: memories) }
            }
        }
        .accessibilityIdentifier("memory-player")
    }

    // MARK: Chrome

    private var chrome: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                ForEach(slides.indices, id: \.self) { position in
                    GeometryReader { bar in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Brand.onViewer.opacity(0.3))
                            Capsule().fill(Brand.onViewer)
                                .frame(width: bar.size.width * fill(position))
                        }
                    }
                    .frame(height: 2.5)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .accessibilityHidden(true)
            HStack {
                HStack(spacing: 6) {
                    Text(who).font(.callout.weight(.bold))
                    if playing { ProBadge(onPhoto: true) } else if slides.count > 1 {
                        Text("· \(index + 1) of \(slides.count)").font(.callout).opacity(0.8)
                    }
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.headline)
                        .frame(width: 44, height: 44)
                        .background(Brand.photoGlass.opacity(0.45), in: Circle())
                }
                .accessibilityLabel("Close")
                .accessibilityIdentifier("viewer-close")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            Spacer()
            if let slide {
                VStack(alignment: .leading, spacing: 4) {
                    Text(slide.title).font(.system(size: 30, weight: .bold))
                    Text(slide.meta).font(.subheadline).opacity(0.9)
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 20)
            }
            HStack(spacing: 10) {
                if playing {
                    Button { paused.toggle() } label: {
                        Image(systemName: paused ? "play.fill" : "pause.fill")
                            .frame(width: 44, height: 44)
                            .background(Brand.photoGlass.opacity(0.45), in: Circle())
                    }
                    .accessibilityLabel(paused ? "Play" : "Pause")
                } else {
                    Button(action: startPlay) {
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill").foregroundStyle(Brand.primary)
                            Text("Play \(who)").font(.subheadline.weight(.semibold)).foregroundStyle(Brand.navy)
                            ProBadge()
                        }
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .background(Brand.onViewer.opacity(0.94), in: Capsule())
                    }
                    .accessibilityIdentifier("viewer-play")
                }
                Spacer()
                if let item = slide?.awayItem, memories != nil, !playing {
                    Button { bringingBack = item } label: {
                        Label("Bring back", systemImage: "arrow.down")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Brand.navy)
                            .padding(.horizontal, 14).frame(height: 44)
                            .background(Brand.onViewer.opacity(0.94), in: Capsule())
                    }
                    .accessibilityIdentifier("viewer-bring-back")
                }
                if let slide { MemoryStatusChip(status: slide.status, onPhoto: true) }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 20)
        }
    }

    private var tapZones: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                Color.clear.contentShape(Rectangle())
                    .frame(width: geometry.size.width * 0.3)
                    .onTapGesture { move(-1) }
                    .accessibilityElement().accessibilityLabel("Previous").accessibilityAddTraits(.isButton)
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { chromeHidden.toggle() }
                    .accessibilityHidden(true)
                Color.clear.contentShape(Rectangle())
                    .frame(width: geometry.size.width * 0.3)
                    .onTapGesture { move(1) }
                    .accessibilityElement().accessibilityLabel("Next").accessibilityAddTraits(.isButton)
            }
            .padding(.top, 120)
            .padding(.bottom, 160)
        }
    }

    private func introOverlay(_ intro: (small: String, big: String)) -> some View {
        VStack(spacing: 8) {
            Text(intro.small.uppercased()).font(.footnote.weight(.semibold)).tracking(2.6)
            Text(intro.big).font(.system(size: 44, weight: .bold)).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Brand.viewer.opacity(0.35))
        .transition(.opacity)
        .allowsHitTesting(false)
    }

    // MARK: Playing

    private func fill(_ position: Int) -> Double {
        if position < index { return 1 }
        if position > index { return 0 }
        return playing ? progress : 1
    }

    private func move(_ step: Int) {
        guard !slides.isEmpty else { return }
        progress = 0
        index = (index + step + slides.count) % slides.count
    }

    private func startPlay() {
        guard pro.allows(.playTheYear) else {
            offer = .memories(.playTheYear)
            return
        }
        paused = false
        playing = true
        if intro != nil {
            showingIntro = true
            Task {
                try? await Task.sleep(for: .seconds(reduceMotion ? 0.9 : 1.9))
                withAnimation { showingIntro = false }
            }
        }
    }

    /// Fills the current segment over 5.6 s, then moves on. Pausing freezes both.
    private func run() async {
        zoomed = false
        guard playing, !paused else { return }
        try? await Task.sleep(for: .milliseconds(50))
        zoomed = true
        let steps = 56
        let start = progress
        for step in 1...steps {
            try? await Task.sleep(for: .seconds(Self.slideSeconds / Double(steps)))
            if Task.isCancelled { return }
            progress = min(1, start + Double(step) / Double(steps) * (1 - start))
        }
        progress = 0
        withAnimation(.easeInOut(duration: reduceMotion ? 0.2 : 1.3)) { move(1) }
    }
}
