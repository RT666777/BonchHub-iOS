import Combine
import SwiftUI

@MainActor
func withoutNavigationAnimation<Result>(_ change: () -> Result) -> Result {
    var transaction = Transaction()
    transaction.disablesAnimations = true
    return withTransaction(transaction, change)
}

@MainActor
final class DeepLinkRouter: ObservableObject {
    @Published private(set) var pendingDestination: DeepLinkDestination?

    private let highlighter: DeepLinkHighlighter
    private var pendingLink: DeepLink?
    private var expiryTask: Task<Void, Never>?

    private static let claimWindow: Duration = .seconds(6)

    init(highlighter: DeepLinkHighlighter) {
        self.highlighter = highlighter
    }

    func handOff(_ link: DeepLink) {
        pendingLink = link
        pendingDestination = link.destination

        expiryTask?.cancel()
        expiryTask = Task { [weak self] in
            try? await Task.sleep(for: Self.claimWindow)
            guard !Task.isCancelled else { return }
            self?.dropPending()
        }
    }

    func claim(_ handle: (DeepLinkDestination) -> Bool) {
        guard let link = pendingLink else { return }

        let isTaken = link.destination.isPresentedOverCurrentScreen
            ? withoutNavigationAnimation { handle(link.destination) }
            : handle(link.destination)
        guard isTaken else { return }

        dropPending()
        if let highlight = link.highlight {
            highlighter.arm(highlight)
        }
    }

    private func dropPending() {
        expiryTask?.cancel()
        expiryTask = nil
        pendingLink = nil
        pendingDestination = nil
    }
}

private struct DeepLinkClaim: ViewModifier {
    let handle: (DeepLinkDestination) -> Bool

    @EnvironmentObject private var router: DeepLinkRouter

    func body(content: Content) -> some View {
        content
            .onAppear { router.claim(handle) }
            .onChange(of: router.pendingDestination) { _, _ in router.claim(handle) }
    }
}

extension View {
    func onDeepLink(perform handle: @escaping (DeepLinkDestination) -> Bool) -> some View {
        modifier(DeepLinkClaim(handle: handle))
    }
}

struct OpenDeepLinkAction {
    private let action: (DeepLink) -> Void

    init(_ action: @escaping (DeepLink) -> Void) {
        self.action = action
    }

    func callAsFunction(_ link: DeepLink) {
        action(link)
    }
}

private struct OpenDeepLinkKey: EnvironmentKey {
    static let defaultValue = OpenDeepLinkAction { _ in }
}

extension EnvironmentValues {
    var openDeepLink: OpenDeepLinkAction {
        get { self[OpenDeepLinkKey.self] }
        set { self[OpenDeepLinkKey.self] = newValue }
    }
}
