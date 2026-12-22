import Foundation

nonisolated enum OnboardingStore {
    private static let seenReleaseDefaultsKey = "onboardingSeenRelease"

    static func shouldPresent(_ release: OnboardingRelease, defaults: UserDefaults = .standard) -> Bool {
        guard !release.pages.isEmpty else { return false }
        return defaults.string(forKey: seenReleaseDefaultsKey) != release.releaseKey
    }

    static func markCompleted(_ release: OnboardingRelease, defaults: UserDefaults = .standard) {
        defaults.set(release.releaseKey, forKey: seenReleaseDefaultsKey)
    }

}
