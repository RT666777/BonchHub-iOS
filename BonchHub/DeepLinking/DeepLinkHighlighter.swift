import Combine
import SwiftUI
import UIKit

@MainActor
final class DeepLinkHighlighter: ObservableObject {
    struct Request: Equatable {
        let anchor: DeepLinkHighlight
        let id = UUID()
    }

    @Published private(set) var request: Request?

    private var expiryTask: Task<Void, Never>?

    private static let arrivalWindow: Duration = .seconds(5)

    func arm(_ anchor: DeepLinkHighlight) {
        request = Request(anchor: anchor)

        expiryTask?.cancel()
        expiryTask = Task { [weak self] in
            try? await Task.sleep(for: Self.arrivalWindow)
            guard !Task.isCancelled else { return }
            self?.drop()
        }
    }

    func claim(_ anchor: DeepLinkHighlight) -> Bool {
        guard request?.anchor == anchor else { return false }
        drop()
        return true
    }

    private func drop() {
        expiryTask?.cancel()
        expiryTask = nil
        request = nil
    }
}

extension View {
    func deepLinkHighlightedRow(_ anchor: DeepLinkHighlight) -> some View {
        modifier(DeepLinkHighlightedRow(anchor: anchor))
    }
}

extension View {
    func revealsDeepLinkRows() -> some View {
        modifier(DeepLinkRowRevealer())
    }
}

private struct DeepLinkRowRevealer: ViewModifier {
    @EnvironmentObject private var highlighter: DeepLinkHighlighter

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content
                .onAppear { reveal(with: proxy) }
                .onChange(of: highlighter.request) { _, _ in reveal(with: proxy) }
        }
    }

    private func reveal(with proxy: ScrollViewProxy) {
        guard let anchor = highlighter.request?.anchor else { return }
        DispatchQueue.main.async {
            guard highlighter.request?.anchor == anchor else { return }
            withAnimation(.smooth) {
                proxy.scrollTo(anchor, anchor: .center)
            }
        }
    }
}

private struct DeepLinkHighlightedRow: ViewModifier {
    let anchor: DeepLinkHighlight

    @EnvironmentObject private var highlighter: DeepLinkHighlighter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("isAnimationsEnabled") private var isAnimationsEnabled = true

    @State private var revealToken: UUID?

    func body(content: Content) -> some View {
        content
            .listRowBackground(
                ZStack {
                    Color(.secondarySystemGroupedBackground)
                    DeepLinkRowFlashOverlay(token: revealToken, animated: animated)
                }
                .background(DeepLinkRowRevealProbe(token: revealToken))
                .allowsHitTesting(false)
            )
            .onAppear { flashIfRequested() }
            .onChange(of: highlighter.request) { _, _ in flashIfRequested() }
            .id(anchor)
    }

    private var animated: Bool {
        isAnimationsEnabled && !reduceMotion
    }

    private func flashIfRequested() {
        guard highlighter.claim(anchor) else { return }

        HapticManager.shared.impact(.soft)
        revealToken = UUID()
    }
}

private struct DeepLinkRowFlashOverlay: UIViewRepresentable {
    let token: UUID?
    let animated: Bool

    func makeUIView(context: Context) -> FlashView {
        FlashView()
    }

    func updateUIView(_ uiView: FlashView, context: Context) {
        uiView.flashIfNeeded(token: token, animated: animated)
    }

    final class FlashView: UIView {
        private var lastToken: UUID?

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .systemGray4
            alpha = 0
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        func flashIfNeeded(token: UUID?, animated: Bool) {
            guard let token, token != lastToken else { return }
            lastToken = token
            flash(animated: animated)
        }

        private func flash(animated: Bool) {
            layer.removeAllAnimations()

            let holdThenFade = {
                UIView.animate(
                    withDuration: 0.85,
                    delay: 0.9,
                    options: [.curveEaseInOut, .beginFromCurrentState]
                ) { self.alpha = 0 }
            }

            guard animated else {
                alpha = 1
                holdThenFade()
                return
            }

            alpha = 0
            UIView.animate(
                withDuration: 0.22,
                delay: 0,
                options: [.curveEaseOut, .beginFromCurrentState]
            ) {
                self.alpha = 1
            } completion: { finished in
                guard finished else { return }
                holdThenFade()
            }
        }
    }
}

private struct DeepLinkRowRevealProbe: UIViewRepresentable {
    let token: UUID?

    func makeUIView(context: Context) -> ProbeView {
        ProbeView()
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.reveal(token: token)
    }

    final class ProbeView: UIView {
        private var lastToken: UUID?

        func reveal(token: UUID?) {
            guard let token, token != lastToken else { return }
            lastToken = token

            DispatchQueue.main.async { [weak self] in
                self?.scrollIntoView()
            }
        }

        private func scrollIntoView() {
            guard let scrollView = enclosingScrollView else { return }

            let target = convert(bounds, to: scrollView).insetBy(dx: 0, dy: -24)
            let visible = CGRect(origin: scrollView.contentOffset, size: scrollView.bounds.size)
                .inset(by: scrollView.adjustedContentInset)
            guard !visible.contains(target) else { return }

            scrollView.scrollRectToVisible(target, animated: true)
        }

        private var enclosingScrollView: UIScrollView? {
            sequence(first: self as UIView, next: { $0.superview })
                .lazy
                .compactMap { $0 as? UIScrollView }
                .first
        }
    }
}
