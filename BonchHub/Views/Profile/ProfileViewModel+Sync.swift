import SwiftUI

extension ProfileViewModel {
    var lastProfileSyncTime: Double {
        get { UserDefaults.standard.double(forKey: "lastProfileSyncTime") }
        set { UserDefaults.standard.set(newValue, forKey: "lastProfileSyncTime") }
    }
    
    func checkAndSyncIfNeeded() {
        let currentTime = Date().timeIntervalSince1970
        let timeDiff = currentTime - lastProfileSyncTime
        
        if timeDiff > 300 {
            Task {
                await syncUserDataFromServer(uid: lastUserId)
                await syncNotificationSettingsFromServer(uid: lastUserId)
                await NotificationPreferencesStore.shared.reload()
            }
        } else {
            Task {
                await syncNotificationSettingsFromServer(uid: lastUserId)
                await NotificationPreferencesStore.shared.reload()
            }
        }
    }
    
    func refreshData() async {
        if isLoggedIn && !lastUserId.isEmpty {
            async let delay: Void? = try? await Task.sleep(nanoseconds: 1_000_000_000)
            async let fetching: () = await syncUserDataFromServer(uid: lastUserId)
            async let syncingSettings: () = await syncNotificationSettingsFromServer(uid: lastUserId)
            async let syncingPreferences: () = await NotificationPreferencesStore.shared.reload()
            async let checkingSuggestions: () = await MySuggestionsStore.shared.reload()
            async let syncingAcademicInfo: () = await AcademicInfoStore.shared.reload()

            if isUniversityAccountLinked {
                await syncAutomarkStatus(uid: lastUserId)
                await verifySutSession(uid: lastUserId)
            }

            _ = await (delay, fetching, syncingSettings, syncingPreferences, checkingSuggestions, syncingAcademicInfo)
        }
    }
    
    func syncUserDataFromServer(uid: String) async {
        do {
            let _ = ScheduleService()
            let userResponse = try await userService.fetchCurrentUserInfo()
            guard isLoggedIn, lastUserId == uid else { return }
            let resolvedUserId = userResponse.userId
            if self.lastUserId != resolvedUserId {
                self.lastUserId = resolvedUserId
            }
            if self.userId != resolvedUserId {
                self.userId = resolvedUserId
            }
            
            if self.email.isEmpty { self.email = userResponse.email ?? "" }
            if self.firstName.isEmpty { self.firstName = userResponse.firstName ?? "" }
            if self.lastName.isEmpty { self.lastName = userResponse.lastName ?? "" }
            
            saveToKeychain(uid: resolvedUserId, email: userResponse.email ?? "", first: userResponse.firstName ?? "", last: userResponse.lastName ?? "")
            
            self.lastProfileSyncTime = Date().timeIntervalSince1970
            
            if let localToken = UserDefaults.standard.string(forKey: "deviceToken") {
                try? await userService.saveDeviceToken(token: localToken)
                UserDefaults.standard.set(localToken, forKey: "cachedDeviceToken")
            }
            
            if let serverShowInLeaderboards = userResponse.show_in_leaderboards {
                self.isShowInLeaderboardsEnabled = serverShowInLeaderboards
            }

            if let serverShowOnlineStatus = userResponse.show_online_status {
                self.isShowOnlineStatusEnabled = serverShowOnlineStatus
            }

        } catch let error as APIClientError where error.statusCode == 401 {
            logOut()
        } catch {
            print(error)
        }
    }
    
    func syncLocalNotificationSettingsToServer(uid: String) async {
        do {
            try await userService.updateNotificationSettings(
                userId: uid,
                allNotifications: isNotificationsOn,
                autoMark: isAutoAttendanceNotificationsOn,
                newMessage: isNewMessagesNotificationsOn,
                messengerMessage: isMessengerMessagesNotificationsOn,
                classStart: isClassStartNotificationsOn,
                scheduleChange: isScheduleChangesNotificationsOn
            )
        } catch {
            print(error)
        }
    }

    func syncNotificationSettingsFromServer(uid: String) async {
        do {
            guard let settings = try await userService.fetchNotificationSettings(userId: uid) else {
                return
            }
            applyNotificationSettings(settings)
        } catch let error as APIClientError where error.statusCode == 401 {
            logOut()
        } catch {
            print(error)
        }
    }
    
    func restoreFromKeychain(uid: String) {
        self.userId = uid
        self.email = KeychainHelper.standard.read(service: "email", account: uid) ?? ""
        self.firstName = KeychainHelper.standard.read(service: "first", account: uid) ?? ""
        self.lastName = KeychainHelper.standard.read(service: "last", account: uid) ?? ""
    }
    
    func saveToKeychain(uid: String, email: String, first: String, last: String) {
        if !email.isEmpty { KeychainHelper.standard.save(email, service: "email", account: uid) }
        if !first.isEmpty { KeychainHelper.standard.save(first, service: "first", account: uid) }
        if !last.isEmpty { KeychainHelper.standard.save(last, service: "last", account: uid) }
    }
}
