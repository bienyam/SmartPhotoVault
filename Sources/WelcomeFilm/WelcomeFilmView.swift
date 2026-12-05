import SwiftUI
import WebKit

/// The welcome film, exactly as Ben approved it (2026-12-04, locked). It plays the approved film file itself,
/// built from mockups/approved/welcome-film-2026-12-04.html by Scripts/make_welcome_film.py, so every scene, word,
/// picture and timing is the approved one: six scenes (full phone, move out, get back, make smaller, Memories,
/// we tidy), then the tangerine ending with "Get started". It plays by itself; a tap jumps to the next scene and
/// Skip goes to the ending. The pictures are bundled demo photos, never the person's own, and nothing leaves the
/// iPhone: the page is local and loads nothing from the network.
struct WelcomeFilmView: UIViewRepresentable {
    /// "Get started": on to Free up.
    let start: () -> Void

    static let resource = "welcome-film"
    static var url: URL? { Bundle.main.url(forResource: resource, withExtension: "html") }

    func makeCoordinator() -> Coordinator { Coordinator(start: start) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(context.coordinator, name: "film")
        configuration.suppressesIncrementalRendering = true
        let view = WKWebView(frame: .zero, configuration: configuration)
        // The page's own cream, so there is no white flash while it loads.
        view.isOpaque = false
        view.backgroundColor = UIColor(Brand.welcomeFilmPage)
        view.scrollView.backgroundColor = UIColor(Brand.welcomeFilmPage)
        view.scrollView.isScrollEnabled = false
        view.scrollView.bounces = false
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.allowsLinkPreview = false
        view.accessibilityIdentifier = "welcome-film"
        if let url = Self.url {
            view.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.start = start
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "film")
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        var start: () -> Void
        private var started = false

        init(start: @escaping () -> Void) { self.start = start }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "film", message.body as? String == "start", !started else { return }
            started = true
            start()
        }
    }
}
