import Foundation
import Combine

enum PublicProfileState {
    case idle
    case loading
    case success(PublicUserResponse)
    case unavailable
    case error(String)
}

@MainActor
final class PublicProfileViewModel: ObservableObject {
    @Published private(set) var state: PublicProfileState = .idle
    
    private let userId: String
    private let accessContext: PublicProfileAccessContext
    
    init(
        userId: String,
        initialProfile: PublicUserResponse? = nil,
        accessContext: PublicProfileAccessContext = .publicLookup
    ) {
        self.userId = userId
        self.accessContext = accessContext
        if let initialProfile {
            state = .success(initialProfile)
        }
    }
    
    func loadProfile() async {
        let currentProfile = currentSuccessfulProfile

        if let cachedProfile = await PublicProfileCache.shared.get(userId) {
            state = .success(cachedProfile)
            Task {
                await refreshProfileInBackground()
            }
            return
        } else if currentProfile == nil {
            state = .loading
        }

        await refreshProfileInBackground()
    }
    
    func formattedName(for user: PublicUserResponse) -> String {
        user.displayName
    }
    
    func userStatus(for user: PublicUserResponse) -> String? {
        user.nonEmptyStatus
    }
    
    func initials(for user: PublicUserResponse) -> String {
        let first = user.firstName.prefix(1)
        let last = user.lastName.prefix(1)
        return "\(first)\(last)".uppercased()
    }
    
    func emojiUrl(for user: PublicUserResponse) -> String? {
        user.emojiUrl
    }

    private var currentSuccessfulProfile: PublicUserResponse? {
        guard case .success(let profile) = state else { return nil }
        return profile
    }

    private func refreshProfileInBackground() async {
        do {
            let user = try await PublicProfileCache.shared.refresh(
                userId,
                accessContext: accessContext
            )
            state = .success(user)
        } catch {
            print("Profile load error: \(error)")
            if Self.isProfileUnavailable(error) {
                await PublicProfileCache.shared.remove(userId)
                state = .unavailable
                return
            }

            if currentSuccessfulProfile == nil {
                state = .error("Не удалось загрузить профиль: \(error.localizedDescription)")
            }
        }
    }

    private static func isProfileUnavailable(_ error: Error) -> Bool {
        guard let apiError = error as? APIClientError else {
            return false
        }

        switch apiError.statusCode {
        case 403, 404:
            return true
        default:
            return false
        }
    }
}
