import SwiftUI
import UIKit

enum AppTab: Int, Hashable, CaseIterable {
    case menu = 0
    case messages = 1
    case schedule = 2
    case profile = 3
    case feed = 4
}

extension AppTab {
    static func isMessagesAvailable(isDemoMode: Bool, userId: String) -> Bool {
        isDemoMode || !userId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isAvailable: Bool {
        let isSignedIn = AppTab.isMessagesAvailable(
            isDemoMode: DemoModeStore.isEnabled,
            userId: UserDefaults.standard.string(forKey: "lastUserId") ?? ""
        )
        switch self {
        case .messages:
            return isSignedIn
        case .feed:
            return isSignedIn && FeedTabBarSetting.isEnabled
        case .menu, .schedule, .profile:
            return true
        }
    }
}

struct TabRootActions {
    var scrollView: () -> UIScrollView? = { nil }
    var popToRoot: () -> Bool = { false }
    var atRoot: () -> Void = {}
    var onReselect: () -> Void = {}
}

@MainActor
final class TabReselectPolicy {
    weak var tabBarController: UITabBarController?

    private var roots: [AppTab: TabRootActions] = [:]
    private let clock = ContinuousClock()
    private var lastHandled: (tab: AppTab, at: ContinuousClock.Instant)?

    private let deduplicationWindow: Duration = .milliseconds(150)

    func register(_ actions: TabRootActions, for tab: AppTab) {
        roots[tab] = actions
    }

    func handleReselect(of tab: AppTab) {
        guard !isDuplicate(tab) else { return }

        let actions = roots[tab] ?? TabRootActions()

        actions.onReselect()

        if let scrollView = actions.scrollView() ?? visibleScrollView(), !scrollView.isScrolledToTop {
            scrollView.scrollToTop()
            return
        }

        guard !actions.popToRoot() else { return }

        actions.atRoot()
    }

    private func isDuplicate(_ tab: AppTab) -> Bool {
        let now = clock.now
        defer { lastHandled = (tab, now) }

        guard let lastHandled, lastHandled.tab == tab else { return false }
        return lastHandled.at.duration(to: now) < deduplicationWindow
    }

    private func visibleScrollView() -> UIScrollView? {
        guard let tabBarController else { return nil }

        let root = tabBarController.selectedViewController
        guard let rootView = root?.view else { return nil }

        return Self.firstVerticalScrollView(in: rootView)
    }

    private static func firstVerticalScrollView(in root: UIView) -> UIScrollView? {
        var queue: [UIView] = [root]

        while !queue.isEmpty {
            let view = queue.removeFirst()

            if let scrollView = view as? UIScrollView, scrollView.canScrollVertically {
                return scrollView
            }

            queue.append(contentsOf: view.subviews.filter { !$0.isHidden && $0.alpha > 0 })
        }

        return nil
    }
}

extension TabRootActions {
    static func navigationStack<Destination>(
        path: Binding<[Destination]>,
        atRoot: @escaping () -> Void = {},
        onReselect: @escaping () -> Void = {}
    ) -> TabRootActions {
        TabRootActions(
            popToRoot: {
                guard !path.wrappedValue.isEmpty else { return false }
                path.wrappedValue.removeAll()
                return true
            },
            atRoot: atRoot,
            onReselect: onReselect
        )
    }
}

private struct TabReselectPolicyKey: EnvironmentKey {
    static let defaultValue: TabReselectPolicy? = nil
}

extension EnvironmentValues {
    var tabReselectPolicy: TabReselectPolicy? {
        get { self[TabReselectPolicyKey.self] }
        set { self[TabReselectPolicyKey.self] = newValue }
    }
}

private struct TabRootRegistration: ViewModifier {
    @Environment(\.tabReselectPolicy) private var policy

    let tab: AppTab
    let actions: TabRootActions

    func body(content: Content) -> some View {
        content.onAppear {
            policy?.register(actions, for: tab)
        }
    }
}

extension View {
    func tabRoot(_ tab: AppTab, _ actions: TabRootActions) -> some View {
        modifier(TabRootRegistration(tab: tab, actions: actions))
    }
}
