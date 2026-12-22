import Foundation

extension Notification.Name {
    static let demoModeDidChange = Notification.Name("demoModeDidChange")
}

enum DemoModeStore {
    nonisolated private enum Keys {
        static let isEnabled = "isDemoModeEnabled"
        static let linkedUserId = "demoModeLinkedUserId"
        static let savedSelectedGroupId = "demoModeSavedSelectedGroupId"
        static let savedSelectedGroupName = "demoModeSavedSelectedGroupName"
        static let savedRecentGroups = "demoModeSavedRecentGroups"
        static let savedFavoriteGroups = "demoModeSavedFavoriteGroups"
        static let savedComparedGroups = "demoModeSavedComparedGroups"
        static let savedHadAuthenticatedSession = "demoModeSavedHadAuthenticatedSession"
        static let savedAuthenticatedUserId = "demoModeSavedAuthenticatedUserId"
        static let profile = "demoModeProfile"
    }

    static let readAnnouncementIdsKey = "demoReadAnnouncementIds"

    private enum KeychainKeys {
        static let savedAccessTokenService = "demoModeSavedAccessToken"
        static let savedAccessTokenAccount = "current"
        static let savedRefreshTokenService = "demoModeSavedRefreshToken"
        static let savedRefreshTokenAccount = "current"
    }

    static let reviewUserId = "demo-review-user"
    static let reviewAccessToken = "demo-review-token"
    
    nonisolated static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: Keys.isEnabled)
    }

    nonisolated static var cacheNamespace: String {
        isEnabled ? "demo" : "live"
    }

    static func activateReviewAccount() {
        activate(for: reviewUserId)
    }
    
    static func activate(for userId: String) {
        let defaults = UserDefaults.standard
        
        if !isEnabled {
            backupCurrentScheduleState(defaults: defaults)
            backupCurrentAuthState(defaults: defaults)
        }

        clearLocalDemoState(defaults: defaults)

        APIClient.shared.applyAuthSession(
            AuthSessionResponse(
                access_token: reviewAccessToken,
                token_type: "bearer",
                user_id: userId
            )
        )
        APIClient.shared.clearRefreshToken()
        
        defaults.set(true, forKey: Keys.isEnabled)
        defaults.set(userId, forKey: Keys.linkedUserId)
        defaults.set(true, forKey: "isLoggedIn")
        defaults.set(userId, forKey: "lastUserId")
        defaults.set(true, forKey: "isUniversityAccountLinked")
        defaults.set(true, forKey: "isPublicProfile")
        defaults.set(true, forKey: "isShowInLeaderboardsEnabled")
        defaults.set(true, forKey: "isNotificationsOn")
        defaults.set(true, forKey: "isAutoAttendanceNotificationsOn")
        defaults.set(true, forKey: "isNewMessagesNotificationsOn")
        defaults.set(true, forKey: "isMessengerMessagesNotificationsOn")
        defaults.set(true, forKey: "isClassStartNotificationsOn")
        defaults.set(true, forKey: "isScheduleChangesNotificationsOn")
        defaults.set(DemoDataFactory.course, forKey: "userCourse")
        defaults.set(DemoDataFactory.semester, forKey: "userSemester")
        defaults.set(DemoDataFactory.subjects, forKey: "availableSubjects")
        defaults.set(DemoDataFactory.selectedSubjects, forKey: "selectedSubjects")

        if let encodedSubjectTypes = try? JSONEncoder().encode(DemoDataFactory.subjectTypes) {
            defaults.set(encodedSubjectTypes, forKey: "availableSubjectTypes")
        }

        saveProfile(DemoDataFactory.reviewUserProfile(userId: userId))
        
        let group = DemoDataFactory.defaultGroup
        defaults.set(group.group_id, forKey: "selectedGroupId")
        defaults.set(group.group_name, forKey: "selectedGroupName")
        
        if let encoded = try? JSONEncoder().encode(DemoDataFactory.recentGroups) {
            defaults.set(encoded, forKey: "recentGroups")
        }
        defaults.removeObject(forKey: "favoriteGroups")
        defaults.removeObject(forKey: ScheduleComparisonStore.storageKey)

        SharedScheduleManager().saveGroup(group)
        NotificationCenter.default.post(name: .demoModeDidChange, object: nil)
    }
    
    static func deactivate(restoreAuthSession: Bool = true) {
        guard isEnabled else { return }
        
        let defaults = UserDefaults.standard
        restorePreviousScheduleState(defaults: defaults)
        defaults.set(false, forKey: Keys.isEnabled)
        defaults.removeObject(forKey: Keys.linkedUserId)

        if restoreAuthSession {
            restorePreviousAuthState(defaults: defaults)
        } else {
            APIClient.shared.clearAuthSession()
            defaults.set(false, forKey: "isLoggedIn")
            defaults.removeObject(forKey: "lastUserId")
            clearAuthBackup(defaults: defaults)
        }

        clearLocalDemoState(defaults: defaults)

        NotificationCenter.default.post(name: .demoModeDidChange, object: nil)
    }

    static func profile() -> UserResponse? {
        guard let data = UserDefaults.standard.data(forKey: Keys.profile),
              let profile = try? JSONDecoder().decode(UserResponse.self, from: data) else {
            return nil
        }

        var resolved = profile
        resolved.avatar_url = DemoAvatarStore.currentURL?.absoluteString
        return resolved
    }

    static func saveProfile(_ profile: UserResponse) {
        guard let data = try? JSONEncoder().encode(profile) else { return }
        UserDefaults.standard.set(data, forKey: Keys.profile)
    }

    private static func clearLocalDemoState(defaults: UserDefaults) {
        defaults.removeObject(forKey: Keys.profile)
        defaults.removeObject(forKey: readAnnouncementIdsKey)
        DemoModerationStore.clear()
        DemoAvatarStore.clear()
    }

    private static func backupCurrentScheduleState(defaults: UserDefaults) {
        if let selectedGroupId = defaults.string(forKey: "selectedGroupId") {
            defaults.set(selectedGroupId, forKey: Keys.savedSelectedGroupId)
        } else {
            defaults.removeObject(forKey: Keys.savedSelectedGroupId)
        }
        
        if let selectedGroupName = defaults.string(forKey: "selectedGroupName") {
            defaults.set(selectedGroupName, forKey: Keys.savedSelectedGroupName)
        } else {
            defaults.removeObject(forKey: Keys.savedSelectedGroupName)
        }
        
        if let recentGroups = defaults.data(forKey: "recentGroups") {
            defaults.set(recentGroups, forKey: Keys.savedRecentGroups)
        } else {
            defaults.removeObject(forKey: Keys.savedRecentGroups)
        }

        if let favoriteGroups = defaults.data(forKey: "favoriteGroups") {
            defaults.set(favoriteGroups, forKey: Keys.savedFavoriteGroups)
        } else {
            defaults.removeObject(forKey: Keys.savedFavoriteGroups)
        }

        if let comparedGroups = defaults.data(forKey: ScheduleComparisonStore.storageKey) {
            defaults.set(comparedGroups, forKey: Keys.savedComparedGroups)
        } else {
            defaults.removeObject(forKey: Keys.savedComparedGroups)
        }
    }

    private static func backupCurrentAuthState(defaults: UserDefaults) {
        defaults.set(APIClient.shared.hasAuthenticatedSession, forKey: Keys.savedHadAuthenticatedSession)

        if let userId = APIClient.shared.authenticatedUserId, !userId.isEmpty {
            defaults.set(userId, forKey: Keys.savedAuthenticatedUserId)
        } else {
            defaults.removeObject(forKey: Keys.savedAuthenticatedUserId)
        }

        if let accessToken = APIClient.shared.accessToken, !accessToken.isEmpty {
            KeychainHelper.standard.save(
                accessToken,
                service: KeychainKeys.savedAccessTokenService,
                account: KeychainKeys.savedAccessTokenAccount
            )
        } else {
            KeychainHelper.standard.delete(
                service: KeychainKeys.savedAccessTokenService,
                account: KeychainKeys.savedAccessTokenAccount
            )
        }

        if let refreshToken = APIClient.shared.refreshToken, !refreshToken.isEmpty {
            KeychainHelper.standard.save(
                refreshToken,
                service: KeychainKeys.savedRefreshTokenService,
                account: KeychainKeys.savedRefreshTokenAccount
            )
        } else {
            KeychainHelper.standard.delete(
                service: KeychainKeys.savedRefreshTokenService,
                account: KeychainKeys.savedRefreshTokenAccount
            )
        }
    }

    private static func restorePreviousAuthState(defaults: UserDefaults) {
        let hadAuthenticatedSession = defaults.bool(forKey: Keys.savedHadAuthenticatedSession)
        let savedUserId = defaults.string(forKey: Keys.savedAuthenticatedUserId)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let savedAccessToken = KeychainHelper.standard.read(
            service: KeychainKeys.savedAccessTokenService,
            account: KeychainKeys.savedAccessTokenAccount
        )?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let savedRefreshToken = KeychainHelper.standard.read(
            service: KeychainKeys.savedRefreshTokenService,
            account: KeychainKeys.savedRefreshTokenAccount
        )?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if hadAuthenticatedSession,
           let savedUserId, !savedUserId.isEmpty,
           let savedAccessToken, !savedAccessToken.isEmpty {
            APIClient.shared.applyAuthSession(
                AuthSessionResponse(
                    access_token: savedAccessToken,
                    token_type: "bearer",
                    user_id: savedUserId,
                    refresh_token: savedRefreshToken
                )
            )
            UserDefaults.standard.set(true, forKey: "isLoggedIn")
            UserDefaults.standard.set(savedUserId, forKey: "lastUserId")
        } else {
            APIClient.shared.clearAuthSession()
            UserDefaults.standard.set(false, forKey: "isLoggedIn")
            UserDefaults.standard.removeObject(forKey: "lastUserId")
        }

        clearAuthBackup(defaults: defaults)
    }

    private static func clearAuthBackup(defaults: UserDefaults) {
        defaults.removeObject(forKey: Keys.savedHadAuthenticatedSession)
        defaults.removeObject(forKey: Keys.savedAuthenticatedUserId)
        KeychainHelper.standard.delete(
            service: KeychainKeys.savedAccessTokenService,
            account: KeychainKeys.savedAccessTokenAccount
        )
        KeychainHelper.standard.delete(
            service: KeychainKeys.savedRefreshTokenService,
            account: KeychainKeys.savedRefreshTokenAccount
        )
    }
    
    private static func restorePreviousScheduleState(defaults: UserDefaults) {
        let manager = SharedScheduleManager()
        
        if let savedGroupId = defaults.string(forKey: Keys.savedSelectedGroupId),
           let savedGroupName = defaults.string(forKey: Keys.savedSelectedGroupName) {
            defaults.set(savedGroupId, forKey: "selectedGroupId")
            defaults.set(savedGroupName, forKey: "selectedGroupName")
            manager.saveGroup(GroupResponse(group_name: savedGroupName, group_id: savedGroupId))
        } else {
            defaults.removeObject(forKey: "selectedGroupId")
            defaults.removeObject(forKey: "selectedGroupName")
            manager.clearGroup()
        }
        
        if let savedRecentGroups = defaults.data(forKey: Keys.savedRecentGroups) {
            defaults.set(savedRecentGroups, forKey: "recentGroups")
        } else {
            defaults.removeObject(forKey: "recentGroups")
        }

        if let savedFavoriteGroups = defaults.data(forKey: Keys.savedFavoriteGroups) {
            defaults.set(savedFavoriteGroups, forKey: "favoriteGroups")
        } else {
            defaults.removeObject(forKey: "favoriteGroups")
        }

        if let savedComparedGroups = defaults.data(forKey: Keys.savedComparedGroups) {
            defaults.set(savedComparedGroups, forKey: ScheduleComparisonStore.storageKey)
        } else {
            defaults.removeObject(forKey: ScheduleComparisonStore.storageKey)
        }

        defaults.removeObject(forKey: Keys.savedSelectedGroupId)
        defaults.removeObject(forKey: Keys.savedSelectedGroupName)
        defaults.removeObject(forKey: Keys.savedRecentGroups)
        defaults.removeObject(forKey: Keys.savedFavoriteGroups)
        defaults.removeObject(forKey: Keys.savedComparedGroups)
    }
}
