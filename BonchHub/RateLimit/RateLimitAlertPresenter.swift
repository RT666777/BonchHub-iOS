import UIKit

@MainActor
final class RateLimitAlertPresenter {
    static let shared = RateLimitAlertPresenter()

    private static let windowLevel = UIWindow.Level.alert + 3

    private var window: UIWindow?
    private weak var host: RateLimitAlertHostController?
    private weak var alert: UIAlertController?
    private weak var previousKeyWindow: UIWindow?
    private var notice: RateLimitNotice?
    private var queued: RateLimitNotice?
    private var countdown: Task<Void, Never>?

    private init() {}

    func report(_ notice: RateLimitNotice) {
        guard notice.presentation == .alert,
              UIApplication.shared.applicationState == .active
        else { return }

        if let current = self.notice {
            if host?.isAlertLeaving == true {
                queued = notice
            } else {
                self.notice = Self.merged(current, with: notice)
                refreshContent()
            }
            return
        }

        guard let scene = Self.activeScene else { return }
        present(notice, in: scene)
    }

    private static func merged(_ current: RateLimitNotice, with incoming: RateLimitNotice) -> RateLimitNotice {
        guard current.scope == incoming.scope,
              let currentRetry = current.retryAt,
              let incomingRetry = incoming.retryAt,
              currentRetry > incomingRetry
        else { return incoming }

        return RateLimitNotice(
            scope: incoming.scope,
            title: incoming.title,
            message: incoming.message,
            retryAt: currentRetry,
            presentation: incoming.presentation
        )
    }

    private func present(_ notice: RateLimitNotice, in scene: UIWindowScene) {
        let alert = UIAlertController(title: notice.title, message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Понятно", style: .cancel) { [weak self] _ in
            self?.tearDown()
        })

        let host = RateLimitAlertHostController(alert: alert, statusBarSource: scene.keyWindow)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = Self.windowLevel
        window.backgroundColor = .clear
        window.rootViewController = host

        self.notice = notice
        self.alert = alert
        self.host = host
        self.window = window
        previousKeyWindow = scene.keyWindow
        refreshContent()

        window.makeKeyAndVisible()
    }

    private func refreshContent() {
        countdown?.cancel()
        countdown = nil
        guard let notice, let alert else { return }

        alert.title = notice.title
        alert.message = Self.message(for: notice, now: Date())

        guard let retryAt = notice.retryAt, retryAt > Date() else { return }
        countdown = Task { [weak self] in
            while !Task.isCancelled {
                let remaining = retryAt.timeIntervalSinceNow
                guard remaining > 0 else { break }
                let untilNextSecond = remaining - remaining.rounded(.down)
                try? await Task.sleep(for: .seconds(untilNextSecond > 0.01 ? untilNextSecond : 1))
                guard !Task.isCancelled, let self, let alert = self.alert, let notice = self.notice else { return }
                alert.message = Self.message(for: notice, now: Date())
            }
        }
    }

    private static func message(for notice: RateLimitNotice, now: Date) -> String {
        guard let retryAt = notice.retryAt else { return notice.message }
        return "\(notice.message)\n\(RetryMomentFormatter.retrySentence(until: retryAt, now: now))"
    }

    private func tearDown() {
        countdown?.cancel()
        countdown = nil
        notice = nil
        alert = nil
        host = nil
        defer {
            if let queued {
                self.queued = nil
                report(queued)
            }
        }

        guard let window else { return }
        let wasKey = window.isKeyWindow
        let scene = window.windowScene
        let previousKeyWindow = previousKeyWindow
        window.isHidden = true
        window.rootViewController = nil
        self.window = nil
        self.previousKeyWindow = nil

        if wasKey, let scene {
            scene.keyWindowCandidate(preferring: previousKeyWindow)?.makeKey()
        }
    }

    private static var activeScene: UIWindowScene? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
    }
}

private final class RateLimitAlertHostController: UIViewController {
    private let alert: UIAlertController
    private weak var statusBarSource: UIWindow?
    private var didPresent = false

    init(alert: UIAlertController, statusBarSource: UIWindow?) {
        self.alert = alert
        self.statusBarSource = statusBarSource
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didPresent else { return }
        didPresent = true
        present(alert, animated: true)
    }

    var isAlertLeaving: Bool {
        didPresent && (alert.isBeingDismissed || alert.presentingViewController == nil)
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        statusBarController(\.childForStatusBarStyle)?.preferredStatusBarStyle ?? .default
    }

    override var prefersStatusBarHidden: Bool {
        statusBarController(\.childForStatusBarHidden)?.prefersStatusBarHidden ?? false
    }

    private func statusBarController(_ delegate: KeyPath<UIViewController, UIViewController?>) -> UIViewController? {
        var controller = statusBarSource?.rootViewController
        while let presented = controller?.presentedViewController, !presented.isBeingDismissed {
            controller = presented
        }
        while let child = controller?[keyPath: delegate] {
            controller = child
        }
        return controller
    }
}
