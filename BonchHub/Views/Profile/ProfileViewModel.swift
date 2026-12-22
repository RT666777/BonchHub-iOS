import SwiftUI
import Combine
import UserNotifications
import PhotosUI

@MainActor
final class ProfileViewModel: ObservableObject {
    private var isApplyingServerNotificationSettings = false

    @Published var isNotificationsOn: Bool {
        didSet {
            persist("isNotificationsOn", value: isNotificationsOn)
            LessonReminderScheduler.shared.scheduleUpdate()
            guard !isApplyingServerNotificationSettings else { return }
            updateNotificationPreferences()
        }
    }
    
    @Published private(set) var isPublicProfile: Bool {
        didSet { persist("isPublicProfile", value: isPublicProfile) }
    }

    @Published private(set) var isUpdatingPublicProfile = false

    @Published var isAutoAttendanceNotificationsOn: Bool {
        didSet {
            persist("isAutoAttendanceNotificationsOn", value: isAutoAttendanceNotificationsOn)
            guard !isApplyingServerNotificationSettings else { return }
            updateNotificationPreferences(autoMark: isAutoAttendanceNotificationsOn)
        }
    }

    @Published var isNewMessagesNotificationsOn: Bool {
        didSet {
            persist("isNewMessagesNotificationsOn", value: isNewMessagesNotificationsOn)
            guard !isApplyingServerNotificationSettings else { return }
            updateNotificationPreferences(newMessage: isNewMessagesNotificationsOn)
        }
    }

    @Published var isMessengerMessagesNotificationsOn: Bool {
        didSet {
            persist("isMessengerMessagesNotificationsOn", value: isMessengerMessagesNotificationsOn)
            guard !isApplyingServerNotificationSettings else { return }
            updateNotificationPreferences(messengerMessage: isMessengerMessagesNotificationsOn)
        }
    }

    @Published var isClassStartNotificationsOn: Bool {
        didSet {
            persist("isClassStartNotificationsOn", value: isClassStartNotificationsOn)
            LessonReminderScheduler.shared.scheduleUpdate()
            guard !isApplyingServerNotificationSettings else { return }
            updateNotificationPreferences(classStart: isClassStartNotificationsOn)
        }
    }

    @Published var isScheduleChangesNotificationsOn: Bool {
        didSet {
            persist("isScheduleChangesNotificationsOn", value: isScheduleChangesNotificationsOn)
            guard !isApplyingServerNotificationSettings else { return }
            updateNotificationPreferences(scheduleChange: isScheduleChangesNotificationsOn)
        }
    }
    
    @Published var isHapticsEnabled: Bool {
        didSet { persist("isHapticsEnabled", value: isHapticsEnabled) }
    }
    
    @Published var isAnimationsEnabled: Bool {
        didSet { persist("isAnimationsEnabled", value: isAnimationsEnabled) }
    }
    
    @Published var isLoggedIn: Bool {
        didSet {
            persist("isLoggedIn", value: isLoggedIn)
            if isLoggedIn {
                fetchUserProfile()
            }
        }
    }
    
    @Published var isShowInLeaderboardsEnabled: Bool {
        didSet {
            persist("isShowInLeaderboardsEnabled", value: isShowInLeaderboardsEnabled)
            updateLeaderboardSettings()
        }
    }

    @Published var isShowOnlineStatusEnabled: Bool {
        didSet {
            persist("isShowOnlineStatusEnabled", value: isShowOnlineStatusEnabled)
            updateOnlineStatusSharing()
        }
    }
    
    @Published var lastUserId: String {
        didSet {
            persist("lastUserId", value: lastUserId)
            if isLoggedIn && !lastUserId.isEmpty {
                fetchUserProfile()
            }
        }
    }

    @Published var isAutoAttendanceOn: Bool {
        didSet { persist("isAutoAttendanceOn", value: isAutoAttendanceOn) }
    }
    
    @Published var isUniversityAccountLinked: Bool {
        didSet {
            persist("isUniversityAccountLinked", value: isUniversityAccountLinked)
            if isUniversityAccountLinked != oldValue {
                Task { await AcademicInfoStore.shared.reload() }
            }
            if isUniversityAccountLinked && !lastUserId.isEmpty {
                Task {
                    await syncAutomarkStatus(uid: lastUserId)
                    await verifySutSession(uid: lastUserId)
                }
            }
        }
    }
    
    @Published var isSutSessionValid: Bool = true
    @Published var isDemoMode: Bool
    @Published var showInvalidSessionAlert: Bool = false
    @Published var showLinkError: Bool = false
    @Published var isLinkingLoading: Bool = false
    @Published var linkErrorMessage: String = "Сначала привяжите аккаунт ВУЗа"
    @Published var unlinkError: String?
    @Published var showLinkAlert: Bool = false
    @Published var showUniversityUnlinkConfirmation: Bool = false
    @Published var showDeleteConfirmation: Bool = false
    @Published var isDeleting: Bool = false
    @Published var deleteError: String? = nil
    @Published var showDeleteErrorAlert: Bool = false
    @Published var showManualAppleRevokeAlert: Bool = false
    @Published var signInError: String?
    @Published var isSigningOut = false
    @Published var isSigningIn: Bool = false
    @Published var profileUpdateError: String? = nil
    @Published var userId: String = ""
    @Published var email: String = ""
    @Published var firstName: String = ""
    @Published var lastName: String = ""
    @Published var description: String = ""
    @Published var username: String? = nil
    @Published var status: String = ""
    @Published var statusEmoji: String?
    @Published var emojiId: String?
    @Published var roles: [UserRole] = []
    @Published var badges: [UserBadge] = []
    
    @Published var availableSubjects: [String] = [] {
        didSet { persist("availableSubjects", value: availableSubjects) }
    }
    @Published var availableSubjectTypes: [String: [String]] = [:] {
        didSet { persistCodable("availableSubjectTypes", value: availableSubjectTypes) }
    }
    @Published var selectedSubjects: Set<String> = [] {
        didSet { persist("selectedSubjects", value: Array(selectedSubjects)) }
    }
    @Published var selectedSubjectTypes: Set<AutomarkSubjectSelection> = [] {
        didSet { persistCodable("selectedSubjectTypes", value: Array(selectedSubjectTypes)) }
    }
    
    @Published var course: Int? {
        didSet {
            if let course = course {
                persist("userCourse", value: course)
            } else {
                UserDefaults.standard.removeObject(forKey: "userCourse")
            }
        }
    }
    
    @Published var semester: Int? {
        didSet {
            if let semester = semester {
                persist("userSemester", value: semester)
            } else {
                UserDefaults.standard.removeObject(forKey: "userSemester")
            }
        }
    }
    
    @Published var isFetchingCourseInfo: Bool = false

    @Published var isUniversityLoginPresented: Bool = false
    @Published var isSystemNotificationsEnabled: Bool = true
    @Published var systemNotificationStatus: UNAuthorizationStatus = .authorized
    @Published var showSystemSettingsAlert: Bool = false
    @Published var isSuggestionSheetPresented: Bool = false
    @Published private(set) var isSendingSuggestion = false
    @Published var isEditProfilePresented: Bool = false
    @Published var currentAppIcon: AppIcon = .primary
    
    @Published var avatarUrl: String?
    @Published var selectedAvatarItem: PhotosPickerItem? {
        didSet {
            if let selectedAvatarItem {
                handleAvatarSelection(item: selectedAvatarItem)
            }
        }
    }
    @Published var isAvatarUploading: Bool = false
    @Published var isAvatarDeleting: Bool = false

    var isAvatarBusy: Bool { isAvatarUploading || isAvatarDeleting }

    private let profileService = ProfileService()
    private let usernameService = UsernameService()
    let userService = UserService()
    let scheduleService = ScheduleService()
    
    private let profileCacheKey = "cachedUserProfileData"
    
    var formattedName: String {
        let name = "\(firstName) \(lastName)".trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Пользователь" : name
    }

    var studentCardID: String? {
        StudentCardID.numericId(from: lastUserId)
    }
    
    var emojiRoleName: String? {
        guard let eid = emojiId, !eid.isEmpty else { return nil }
        return roles.first(where: { $0.emoji == eid })?.name
    }
    
    init() {
        self.isNotificationsOn = UserDefaults.standard.object(forKey: "isNotificationsOn") as? Bool ?? true
        self.isAutoAttendanceNotificationsOn = UserDefaults.standard.object(forKey: "isAutoAttendanceNotificationsOn") as? Bool ?? true
        self.isNewMessagesNotificationsOn = UserDefaults.standard.object(forKey: "isNewMessagesNotificationsOn") as? Bool ?? true
        self.isMessengerMessagesNotificationsOn = UserDefaults.standard.object(forKey: "isMessengerMessagesNotificationsOn") as? Bool ?? true
        self.isClassStartNotificationsOn = UserDefaults.standard.object(forKey: "isClassStartNotificationsOn") as? Bool ?? true
        self.isScheduleChangesNotificationsOn = UserDefaults.standard.object(forKey: "isScheduleChangesNotificationsOn") as? Bool ?? true
        self.isHapticsEnabled = UserDefaults.standard.object(forKey: "isHapticsEnabled") as? Bool ?? true
        self.isAnimationsEnabled = UserDefaults.standard.object(forKey: "isAnimationsEnabled") as? Bool ?? true
        self.isPublicProfile = UserDefaults.standard.bool(forKey: "isPublicProfile")
        let storedSessionUserId = APIClient.shared.authenticatedUserId
        self.isLoggedIn = UserDefaults.standard.bool(forKey: "isLoggedIn") || APIClient.shared.hasAuthenticatedSession
        self.lastUserId = storedSessionUserId ?? UserDefaults.standard.string(forKey: "lastUserId") ?? ""
        self.isAutoAttendanceOn = UserDefaults.standard.bool(forKey: "isAutoAttendanceOn")
        self.isUniversityAccountLinked = UserDefaults.standard.bool(forKey: "isUniversityAccountLinked")
        self.isDemoMode = DemoModeStore.isEnabled
        self.course = UserDefaults.standard.object(forKey: "userCourse") as? Int
        self.semester = UserDefaults.standard.object(forKey: "userSemester") as? Int
        self.availableSubjects = UserDefaults.standard.stringArray(forKey: "availableSubjects") ?? []
        self.availableSubjectTypes = Self.loadCodable("availableSubjectTypes", fallback: [:])
        self.selectedSubjectTypes = Set(Self.loadCodable("selectedSubjectTypes", fallback: [AutomarkSubjectSelection]()))
        self.isShowInLeaderboardsEnabled = UserDefaults.standard.object(forKey: "isShowInLeaderboardsEnabled") as? Bool ?? true
        self.isShowOnlineStatusEnabled = UserDefaults.standard.object(forKey: "isShowOnlineStatusEnabled") as? Bool ?? true
        if let savedSelectedSubjects = UserDefaults.standard.stringArray(forKey: "selectedSubjects") {
            self.selectedSubjects = Set(savedSelectedSubjects)
        }
        
        if self.isDemoMode && (!self.isLoggedIn || self.lastUserId.isEmpty) {
            DemoModeStore.deactivate()
            self.isDemoMode = false
        }
        
        checkCurrentIcon()
        
        if isLoggedIn && !lastUserId.isEmpty {
            restoreFromKeychain(uid: lastUserId)
            loadCachedProfile()
            checkAndSyncIfNeeded()
            fetchUserProfile()
            
            Task {
                if isUniversityAccountLinked {
                    await syncAutomarkStatus(uid: lastUserId)
                    await verifySutSession(uid: lastUserId)
                }
            }
        }
        
        checkSystemNotificationPermissions()
    }
    
    func checkCurrentIcon() {
        let name = UIApplication.shared.alternateIconName
        currentAppIcon = AppIcon.allCases.first(where: { $0.iconName == name }) ?? .primary
    }
    
    func updateAppIcon(_ icon: AppIcon) {
        guard UIApplication.shared.supportsAlternateIcons else { return }
        
        UIApplication.shared.setAlternateIconName(icon.iconName) { [weak self] error in
            if let error = error {
                print(error.localizedDescription)
            } else {
                Task { @MainActor [weak self] in
                    self?.currentAppIcon = icon
                }
            }
        }
    }
    
    func fetchUserProfile() {
        let requestedID = lastUserId
        guard !requestedID.isEmpty else { return }
        Task {
            do {
                let user = try await profileService.fetchProfile()
                guard isLoggedIn, lastUserId == requestedID else { return }
                if user.userId != self.lastUserId {
                    self.lastUserId = user.userId
                }
                if user.userId != self.userId {
                    self.userId = user.userId
                }
                updateLocalState(with: user)
                cacheProfile(user)
            } catch let error as APIClientError where error.statusCode == 401 {
                if isLoggedIn, lastUserId == requestedID { logOut() }
            } catch {
                print("Profile fetch error: \(error)")
            }
        }
    }
    
    func updateProfileInfo(firstName: String, lastName: String, description: String, status: String) async -> Bool {
        guard !lastUserId.isEmpty else { return false }
        profileUpdateError = nil
        do {
            let currentProfile = UserResponse(
                userId: lastUserId,
                email: email.nilIfEmpty,
                firstName: self.firstName,
                lastName: self.lastName,
                description: self.description,
                status: self.status,
                emoji_id: emojiId,
                device_token: nil,
                platform: nil,
                is_public: isPublicProfile,
                avatar_url: avatarUrl,
                roles: roles,
                can_suggest_photos: nil,
                show_in_leaderboards: isShowInLeaderboardsEnabled,
                badges: badges
            )
            let updatedProfile = try await profileService.updateProfile(
                userId: lastUserId,
                email: email.nilIfEmpty,
                firstName: firstName,
                lastName: lastName,
                description: description,
                status: status,
                currentProfile: currentProfile
            )
            if updatedProfile.userId != self.lastUserId {
                self.lastUserId = updatedProfile.userId
            }
            if updatedProfile.userId != self.userId {
                self.userId = updatedProfile.userId
            }
            updateLocalState(with: updatedProfile)
            cacheProfile(updatedProfile)
            return true
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            profileUpdateError = message
            print("Update profile error: \(error)")
            return false
        }
    }
    
    private func updateLeaderboardSettings() {
        guard isLoggedIn, !lastUserId.isEmpty else { return }
        Task {
            try? await userService.updateLeaderboardSetting(userId: lastUserId, showInLeaderboards: isShowInLeaderboardsEnabled)
        }
    }

    private func updateOnlineStatusSharing() {
        guard isLoggedIn, !lastUserId.isEmpty else { return }
        let enabled = isShowOnlineStatusEnabled
        Task {
            do {
                try await userService.updatePresenceSharing(enabled: enabled)
            } catch {
                return
            }
            if enabled {
                AppPresenceService.shared.reportActiveNow()
            }
        }
    }
    
    private func handleAvatarSelection(item: PhotosPickerItem) {
        isAvatarUploading = true
        Task {
            do {
                if let data = try await item.loadTransferable(type: Data.self) {
                    try await profileService.uploadAvatar(userId: lastUserId, imageData: data)
                    fetchUserProfile()
                }
            } catch {
                print("Avatar upload failed: \(error)")
            }
            isAvatarUploading = false
        }
    }
    
    func deleteAvatar() async throws {
        guard !lastUserId.isEmpty, !isAvatarBusy else { return }
        isAvatarDeleting = true
        defer { isAvatarDeleting = false }

        try await profileService.deleteAvatar(userId: lastUserId)

        avatarUrl = nil
        updateCachedProfile { $0.avatar_url = nil }
    }

    func setPublicProfile(_ isPublic: Bool) async throws {
        guard isPublic != isPublicProfile, !isUpdatingPublicProfile else { return }
        guard isLoggedIn, !lastUserId.isEmpty else {
            isPublicProfile = isPublic
            return
        }

        let previous = isPublicProfile
        isPublicProfile = isPublic
        isUpdatingPublicProfile = true
        defer { isUpdatingPublicProfile = false }

        let releasedUsername: String?
        do {
            releasedUsername = try await profileService.setPublicStatus(userId: lastUserId, isPublic: isPublic)
        } catch {
            isPublicProfile = previous
            throw error
        }

        updateCachedProfile { cached in
            cached.is_public = isPublic
            if releasedUsername != nil { cached.username = nil }
        }
        if releasedUsername != nil {
            username = nil
        }
    }

    func applyServerPublicStatus(_ isPublic: Bool) {
        guard !isUpdatingPublicProfile, isPublic != isPublicProfile else { return }
        isPublicProfile = isPublic
    }

    func noteProfileIsPrivate() {
        guard isPublicProfile else { return }
        isPublicProfile = false
        updateCachedProfile { $0.is_public = false }
    }
    
    private func updateNotificationPreferences(
        autoMark: Bool? = nil,
        newMessage: Bool? = nil,
        messengerMessage: Bool? = nil,
        classStart: Bool? = nil,
        scheduleChange: Bool? = nil
    ) {
        guard isLoggedIn, !lastUserId.isEmpty else { return }
        Task {
            if autoMark == nil && newMessage == nil && messengerMessage == nil && classStart == nil && scheduleChange == nil {
                try? await userService.updateNotificationSettings(userId: lastUserId, allNotifications: isNotificationsOn)
            } else {
                try? await userService.updateNotificationSettings(
                    userId: lastUserId,
                    autoMark: autoMark,
                    newMessage: newMessage,
                    messengerMessage: messengerMessage,
                    classStart: classStart,
                    scheduleChange: scheduleChange
                )
            }
        }
    }

    func applyNotificationSettings(_ settings: NotificationSettings) {
        isApplyingServerNotificationSettings = true
        isNotificationsOn = settings.all_notifications
        isAutoAttendanceNotificationsOn = settings.auto_mark
        isNewMessagesNotificationsOn = settings.new_message
        isMessengerMessagesNotificationsOn = settings.messenger_message
        isClassStartNotificationsOn = settings.class_start
        isScheduleChangesNotificationsOn = settings.schedule_change
        isApplyingServerNotificationSettings = false
    }
    
    func checkSystemNotificationPermissions() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            Task { @MainActor in
                self.applySystemNotificationStatus(settings.authorizationStatus)
            }
        }
    }
    
    func applySystemNotificationStatus(_ status: UNAuthorizationStatus) {
        systemNotificationStatus = status
        isSystemNotificationsEnabled = [.authorized, .provisional, .ephemeral].contains(status)
        LessonReminderScheduler.shared.scheduleUpdate()
    }

    func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
    
    var suggestionDraftKey: String? {
        guard isLoggedIn, !lastUserId.isEmpty else { return nil }
        return "suggestions.draft.\(DemoModeStore.cacheNamespace).\(lastUserId)"
    }

    func sendSuggestion(_ text: String, images: [Data], videoIDs: [Int], draftKey: String) async throws {
        guard draftKey == suggestionDraftKey else { throw APIClientError.missingSession }
        guard !isSendingSuggestion else { return }
        isSendingSuggestion = true
        defer { isSendingSuggestion = false }

        try await userService.sendSuggestion(userId: lastUserId, text: text, images: images, videoIDs: videoIDs)
        let defaults = UserDefaults.standard
        if defaults.string(forKey: draftKey) == text {
            defaults.removeObject(forKey: draftKey)
        }
        if draftKey == suggestionDraftKey {
            MySuggestionsStore.shared.registerSubmission()
            isSuggestionSheetPresented = false
        }
    }

    func uploadStatusEmoji(fileData: Data, fileName: String, mimeType: String) async {
        guard isLoggedIn, !lastUserId.isEmpty else { return }
        do {
            let newEmojiId = try await userService.uploadStatusEmoji(userId: lastUserId, fileData: fileData, fileName: fileName, mimeType: mimeType)
            
            let emojiUrlString = "\(APIClient.shared.baseURL)/get_media?file_path=media/statuses/\(newEmojiId)"
            
            if let url = URL(string: emojiUrlString) {
                ImageCacheService.shared.removeCache(for: url)
            }
            
            self.emojiId = newEmojiId
            self.statusEmoji = emojiUrlString
            
            fetchUserProfile()
        } catch {
            print("Failed to upload status emoji: \(error)")
        }
    }
    
    func removeStatusEmoji() async {
        guard isLoggedIn, !lastUserId.isEmpty else { return }
        do {
            try await userService.removeStatusEmoji(userId: lastUserId)
            fetchUserProfile()
        } catch {
            print("Failed to remove status emoji: \(error)")
        }
    }
    
    private func persist(_ key: String, value: Any) {
        UserDefaults.standard.set(value, forKey: key)
    }

    private func persistCodable<T: Encodable>(_ key: String, value: T) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private static func loadCodable<T: Decodable>(_ key: String, fallback: T) -> T {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode(T.self, from: data) else {
            return fallback
        }
        return decoded
    }
    
    private func loadCachedProfile() {
        guard let data = UserDefaults.standard.data(forKey: profileCacheKey),
              let user = try? JSONDecoder().decode(UserResponse.self, from: data) else { return }
        updateLocalState(with: user, applyServerSettings: false)
    }
    
    func saveUsername(_ value: String) async throws {
        let updated = try await usernameService.setUsername(value)
        applyUpdatedProfile(updated)
        UsernameDirectory.shared.forgetRefusal(for: value)
    }

    func removeUsername() async throws {
        applyUpdatedProfile(try await usernameService.clearUsername())
    }

    private func applyUpdatedProfile(_ user: UserResponse) {
        if user.userId != lastUserId, !user.userId.isEmpty {
            lastUserId = user.userId
        }
        updateLocalState(with: user)
        cacheProfile(user)
    }

    private func updateCachedProfile(_ change: (inout UserResponse) -> Void) {
        guard let data = UserDefaults.standard.data(forKey: profileCacheKey),
              var cached = try? JSONDecoder().decode(UserResponse.self, from: data) else { return }
        change(&cached)
        cacheProfile(cached)
    }

    private func cacheProfile(_ user: UserResponse) {
        if let data = try? JSONEncoder().encode(user) {
            UserDefaults.standard.set(data, forKey: profileCacheKey)
        }
    }
    
    private func updateLocalState(with user: UserResponse, applyServerSettings: Bool = true) {
        self.firstName = user.firstName ?? ""
        self.lastName = user.lastName ?? ""
        self.email = user.email ?? ""
        self.description = user.description ?? ""
        self.username = user.username?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty
        self.status = user.status ?? ""
        self.avatarUrl = user.avatar_url
        let normalizedEmojiId = user.emoji_id?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty
        self.emojiId = normalizedEmojiId
        self.roles = user.roles ?? []
        self.badges = user.badges ?? []
        
        if let eid = normalizedEmojiId {
            self.statusEmoji = "\(APIClient.shared.baseURL)/get_media?file_path=media/statuses/\(eid)"
        } else {
            self.statusEmoji = nil
        }
        
        guard applyServerSettings else { return }

        if let serverPublicStatus = user.is_public {
            applyServerPublicStatus(serverPublicStatus)
        }

        if let serverLeaderboardStatus = user.show_in_leaderboards, serverLeaderboardStatus != self.isShowInLeaderboardsEnabled {
            self.isShowInLeaderboardsEnabled = serverLeaderboardStatus
        }

        if let serverOnlineStatus = user.show_online_status, serverOnlineStatus != self.isShowOnlineStatusEnabled {
            self.isShowOnlineStatusEnabled = serverOnlineStatus
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}

enum AppIcon: String, CaseIterable, Identifiable {
    case primary = "Default"
    case classic = "AppIcon"
    case icon1 = "AppIcon-1"
    case icon2 = "AppIcon-2"
    case icon3 = "AppIcon-3"
    case icon4 = "AppIcon-4"
    case icon5 = "AppIcon-5"
    case icon6 = "AppIcon-6"
    case icon7 = "AppIcon-7"

    var id: String { rawValue }

    var iconName: String? {
        switch self {
        case .primary: return nil
        default: return rawValue
        }
    }

    var previewImageName: String {
        switch self {
        case .primary: return "bonchhub-Preview"
        default: return "\(rawValue)-Preview"
        }
    }
}
