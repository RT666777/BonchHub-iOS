import SwiftUI

extension ProfileViewModel {
    func logOut() {
        AccountPreferencesStore.shared.deactivate()
        if DemoModeStore.isEnabled {
            DemoModeStore.deactivate(restoreAuthSession: false)
        }

        isSigningOut = true
        Task {
            await userService.logout()
            isSigningOut = false
        }
        
        MySuggestionsStore.shared.reset()
        AcademicInfoStore.shared.reset()
        NotificationFeedStore.shared.reset()
        NotificationPreferencesStore.shared.reset()
        DatingStore.shared.reset()
        SearchHistoryStore.shared.reset()
        ImageCacheService.shared.clearPrivateMedia()

        isLoggedIn = false
        userId = ""
        email = ""
        firstName = ""
        lastName = ""
        description = ""
        status = ""
        statusEmoji = nil
        emojiId = nil
        roles = []
        avatarUrl = nil
        course = nil
        semester = nil
        profileUpdateError = nil
        isDemoMode = false
        isUniversityAccountLinked = false
        isAutoAttendanceOn = false
        isSutSessionValid = true
        availableSubjects = []
        availableSubjectTypes = [:]
        selectedSubjects = []
        selectedSubjectTypes = []
        lastUserId = ""
    }
    
    func deleteAccount() async {
        guard !userId.isEmpty else { return }
        let draftKey = suggestionDraftKey
        
        isDeleting = true
        
        do {
            let _ = ScheduleService()
            let manualCleanupRequired = try await userService.deleteAccount(userId: userId)
            AccountPreferencesStore.shared.forgetCurrentAccount()
            if let draftKey {
                UserDefaults.standard.removeObject(forKey: draftKey)
            }
            TextDrafts.removeAll(forUserId: userId)
            
            KeychainHelper.standard.delete(service: "email", account: userId)
            KeychainHelper.standard.delete(service: "first", account: userId)
            KeychainHelper.standard.delete(service: "last", account: userId)
            
            URLCache.shared.removeAllCachedResponses()
            
            UserDefaults.standard.removeObject(forKey: "lastProfileSyncTime")
            UserDefaults.standard.removeObject(forKey: "isNotificationsOn")
            UserDefaults.standard.removeObject(forKey: "isAutoAttendanceNotificationsOn")
            UserDefaults.standard.removeObject(forKey: "isNewMessagesNotificationsOn")
            UserDefaults.standard.removeObject(forKey: "isMessengerMessagesNotificationsOn")
            UserDefaults.standard.removeObject(forKey: "isClassStartNotificationsOn")
            UserDefaults.standard.removeObject(forKey: "isScheduleChangesNotificationsOn")
            
            lastUserId = ""
            
            if manualCleanupRequired {
                self.showManualAppleRevokeAlert = true
            } else {
                logOut()
            }
            
        } catch {
            self.deleteError = error.localizedDescription
            self.showDeleteErrorAlert = true
        }
        
        isDeleting = false
    }
}
