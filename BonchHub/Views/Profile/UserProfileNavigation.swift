import SwiftUI

struct OpenUserProfileAction {
    private let handler: (String) -> Void

    init(_ handler: @escaping (String) -> Void) {
        self.handler = handler
    }

    func callAsFunction(userID: String) {
        handler(userID)
    }
}

private struct OpenUserProfileKey: EnvironmentKey {
    static let defaultValue: OpenUserProfileAction? = nil
}

extension EnvironmentValues {
    var openUserProfile: OpenUserProfileAction? {
        get { self[OpenUserProfileKey.self] }
        set { self[OpenUserProfileKey.self] = newValue }
    }
}

struct UserProfileTrailStop {
    let userID: String
    let returnHere: () -> Void
}

private struct UserProfileTrailKey: EnvironmentKey {
    static let defaultValue: [UserProfileTrailStop] = []
}

extension EnvironmentValues {
    var userProfileTrail: [UserProfileTrailStop] {
        get { self[UserProfileTrailKey.self] }
        set { self[UserProfileTrailKey.self] = newValue }
    }
}

extension View {
    func opensUserProfiles(of ownerID: String, _ external: ((String) -> Void)? = nil) -> some View {
        modifier(UserProfileNavigation(ownerID: ownerID, external: external))
    }
}

private struct UserProfileNavigation: ViewModifier {
    let ownerID: String
    let external: ((String) -> Void)?

    @Environment(\.userProfileTrail) private var trail
    @State private var route: PublicProfileRoute?

    func body(content: Content) -> some View {
        if let external {
            content.environment(\.openUserProfile, OpenUserProfileAction(external))
        } else {
            content
                .environment(\.openUserProfile, OpenUserProfileAction { userID in
                    open(userID)
                })
                .navigationDestination(item: $route) { route in
                    PublicProfileView(userId: route.userId, initialProfile: route.initialProfile)
                        .environment(\.userProfileTrail, trail + [stop])
                }
        }
    }

    private var stop: UserProfileTrailStop {
        let route = $route
        return UserProfileTrailStop(userID: ownerID, returnHere: {
            route.wrappedValue = nil
        })
    }

    private func open(_ userID: String) {
        guard userID != ownerID else { return }
        if let earlier = trail.last(where: { $0.userID == userID }) {
            earlier.returnHere()
        } else {
            route = PublicProfileRoute(userId: userID)
        }
    }
}
