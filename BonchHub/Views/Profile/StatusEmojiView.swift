import SwiftUI
import WebKit

struct StatusEmojiView: View {
    private let url: URL?

    @State private var content: StatusEmojiContent?

    init(urlString: String?) {
        let url = urlString
            .flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : URL(string: $0) }
        self.url = url
        _content = State(initialValue: url.flatMap { StatusEmojiStore.shared.cachedContent(for: $0) })
    }

    var body: some View {
        Group {
            switch content {
            case .image(let image):
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            case .animated(let fileURL):
                WebMView(url: fileURL)
            case nil:
                Color.clear
            }
        }
        .task(id: url) {
            await loadContent()
        }
    }

    private func loadContent() async {
        guard let url else { return }

        if let cached = StatusEmojiStore.shared.cachedContent(for: url) {
            content = cached
            return
        }

        let loaded = await StatusEmojiStore.shared.content(for: url)
        guard !Task.isCancelled else { return }
        guard let loaded else { return }
        content = loaded
    }
}

private struct WebMView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        guard context.coordinator.loadedURL != url else { return }
        context.coordinator.loadedURL = url
        uiView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var loadedURL: URL?
    }
}
