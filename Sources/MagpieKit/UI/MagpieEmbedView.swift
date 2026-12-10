#if canImport(SwiftUI) && canImport(WebKit) && (os(iOS) || os(macOS) || os(visionOS))
import SwiftUI
import WebKit

/// A shared video, in place: its thumbnail with a play button, and on tap the
/// platform's own player (TikTok, Instagram, YouTube). A share without a
/// player shows its thumbnail only.
///
///     MagpieEmbedView(share: share)
///         .clipShape(.rect(cornerRadius: 16))
public struct MagpieEmbedView: View {
    private let embedURL: URL?
    private let thumbnailURL: URL?
    private let aspectRatio: Double
    @State private var playing = false

    public init(share: MagpieShare) {
        self.init(embedURL: share.media?.embedUrl, thumbnailURL: share.media?.thumbnailUrl, aspectRatio: share.media?.aspectRatio ?? 9.0 / 16.0)
    }

    public init(embedURL: URL?, thumbnailURL: URL?, aspectRatio: Double = 9.0 / 16.0) {
        self.embedURL = embedURL
        self.thumbnailURL = thumbnailURL
        self.aspectRatio = aspectRatio
    }

    public var body: some View {
        Color.black
            .aspectRatio(aspectRatio, contentMode: .fit)
            .overlay {
                if playing, let embedURL {
                    MagpiePlayer(url: embedURL)
                } else {
                    poster
                }
            }
            .clipped()
    }

    @ViewBuilder private var poster: some View {
        ZStack {
            if let thumbnailURL {
                AsyncImage(url: thumbnailURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.gray.opacity(0.2)
                }
            }
            if embedURL != nil {
                Button {
                    playing = true
                } label: {
                    Image(systemName: "play.fill")
                        .font(.title2)
                        .foregroundStyle(.white)
                        .padding(18)
                        .background(.ultraThinMaterial, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Play", bundle: .module))
            }
        }
    }
}

/// The platform's player in a web view. The players are made to sit in an
/// iframe on a page with an address (YouTube refuses to play without one),
/// so the web view gets a page of its own with the app's bundle id as host.
struct MagpiePlayer {
    let url: URL

    private var page: String {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var query = components?.queryItems ?? []
        if !query.contains(where: { $0.name == "autoplay" }) { query.append(.init(name: "autoplay", value: "1")) }
        components?.queryItems = query
        let src = (components?.url ?? url).absoluteString.replacingOccurrences(of: "\"", with: "%22")
        return """
        <!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
        <style>html,body{margin:0;height:100%;background:#000}iframe{border:0;width:100%;height:100%}</style></head>
        <body><iframe src="\(src)" allow="autoplay; encrypted-media; fullscreen; picture-in-picture" allowfullscreen></iframe></body></html>
        """
    }

    private var origin: URL {
        let host = (Bundle.main.bundleIdentifier ?? "magpiekit.local").lowercased()
        return URL(string: "https://\(host)") ?? URL(string: "https://magpiekit.local")!
    }

    fileprivate func make() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        #if os(iOS) || os(visionOS)
        configuration.allowsInlineMediaPlayback = true
        #endif
        let view = WKWebView(frame: .zero, configuration: configuration)
        #if os(iOS) || os(visionOS)
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.isScrollEnabled = false
        view.scrollView.contentInsetAdjustmentBehavior = .never
        #endif
        view.loadHTMLString(page, baseURL: origin)
        return view
    }
}

#if os(macOS)
extension MagpiePlayer: NSViewRepresentable {
    func makeNSView(context: Context) -> WKWebView { make() }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
#else
extension MagpiePlayer: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { make() }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
#endif
#endif
