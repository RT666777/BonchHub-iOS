import Foundation

nonisolated enum WhatsNewStore {
    private static let seenReleaseDefaultsKey = "whatsNewSeenRelease"

    static func shouldPresent(_ page: WhatsNewPage, defaults: UserDefaults = .standard) -> Bool {
        return defaults.string(forKey: seenReleaseDefaultsKey) != page.releaseKey
    }

    static func markPresented(_ page: WhatsNewPage, defaults: UserDefaults = .standard) {
        defaults.set(page.releaseKey, forKey: seenReleaseDefaultsKey)
    }

}
