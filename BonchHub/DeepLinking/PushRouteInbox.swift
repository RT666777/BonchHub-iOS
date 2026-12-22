import Combine
import Foundation

@MainActor
final class PushRouteInbox: ObservableObject {
    static let shared = PushRouteInbox()

    @Published private(set) var pendingLink: DeepLink?

    private let defaults: UserDefaults
    private let clock: () -> Date
    private static let storageKey = "pendingPushDeepLink"
    private static let receivedAtKey = "pendingPushDeepLinkReceivedAt"

    private static let freshness: TimeInterval = 10 * 60

    init(defaults: UserDefaults = .standard, clock: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.clock = clock
        pendingLink = storedLink()
    }

    func receive(_ userInfo: [AnyHashable: Any]) {
        guard let link = PushNotificationLink.link(from: userInfo) else { return }
        store(link)
    }

    func drain() -> DeepLink? {
        guard let link = pendingLink else { return nil }
        pendingLink = nil
        clearStorage()
        return link
    }

    private func store(_ link: DeepLink) {
        defaults.set(link.urlString, forKey: Self.storageKey)
        defaults.set(clock().timeIntervalSince1970, forKey: Self.receivedAtKey)
        pendingLink = link
    }

    private func storedLink() -> DeepLink? {
        guard let urlString = defaults.string(forKey: Self.storageKey) else { return nil }

        let receivedAt = Date(timeIntervalSince1970: defaults.double(forKey: Self.receivedAtKey))
        guard clock().timeIntervalSince(receivedAt) < Self.freshness else {
            clearStorage()
            return nil
        }

        return DeepLink(urlString: urlString)
    }

    private func clearStorage() {
        defaults.removeObject(forKey: Self.storageKey)
        defaults.removeObject(forKey: Self.receivedAtKey)
    }
}
