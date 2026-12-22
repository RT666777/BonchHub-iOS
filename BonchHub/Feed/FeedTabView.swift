import SwiftUI

enum FeedTabBarSetting {
    static let storageKey = "isFeedInTabBar"

    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: storageKey)
    }

    static func set(_ isInTabBar: Bool) {
        UserDefaults.standard.set(isInTabBar, forKey: storageKey)
    }
}

struct SetFeedInTabBarAction {
    private let action: (Bool) -> Void

    init(_ action: @escaping (Bool) -> Void) {
        self.action = action
    }

    func callAsFunction(_ isInTabBar: Bool) {
        action(isInTabBar)
    }
}

private struct SetFeedInTabBarKey: EnvironmentKey {
    static let defaultValue = SetFeedInTabBarAction { _ in }
}

extension EnvironmentValues {
    var setFeedInTabBar: SetFeedInTabBarAction {
        get { self[SetFeedInTabBarKey.self] }
        set { self[SetFeedInTabBarKey.self] = newValue }
    }
}

struct FeedTabBarMenuItem: View {
    @AppStorage(FeedTabBarSetting.storageKey) private var isFeedInTabBar = false
    @AppStorage("lastUserId") private var userId = ""
    @AppStorage("isDemoModeEnabled") private var isDemoMode = false
    @Environment(\.setFeedInTabBar) private var setFeedInTabBar

    var body: some View {
        if AppTab.isMessagesAvailable(isDemoMode: isDemoMode, userId: userId) {
            Button {
                setFeedInTabBar(!isFeedInTabBar)
            } label: {
                if isFeedInTabBar {
                    Label("Убрать из таб-бара", systemImage: "pin.slash")
                } else {
                    Label("Добавить в таб-бар", systemImage: "pin")
                }
            }
        }
    }
}

struct FeedTabView: View {
    @State private var navigationPath: [MenuRoute] = []

    var body: some View {
        NavigationStack(path: $navigationPath) {
            FeedView()
                .navigationDestination(for: MenuRoute.self) { route in
                    switch route {
                    case let .feedPost(id, replying):
                        FeedPostDetailView(postID: id, startsReplying: replying)
                    case let .publicProfile(route):
                        PublicProfileView(userId: route.userId, initialProfile: route.initialProfile)
                    case let .teacher(id):
                        LinkedTeacherDetailView(teacherID: id)
                    case .section, .searchSection:
                        EmptyView()
                    }
                }
        }
        .environment(\.openFeedRoute, FeedOpenAction { route in
            navigationPath.append(route)
        })
        .tabRoot(.feed, .navigationStack(path: $navigationPath))
        .onDeepLink { destination in
            guard destination.tab == .feed else { return false }
            switch destination {
            case let .feedPost(postID):
                navigationPath = [.feedPost(id: postID, replying: false)]
            default:
                navigationPath = []
            }
            return true
        }
    }
}
