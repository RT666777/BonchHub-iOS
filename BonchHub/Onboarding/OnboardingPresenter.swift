import SwiftUI
import UIKit

@MainActor
final class OnboardingPresenter {
    static let shared = OnboardingPresenter()

    private static let windowLevel = UIWindow.Level.alert + 2
    private static let appearDuration: TimeInterval = 0.3
    private static let dismissDuration: TimeInterval = 0.4

    private var window: UIWindow?
    private weak var previousKeyWindow: UIWindow?
    private var isDismissing = false
    private var dismissalWaiters: [CheckedContinuation<Void, Never>] = []

    private init() {}

    func presentIfNeeded(_ release: OnboardingRelease = .current, profile: ProfileViewModel) {
        guard window == nil,
              OnboardingStore.shouldPresent(release),
              let scene = Self.applicationScene
        else { return }

        present(release, profile: profile, in: scene, animated: false) {
            OnboardingStore.markCompleted(release)
        }
    }

    @discardableResult
    func waitUntilDismissed() async -> Bool {
        guard window != nil else { return false }
        await withCheckedContinuation { continuation in
            dismissalWaiters.append(continuation)
        }
        return true
    }

    private func present(
        _ release: OnboardingRelease,
        profile: ProfileViewModel,
        in scene: UIWindowScene,
        animated: Bool,
        offersAllSettings: Bool = false,
        onComplete: (() -> Void)?
    ) {
        let profileSetup = release.profileSetup.flatMap { Self.profileSetup($0, for: profile) }
        let profilePreview = profileSetup.map { OnboardingLiveScreen(OnboardingProfilePreview(model: $0)) }
        let settings = release.settings == nil ? nil : OnboardingSettingsModel.make(for: profile, offersEverything: offersAllSettings)
        let settingsPreview = settings.map { OnboardingLiveScreen(OnboardingSettingsPreview(model: $0)) }
        let controller = OnboardingHostingController(
            rootView: OnboardingView(
                release: release,
                profileSetup: profileSetup,
                profilePreview: profilePreview?.view,
                settings: settings,
                settingsPreview: settingsPreview?.view
            ) { [weak self] in
                onComplete?()
                self?.dismiss()
            }
        )
        profilePreview?.attach(to: controller)
        settingsPreview?.attach(to: controller)

        let window = UIWindow(windowScene: scene)
        window.windowLevel = Self.windowLevel
        window.overrideUserInterfaceStyle = .dark
        window.backgroundColor = .clear
        window.rootViewController = controller
        previousKeyWindow = scene.keyWindow
        self.window = window
        isDismissing = false

        guard animated else {
            window.makeKeyAndVisible()
            return
        }
        controller.view.alpha = 0
        window.makeKeyAndVisible()
        UIView.animate(withDuration: Self.appearDuration, delay: 0, options: [.curveEaseOut]) {
            controller.view.alpha = 1
        }
    }

    private func dismiss() {
        guard let window, !isDismissing else { return }
        isDismissing = true
        window.isUserInteractionEnabled = false

        let contentView = window.rootViewController?.view
        UIView.animate(
            withDuration: Self.dismissDuration,
            delay: 0,
            options: [.curveEaseInOut, .beginFromCurrentState]
        ) {
            contentView?.alpha = 0
            contentView?.transform = CGAffineTransform(scaleX: 1.06, y: 1.06)
        } completion: { _ in
            self.tearDown(window)
        }
    }

    private func tearDown(_ dismissedWindow: UIWindow) {
        guard window === dismissedWindow else { return }

        let wasKey = dismissedWindow.isKeyWindow
        let scene = dismissedWindow.windowScene
        let previousKeyWindow = previousKeyWindow
        dismissedWindow.isHidden = true
        dismissedWindow.rootViewController = nil
        window = nil
        self.previousKeyWindow = nil
        isDismissing = false

        if wasKey, let scene {
            scene.keyWindowCandidate(preferring: previousKeyWindow)?.makeKey()
        }

        let waiters = dismissalWaiters
        dismissalWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }

    private static func profileSetup(
        _ page: OnboardingProfileSetupPage,
        for profile: ProfileViewModel
    ) -> OnboardingProfileSetupModel? {
        guard profile.isLoggedIn, !profile.lastUserId.isEmpty else { return nil }
        return OnboardingProfileSetupModel(profile: profile, proposesPublicProfile: page.proposesPublicProfile)
    }

    private static var applicationScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
            ?? scenes.first
    }
}

private final class OnboardingHostingController: UIHostingController<OnboardingView> {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        traitCollection.userInterfaceIdiom == .pad ? .all : .portrait
    }
}
