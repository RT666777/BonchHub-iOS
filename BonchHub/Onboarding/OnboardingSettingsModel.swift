import Foundation
import Observation

@MainActor
@Observable
final class OnboardingSettingsModel {
    enum Phase: Equatable {
        case editing
        case saving
        case failed(String)
    }

    let offersPublicProfile: Bool
    let offersFeedTab: Bool

    var opensProfile = true {
        didSet { noteEdit() }
    }

    var addsFeedTab = true {
        didSet { noteEdit() }
    }

    private(set) var phase: Phase = .editing

    @ObservationIgnored let profile: ProfileViewModel

    private init(profile: ProfileViewModel, offersPublicProfile: Bool, offersFeedTab: Bool) {
        self.profile = profile
        self.offersPublicProfile = offersPublicProfile
        self.offersFeedTab = offersFeedTab
    }

    static func make(for profile: ProfileViewModel, offersEverything: Bool = false) -> OnboardingSettingsModel? {
        guard profile.isLoggedIn, !profile.lastUserId.isEmpty else { return nil }
        let model = OnboardingSettingsModel(
            profile: profile,
            offersPublicProfile: offersEverything || !profile.isPublicProfile,
            offersFeedTab: offersEverything || !FeedTabBarSetting.isEnabled
        )
        guard model.offersPublicProfile || model.offersFeedTab else { return nil }
        return model
    }

    var showsPublicProfile: Bool {
        offersPublicProfile ? opensProfile : profile.isPublicProfile
    }

    var showsFeedTab: Bool {
        offersFeedTab ? addsFeedTab : FeedTabBarSetting.isEnabled
    }

    var hasChanges: Bool {
        (offersPublicProfile && opensProfile) || (offersFeedTab && addsFeedTab)
    }

    func save() async -> Bool {
        guard phase != .saving else { return false }
        phase = .saving

        if offersFeedTab, addsFeedTab {
            FeedTabBarSetting.set(true)
        }

        if offersPublicProfile, opensProfile, !profile.isPublicProfile {
            do {
                try await profile.setPublicProfile(true)
            } catch where error.isShownAsRateLimitAlert {
                phase = .editing
                return false
            } catch {
                phase = .failed(
                    (error as? LocalizedError)?.errorDescription
                        ?? "Не удалось открыть профиль. Проверьте соединение."
                )
                return false
            }
        }

        phase = .editing
        return true
    }

    private func noteEdit() {
        if case .failed = phase { phase = .editing }
    }
}
