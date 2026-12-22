import UIKit

@MainActor
final class UserProfilePresenter {
    static let shared = UserProfilePresenter()

    private weak var store: UserMessagingStore?
    private var resolution: Task<Void, Never>?

    var messagingStore: UserMessagingStore? { store }

    private init() {}

    func configure(store: UserMessagingStore) {
        self.store = store
    }

    func open(username: String) {
        let name = Username.normalized(username)
        guard !name.isEmpty else { return }

        resolution?.cancel()
        resolution = Task { [weak self] in
            guard let self else { return }

            if let cached = await UsernameDirectory.shared.cachedProfile(for: name) {
                self.present(profile: cached)
                return
            }

            let indicator = UserProfileResolutionIndicator()
            indicator.showAfterDelay()
            defer { indicator.hide() }

            do {
                let profile = try await withTaskCancellationHandler {
                    try await UsernameDirectory.shared.profile(for: name)
                } onCancel: {
                    Task { @MainActor in indicator.hide() }
                }
                guard !Task.isCancelled, !indicator.isCancelled else { return }
                self.present(profile: profile)
            } catch where !error.isCancellation {
                guard !Task.isCancelled, !indicator.isCancelled else { return }
                self.presentFailure(for: name, error: error)
            } catch {}
        }
    }

    func open(profile: PublicUserResponse) {
        present(profile: profile)
    }

    func open(userID: String) {
        present(userID: userID, initialProfile: nil)
    }

    private func present(profile: PublicUserResponse) {
        present(userID: profile.userId, initialProfile: profile)
    }

    private func present(userID: String, initialProfile: PublicUserResponse?) {
        guard let store else {
            return
        }

        if let navigationController = ChatOverlayPresenter.shared.presentedNavigationController,
           let existing = navigationController.viewControllers.last(where: {
               ($0 as? UserMessagingPublicProfileHostingController)?.userID == userID
           }) {
            if navigationController.topViewController !== existing {
                navigationController.popToViewController(existing, animated: true)
            }
            return
        }

        let controller = UserMessagingPublicProfileHostingController(
            store: store,
            userId: userID,
            initialProfile: initialProfile,
            onOpenChat: { route in
                guard let navigationController = ChatOverlayPresenter.shared.presentedNavigationController else {
                    return
                }
                let chat = UserMessagingChatHostingController(store: store, route: route)
                chat.hidesBottomBarWhenPushed = true
                navigationController.pushViewController(chat, animated: true)
            }
        )
        controller.hidesBottomBarWhenPushed = true

        if let navigationController = ChatOverlayPresenter.shared.presentedNavigationController {
            navigationController.pushViewController(controller, animated: true)
            return
        }

        guard let source = Self.topViewController() else { return }
        let navigationController = TelegramLikeChatNavigationController(rootViewController: controller)
        ChatOverlayPresenter.shared.present(navigationController, from: source) {}
    }

    private func presentFailure(for username: String, error: Error) {
        let message: String
        if let error = error as? UsernameUpdateError, error == .notFound {
            message = "Пользователя \(Username.display(username)) нет или его профиль скрыт."
        } else {
            message = "Не удалось открыть профиль. Проверьте соединение и попробуйте ещё раз."
        }

        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.view.tintColor = .systemBlue
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        Self.topViewController()?.present(alert, animated: true)
    }

    static func topViewController() -> UIViewController? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }

        return topViewController(from: window?.rootViewController)
    }

    private static func topViewController(from viewController: UIViewController?) -> UIViewController? {
        if let navigationController = viewController as? UINavigationController {
            return topViewController(from: navigationController.visibleViewController)
        }
        if let tabBarController = viewController as? UITabBarController {
            return topViewController(from: tabBarController.selectedViewController)
        }
        if let presented = viewController?.presentedViewController {
            return topViewController(from: presented)
        }
        return viewController
    }
}

@MainActor
private final class UserProfileResolutionIndicator: NSObject {
    private static let appearanceDelay: Duration = .milliseconds(250)

    private(set) var isCancelled = false

    private var containerView: UIView?
    private var appearance: Task<Void, Never>?

    func showAfterDelay() {
        appearance = Task { [weak self] in
            try? await Task.sleep(for: Self.appearanceDelay)
            guard !Task.isCancelled else { return }
            self?.show()
        }
    }

    func hide() {
        appearance?.cancel()
        appearance = nil

        guard let containerView else { return }
        self.containerView = nil
        UIView.animate(withDuration: 0.15) {
            containerView.alpha = 0
        } completion: { _ in
            containerView.removeFromSuperview()
        }
    }

    @objc private func cancelTapped() {
        isCancelled = true
        hide()
    }

    private func show() {
        guard containerView == nil,
              let window = UserProfilePresenter.topViewController()?.view.window
        else {
            return
        }

        let container = UIView(frame: window.bounds)
        container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.backgroundColor = .clear
        container.alpha = 0
        container.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(cancelTapped)))

        let panel = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
        panel.layer.cornerRadius = 14
        panel.layer.cornerCurve = .continuous
        panel.clipsToBounds = true
        panel.translatesAutoresizingMaskIntoConstraints = false

        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.startAnimating()

        panel.contentView.addSubview(spinner)
        container.addSubview(panel)
        window.addSubview(container)

        NSLayoutConstraint.activate([
            panel.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            panel.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            panel.widthAnchor.constraint(equalToConstant: 64),
            panel.heightAnchor.constraint(equalToConstant: 64),
            spinner.centerXAnchor.constraint(equalTo: panel.contentView.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: panel.contentView.centerYAnchor)
        ])

        containerView = container
        UIView.animate(withDuration: 0.15) {
            container.alpha = 1
        }
    }
}
