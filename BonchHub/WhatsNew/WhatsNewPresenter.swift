import SwiftUI
import UIKit

extension View {
    func whatsNewOnFirstLaunch(_ page: WhatsNewPage = .current) -> some View {
        modifier(WhatsNewLaunchModifier(page: page))
    }
}

private struct WhatsNewLaunchModifier: ViewModifier {
    private static let presentationDelay = Duration.milliseconds(400)

    let page: WhatsNewPage

    func body(content: Content) -> some View {
        content.task {
            guard WhatsNewStore.shouldPresent(page) else { return }
            try? await Task.sleep(for: Self.presentationDelay)
            guard !Task.isCancelled else { return }
            WhatsNewPresenter.presentIfNeeded(page)
        }
    }
}

@MainActor
enum WhatsNewPresenter {
    static func presentIfNeeded(_ page: WhatsNewPage = .current) {
        guard WhatsNewStore.shouldPresent(page),
              let topController = topMostViewController() else { return }

        if let coordinator = topController.transitionCoordinator {
            let willNotify = coordinator.animate(alongsideTransition: nil) { _ in
                presentIfNeeded(page)
            }
            if willNotify { return }
        }

        present(page, over: topController)
    }

    private static func present(_ page: WhatsNewPage, over controller: UIViewController) {
        let screen = WhatsNewViewController(page: page)
        screen.onContinue = { [weak screen] in
            screen?.dismiss(animated: true)
        }
        screen.onDidAppear = {
            WhatsNewStore.markPresented(page)
        }
        controller.present(screen, animated: true)
    }

    private static func topMostViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }

        guard let window = scene?.keyWindow ?? scene?.windows.first,
              var controller = window.rootViewController else { return nil }

        while let presented = controller.presentedViewController, !presented.isBeingDismissed {
            controller = presented
        }
        return controller
    }
}
