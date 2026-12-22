import Foundation

enum PublicProfileAccessContext {
    case publicLookup
    case existingDirectChat

    var requiresAuthenticatedSession: Bool {
        switch self {
        case .publicLookup:
            return false
        case .existingDirectChat:
            return true
        }
    }
}

final class ProfileService {
    private let client = APIClient.shared

    func fetchProfile() async throws -> UserResponse {
        if DemoModeStore.isEnabled {
            return DemoModeStore.profile() ?? DemoDataFactory.reviewUserProfile
        }

        let response: UserResponse = try await client.performRequest(endpoint: "auth/me", method: "GET", body: nil as EmptyBody?)
        return response
    }

    func updateProfile(
        userId: String,
        email: String?,
        firstName: String,
        lastName: String,
        description: String?,
        status: String?,
        currentProfile: UserResponse? = nil
    ) async throws -> UserResponse {
        if DemoModeStore.isEnabled {
            let existing = DemoModeStore.profile() ?? currentProfile ?? DemoDataFactory.reviewUserProfile
            let updated = UserResponse(
                userId: existing.userId,
                email: email,
                firstName: firstName,
                lastName: lastName,
                description: description,
                status: status,
                emoji_id: existing.emoji_id,
                device_token: existing.device_token,
                platform: existing.platform,
                is_public: existing.is_public,
                avatar_url: existing.avatar_url,
                roles: existing.roles,
                can_suggest_photos: existing.can_suggest_photos,
                show_in_leaderboards: existing.show_in_leaderboards,
                badges: existing.badges
            )
            DemoModeStore.saveProfile(updated)
            return updated
        }

        let request = UpdateUserProfileRequest(
            userId: userId,
            email: email,
            firstName: firstName,
            lastName: lastName,
            description: description,
            status: status,
            emojiId: currentProfile?.emoji_id
        )

        return try await client.performRequest(endpoint: "update_profile", body: request)
    }

    func uploadAvatar(userId: String? = nil, imageData: Data) async throws {
        try client.validateUploadSize(imageData, limitBytes: UploadLimits.avatarBytes, what: "Изображение")
        guard imageData.looksLikeSupportedImage else {
            throw APIClientError.unsupported("Поддерживаются только изображения (PNG, JPEG, HEIC, WebP, GIF).")
        }

        if DemoModeStore.isEnabled {
            try DemoAvatarStore.save(imageData)
            return
        }

        _ = try await client.performMultipartUpload(endpoint: "upload_avatar", userId: userId, fileData: imageData)
    }

    func deleteAvatar(userId: String? = nil) async throws {
        if DemoModeStore.isEnabled {
            DemoAvatarStore.clear()
            return
        }

        let request = DeleteAvatarRequest(user_id: userId)
        try await client.performRequestWithoutResponse(endpoint: "delete_avatar", body: request)
    }

    func fetchPublicProfile(
        userId: String,
        accessContext: PublicProfileAccessContext = .publicLookup
    ) async throws -> PublicUserResponse {
        if DemoModeStore.isEnabled {
            if let user = DemoDataFactory.publicUsers.first(where: { $0.userId == userId }) {
                return user
            }
            return PublicUserResponse(
                userId: userId,
                firstName: "Демо",
                lastName: "Пользователь",
                description: "Тестовый публичный профиль.",
                status: nil,
                email: nil,
                avatar_url: nil,
                emoji_id: nil,
                roles: []
            )
        }

        let request = GetUserRequest(userId: userId)
        return try await client.performRequest(
            endpoint: "get_public_user",
            body: request,
            requiresAuthenticatedSession: accessContext.requiresAuthenticatedSession
        )
    }

    func fetchPublicUsers(
        page: Int = 1,
        pageSize: Int = 30,
        query: String? = nil
    ) async throws -> PublicUsersListResponse {
        if DemoModeStore.isEnabled {
            let allItems = DemoDataFactory.publicUsers
            let filteredItems: [PublicUserResponse]
            if let query, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                filteredItems = allItems.filter { $0.directorySearchMatch(query) != nil }
            } else {
                filteredItems = allItems
            }

            let startIndex = max(page - 1, 0) * pageSize
            let pageItems = startIndex < filteredItems.count
                ? Array(filteredItems.dropFirst(startIndex).prefix(pageSize))
                : []
            return PublicUsersListResponse(
                items: pageItems,
                page: page,
                page_size: pageSize,
                total: filteredItems.count,
                has_more: startIndex + pageItems.count < filteredItems.count
            )
        }

        let request = GetPublicUsersRequest(
            page: page,
            page_size: pageSize,
            query: query
        )
        return try await client.performRequest(endpoint: "get_public_users", body: request)
    }

    @discardableResult
    func setPublicStatus(userId: String? = nil, isPublic: Bool) async throws -> String? {
        if DemoModeStore.isEnabled {
            var profile = DemoModeStore.profile() ?? DemoDataFactory.reviewUserProfile
            let released = isPublic ? nil : profile.username
            profile.is_public = isPublic
            if !isPublic { profile.username = nil }
            DemoModeStore.saveProfile(profile)
            return released
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let request = UpdatePublicStatusRequest(user_id: resolvedUserId, is_public: isPublic)
        let response: UpdatePublicStatusResponse = try await client.performRequest(
            endpoint: "update_public_status",
            body: request
        )
        return response.released_username?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfBlankUsername
    }
}

private extension String {
    var nilIfBlankUsername: String? { isEmpty ? nil : self }
}
