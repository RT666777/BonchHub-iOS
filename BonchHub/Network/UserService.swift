import Foundation
import Combine

class UserService {
    private let client = APIClient.shared

    func fetchCurrentUserInfo() async throws -> UserResponse {
        if DemoModeStore.isEnabled {
            return DemoModeStore.profile() ?? DemoDataFactory.reviewUserProfile
        }

        let response: UserResponse = try await client.performRequest(endpoint: "auth/me", method: "GET", body: nil as EmptyBody?)
        return response
    }

    func fetchUserInfo(userId: String? = nil) async throws -> UserResponse {
        if DemoModeStore.isEnabled {
            if let userId,
               let publicUser = DemoDataFactory.publicUsers.first(where: { $0.userId == userId }) {
                return Self.userResponse(from: publicUser)
            }
            return DemoModeStore.profile() ?? DemoDataFactory.reviewUserProfile
        }

        if let userId {
            let requestBody = GetUserRequest(userId: userId)
            return try await client.performRequest(endpoint: "get_user_info", body: requestBody)
        }

        return try await fetchCurrentUserInfo()
    }

    func logout() async {
        UserDefaults.standard.removeObject(forKey: "cachedDeviceToken")

        if DemoModeStore.isEnabled {
            DemoModeStore.deactivate(restoreAuthSession: false)
            client.clearAuthSession()
            return
        }

        if let userId = client.authenticatedUserId {
            LKAccess.shared.forgetCredentials(userID: userId)
        }

        guard client.hasAuthenticatedSession else {
            client.clearAuthSession()
            return
        }

        let refreshToken = client.refreshToken
        let deviceToken = UserDefaults.standard.string(forKey: "deviceToken")

        do {
            let _: LogoutResponse = try await client.performRequest(
                endpoint: "auth/logout",
                body: LogoutRequest(
                    refresh_token: (refreshToken?.isEmpty == false) ? refreshToken : nil,
                    device_token: (deviceToken?.isEmpty == false) ? deviceToken : nil
                )
            )
        } catch {
            print("Logout request failed: \(error)")
        }

        client.clearAuthSession()
    }

    func logoutAllDevices() async throws {
        UserDefaults.standard.removeObject(forKey: "cachedDeviceToken")

        guard client.hasAuthenticatedSession else {
            client.clearAuthSession()
            return
        }

        let _: LogoutResponse = try await client.performRequest(
            endpoint: "auth/logout_all",
            body: nil as EmptyBody?
        )
        if let userId = client.authenticatedUserId {
            LKAccess.shared.forgetCredentials(userID: userId)
        }
        client.clearAuthSession()
    }

    func fetchActiveSessions() async throws -> [AuthSessionSummary] {
        if DemoModeStore.isEnabled {
            return []
        }

        return try await client.performRequest(
            endpoint: "auth/sessions",
            method: "GET",
            body: nil as EmptyBody?,
            requiresAuthenticatedSession: true
        )
    }

    func revokeSession(id: Int) async throws {
        try await client.performRequestWithoutResponse(
            endpoint: "auth/sessions/\(id)",
            method: "DELETE",
            body: nil as EmptyBody?
        )
    }

    func linkLKSut(userId: String? = nil, login: String, pass: String) async throws {
        if DemoModeStore.isEnabled {
            DemoModeStore.activate(for: userId ?? DemoModeStore.reviewUserId)
            return
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let body = LinkLKSutRequest(user_id: resolvedUserId, login: login, password: pass)
        let _: LinkLKSutResponse = try await client.performRequest(endpoint: "link_lk_sut", body: body)
        LKAccess.shared.rememberLinkedCredentials(userID: resolvedUserId, login: login, password: pass)
    }

    func unlinkLKSut(userId: String? = nil) async throws {
        if DemoModeStore.isEnabled {
            return
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let body = GetUserRequest(userId: resolvedUserId)
        try await client.performRequestWithoutResponse(endpoint: "unlink_lk_sut", body: body)
        LKAccess.shared.forgetCredentials(userID: resolvedUserId)
    }

    func deleteAccount(userId: String? = nil) async throws -> Bool {
        UserDefaults.standard.removeObject(forKey: "cachedDeviceToken")

        if DemoModeStore.isEnabled {
            DemoModeStore.deactivate(restoreAuthSession: false)
            client.clearAuthSession()
            return false
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let requestBody = DeleteAccountRequest(user_id: resolvedUserId)
        let response: DeleteAccountResponse = try await client.performRequest(endpoint: "delete_account", body: requestBody)
        LKAccess.shared.forgetCredentials(userID: resolvedUserId)
        client.clearAuthSession()
        return response.manual_cleanup_required ?? false
    }

    func fetchAutomarkStatus(userId: String? = nil) async throws -> Bool {
        if DemoModeStore.isEnabled {
            return UserDefaults.standard.bool(forKey: "isAutoAttendanceOn")
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let requestBody = GetUserRequest(userId: resolvedUserId)
        let result: AutomarkResponse = try await client.performRequest(endpoint: "automark_status", body: requestBody)
        return result.automark == 1
    }

    func updateAutomarkStatus(userId: String? = nil, isOn: Bool) async throws {
        if DemoModeStore.isEnabled {
            return
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let requestBody = UpdateAutomarkRequest(user_id: resolvedUserId, automark: isOn)
        try await client.performRequestWithoutResponse(endpoint: "update_automark", body: requestBody)
    }

    func fetchAutomarkSubjects(userId: String? = nil) async throws -> [AutomarkSubjectSelection] {
        if DemoModeStore.isEnabled {
            let subjects = UserDefaults.standard.stringArray(forKey: "selectedSubjects") ?? DemoDataFactory.selectedSubjects
            return subjects.map { AutomarkSubjectSelection(subject: $0) }
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let requestBody = GetUserRequest(userId: resolvedUserId)
        let response: GetAutomarkSubjectsResponse = try await client.performRequest(endpoint: "get_automark_subjects", body: requestBody)
        return response.subjects
    }

    func updateAutomarkSubjects(userId: String? = nil, subjects: [AutomarkSubjectSelection]) async throws {
        if DemoModeStore.isEnabled {
            return
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let requestBody = UpdateAutomarkSubjectsRequest(user_id: resolvedUserId, subjects: subjects)
        try await client.performRequestWithoutResponse(endpoint: "update_automark_subjects", body: requestBody)
    }

    func fetchAutomarkSkips(userId: String? = nil) async throws -> [AutomarkSkip] {
        if DemoModeStore.isEnabled {
            return []
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let requestBody = GetUserRequest(userId: resolvedUserId)
        let response: GetAutomarkSkipsResponse = try await client.performRequest(endpoint: "get_automark_skips", body: requestBody)
        return response.skips
    }

    func setAutomarkSkip(userId: String? = nil, skip: AutomarkSkip, isSkipped: Bool) async throws {
        if DemoModeStore.isEnabled {
            return
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let requestBody = SetAutomarkSkipRequest(
            user_id: resolvedUserId,
            lesson_date: skip.lesson_date,
            lesson_start: skip.lesson_start,
            subject: skip.subject,
            skip: isSkipped
        )
        try await client.performRequestWithoutResponse(endpoint: "set_automark_skip", body: requestBody)
    }

    func saveDeviceToken(userId: String? = nil, token: String) async throws {
        if DemoModeStore.isEnabled {
            UserDefaults.standard.set(token, forKey: "cachedDeviceToken")
            return
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let requestBody = DeviceTokenRequest(user_id: resolvedUserId, device_token: token, platform: "ios")
        try await client.performRequestWithoutResponse(endpoint: "save_device_token", body: requestBody)
    }

    func updateNotificationSettings(
        userId: String? = nil,
        allNotifications: Bool? = nil,
        autoMark: Bool? = nil,
        newMessage: Bool? = nil,
        messengerMessage: Bool? = nil,
        classStart: Bool? = nil,
        scheduleChange: Bool? = nil
    ) async throws {
        if DemoModeStore.isEnabled {
            if let allNotifications {
                UserDefaults.standard.set(allNotifications, forKey: "isNotificationsOn")
            }
            if let autoMark {
                UserDefaults.standard.set(autoMark, forKey: "isAutoAttendanceNotificationsOn")
            }
            if let newMessage {
                UserDefaults.standard.set(newMessage, forKey: "isNewMessagesNotificationsOn")
            }
            if let messengerMessage {
                UserDefaults.standard.set(messengerMessage, forKey: "isMessengerMessagesNotificationsOn")
            }
            if let classStart {
                UserDefaults.standard.set(classStart, forKey: "isClassStartNotificationsOn")
            }
            if let scheduleChange {
                UserDefaults.standard.set(scheduleChange, forKey: "isScheduleChangesNotificationsOn")
            }
            return
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let requestBody = UpdateNotificationSettingsRequest(
            user_id: resolvedUserId,
            all_notifications: allNotifications,
            auto_mark: autoMark,
            new_message: newMessage,
            messenger_message: messengerMessage,
            class_start: classStart,
            schedule_change: scheduleChange
        )
        try await client.performRequestWithoutResponse(endpoint: "update_notification_settings", body: requestBody)
    }

    func fetchNotificationSettings(userId: String? = nil) async throws -> NotificationSettings? {
        if DemoModeStore.isEnabled {
            return NotificationSettings(
                all_notifications: UserDefaults.standard.object(forKey: "isNotificationsOn") as? Bool ?? DemoDataFactory.notificationSettings.all_notifications,
                auto_mark: UserDefaults.standard.object(forKey: "isAutoAttendanceNotificationsOn") as? Bool ?? DemoDataFactory.notificationSettings.auto_mark,
                new_message: UserDefaults.standard.object(forKey: "isNewMessagesNotificationsOn") as? Bool ?? DemoDataFactory.notificationSettings.new_message,
                messenger_message: UserDefaults.standard.object(forKey: "isMessengerMessagesNotificationsOn") as? Bool ?? DemoDataFactory.notificationSettings.messenger_message,
                class_start: UserDefaults.standard.object(forKey: "isClassStartNotificationsOn") as? Bool ?? DemoDataFactory.notificationSettings.class_start,
                schedule_change: UserDefaults.standard.object(forKey: "isScheduleChangesNotificationsOn") as? Bool ?? DemoDataFactory.notificationSettings.schedule_change
            )
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let requestBody = GetUserRequest(userId: resolvedUserId)
        let response: NotificationSettings? = try await client.performRequest(
            endpoint: "get_notification_settings",
            body: requestBody
        )
        return response
    }

    func sendSuggestion(userId: String? = nil, text: String, images: [Data], videoIDs: [Int] = []) async throws {
        if DemoModeStore.isEnabled {
            return
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)

        guard images.count <= UploadLimits.suggestionImageCount else {
            throw APIClientError.unsupported(
                "Можно приложить не более \(UploadLimits.suggestionImageCount) изображений."
            )
        }

        for image in images {
            try client.validateUploadSize(
                image,
                limitBytes: UploadLimits.suggestionImageBytes,
                what: "Изображение"
            )
            guard image.looksLikeSupportedImage else {
                throw APIClientError.unsupported(
                    "Один из файлов не является поддерживаемым изображением."
                )
            }
        }

        let encodedImages = images.map(encodedSuggestionImage)
        let requestBody = SuggestionRequest(
            user_id: resolvedUserId,
            text: text,
            images: encodedImages,
            videos: videoIDs,
            client: .current
        )
        do {
            try await client.performRequestWithoutResponse(endpoint: "suggest_improvment", body: requestBody)
        } catch let error as APIClientError {
            if case .httpStatus(409, _) = error { throw VideoUploadClient.translated(error) }
            throw error
        }
    }

    func fetchSuggestionVideoImage(videoID: Int, variant: String) async throws -> Data {
        if DemoModeStore.isEnabled { return Data() }
        return try await client.performRawRequest(endpoint: "suggestions/videos/\(videoID)/\(variant)")
    }

    private struct SuggestionVideoPlayback: Decodable {
        let url: String
    }

    func suggestionVideoPlaybackURL(videoID: Int) async throws -> URL {
        let playback: SuggestionVideoPlayback = try await client.performRequest(
            endpoint: "suggestions/videos/\(videoID)/playback",
            method: "GET",
            body: Optional<String>.none,
            requiresAuthenticatedSession: true
        )
        guard let url = URL(string: playback.url) else { throw URLError(.badURL) }
        return url
    }

    private func encodedSuggestionImage(_ data: Data) -> String {
        let mimeType = suggestionImageMimeType(for: data)
        return "data:\(mimeType);base64,\(data.base64EncodedString())"
    }

    private func suggestionImageMimeType(for data: Data) -> String {
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) {
            return "image/png"
        }

        if data.starts(with: [0xFF, 0xD8, 0xFF]) {
            return "image/jpeg"
        }

        if data.starts(with: Array("GIF87a".utf8)) || data.starts(with: Array("GIF89a".utf8)) {
            return "image/gif"
        }

        if data.count >= 12 {
            let bytes = [UInt8](data.prefix(12))
            if Array(bytes[0..<4]) == Array("RIFF".utf8), Array(bytes[8..<12]) == Array("WEBP".utf8) {
                return "image/webp"
            }

            if Array(bytes[4..<8]) == Array("ftyp".utf8) {
                let brand = String(decoding: bytes[8..<12], as: UTF8.self).lowercased()
                if ["heic", "heix", "hevc", "hevx"].contains(brand) {
                    return "image/heic"
                }

                if ["heif", "heim", "heis", "mif1", "msf1"].contains(brand) {
                    return "image/heif"
                }
            }
        }

        return "image/jpeg"
    }

    func fetchNotificationPreferences() async throws -> [String: NotificationPrefValue] {
        try await client.performRequest(
            endpoint: "me/notifications",
            method: "GET",
            body: nil as EmptyBody?
        )
    }

    func updateNotificationPreferences(_ partial: [String: NotificationPrefValue]) async throws {
        if DemoModeStore.isEnabled {
            return
        }

        try await client.performRequestWithoutResponse(
            endpoint: "me/notifications",
            method: "PUT",
            body: partial
        )
    }

    func fetchMySuggestions() async throws -> [Suggestion] {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.mySuggestions()
        }

        return try await client.performRequest(endpoint: "suggestions/my", body: EmptyBody())
    }

    func fetchMedia(path: String, owned: Bool = false) async throws -> Data {
        if DemoModeStore.isEnabled {
            return Data()
        }

        let queryItem = URLQueryItem(name: "file_path", value: path)

        let endpoint: String
        if path.contains("suggest_improvments") {
            endpoint = "suggestions/media"
        } else {
            endpoint = "get_media"
        }
        return try await client.performRawRequest(endpoint: endpoint, queryItems: [queryItem])
    }

    func fetchPublicUser(userId: String) async throws -> PublicUserResponse {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.publicUsers.first(where: { $0.userId == userId })
                ?? PublicUserResponse(userId: userId, firstName: "Демо", lastName: "Пользователь", description: nil, status: nil, email: nil, avatar_url: nil, emoji_id: nil, roles: [])
        }

        let requestBody = GetUserRequest(userId: userId)
        return try await client.performRequest(endpoint: "get_public_user", body: requestBody)
    }

    func uploadStatusEmoji(userId: String? = nil, fileData: Data, fileName: String, mimeType: String) async throws -> String {
        if DemoModeStore.isEnabled {
            let emojiId = "demo-status-emoji"
            let existing = DemoModeStore.profile() ?? DemoDataFactory.reviewUserProfile
            let updated = UserResponse(
                userId: existing.userId,
                email: existing.email,
                firstName: existing.firstName,
                lastName: existing.lastName,
                description: existing.description,
                status: existing.status,
                emoji_id: emojiId,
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
            return emojiId
        }

        try Self.validateEmojiUpload(fileData)

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let data = try await client.performMultipartUpload(
            endpoint: "upload_status_emoji",
            userId: resolvedUserId,
            fileData: fileData,
            fileName: fileName,
            mimeType: mimeType
        )

        let response = try JSONDecoder().decode(UploadEmojiResponse.self, from: data)
        return response.emoji_id ?? ""
    }

    func removeStatusEmoji(userId: String? = nil) async throws {
        if DemoModeStore.isEnabled {
            let existing = DemoModeStore.profile() ?? DemoDataFactory.reviewUserProfile
            let updated = UserResponse(
                userId: existing.userId,
                email: existing.email,
                firstName: existing.firstName,
                lastName: existing.lastName,
                description: existing.description,
                status: existing.status,
                emoji_id: nil,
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
            return
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        try await client.performMultipartRequest(
            endpoint: "remove_status_emoji",
            parameters: ["user_id": resolvedUserId]
        )
    }

    static func validateEmojiUpload(_ fileData: Data) throws {
        guard fileData.count <= UploadLimits.emojiBytes else {
            throw APIClientError.unsupported(
                "Файл слишком большой. Максимум \(UploadLimits.describe(UploadLimits.emojiBytes))."
            )
        }

        let isPNG = fileData.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let isWebM = fileData.starts(with: [0x1A, 0x45, 0xDF, 0xA3])

        guard isPNG || isWebM else {
            throw APIClientError.unsupported(
                "Поддерживаются только PNG и WebM. Проверьте, что файл действительно в этом формате, а не просто с таким расширением."
            )
        }

        if isPNG, let size = Self.pngDimensions(fileData), size != (256, 256) {
            throw APIClientError.unsupported(
                "Размер должен быть ровно 256×256, а не \(size.0)×\(size.1)."
            )
        }
    }

    private static func pngDimensions(_ data: Data) -> (Int, Int)? {
        guard data.count >= 24 else { return nil }
        let bytes = [UInt8](data[16..<24])
        let width = bytes[0..<4].reduce(0) { $0 << 8 | Int($1) }
        let height = bytes[4..<8].reduce(0) { $0 << 8 | Int($1) }
        return (width, height)
    }

    func fetchCourse(userId: String? = nil) async throws -> Int? {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.course
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let requestBody = GetLKMidenRequest(user_id: resolvedUserId)
        return try await LKAccess.shared.perform(
            "course",
            server: {
                let response: CourseResponse = try await client.performRequest(endpoint: "get_course", body: requestBody)
                return response.course
            },
            phone: { try await LKDirectService.academic($0).course }
        )
    }

    func fetchSemesterInfo(userId: String? = nil) async throws -> (course: Int, semester: Int)? {
        if DemoModeStore.isEnabled {
            return (course: DemoDataFactory.course, semester: DemoDataFactory.semester)
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let requestBody = GetLKMidenRequest(user_id: resolvedUserId)
        let (course, semester): (Int?, Int?) = try await LKAccess.shared.perform(
            "semester_info",
            server: {
                let response: SemesterInfoResponse = try await client.performRequest(endpoint: "get_semester_info", body: requestBody)
                return (response.course, response.semester)
            },
            phone: { credentials in
                let academic = try await LKDirectService.academic(credentials)
                return (academic.course, academic.semester)
            }
        )

        if let course, let semester {
            return (course: course, semester: semester)
        }
        return nil
    }

    func fetchAttendanceSubjects(userId: String? = nil) async throws -> [AttendanceSubjectsResponse.Subject] {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.subjects.map { subject in
                AttendanceSubjectsResponse.Subject(name: subject, types: DemoDataFactory.subjectTypes[subject])
            }
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let requestBody = GetLKMidenRequest(user_id: resolvedUserId)
        let response: AttendanceSubjectsResponse = try await client.performRequest(
            endpoint: "get_attendance_subjects",
            body: requestBody
        )
        return response.subjects
    }

    func fetchSubjects(userId: String? = nil) async throws -> [String] {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.subjects
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let requestBody = GetLKMidenRequest(user_id: resolvedUserId)
        return try await LKAccess.shared.perform(
            "subjects",
            server: {
                let response: SubjectsResponse = try await client.performRequest(endpoint: "get_subjects", body: requestBody)
                return response.subjects
            },
            phone: { try await LKDirectService.academic($0).subjects }
        )
    }

    func updateLeaderboardSetting(userId: String? = nil, showInLeaderboards: Bool) async throws {
        if DemoModeStore.isEnabled {
            return
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let requestBody = UpdateLeaderboardSettingRequest(user_id: resolvedUserId, show_in_leaderboards: showInLeaderboards)
        try await client.performRequestWithoutResponse(
            endpoint: "update_leaderboard_setting",
            method: "POST",
            body: requestBody
        )
    }

    func updatePresenceSharing(enabled: Bool) async throws {
        if DemoModeStore.isEnabled {
            return
        }

        try await client.performRequestWithoutResponse(
            endpoint: "presence/sharing",
            method: "POST",
            body: PresenceSharingRequestDTO(enabled: enabled)
        )
    }

    func fetchAbsencesLeaderboard() async throws -> AbsenceLeaderboardResponse {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.leaderboard()
        }

        return try await client.performRequest(
            endpoint: "leaderboard/absences",
            method: "GET",
            body: EmptyBody()
        )
    }

    func fetchLeaderboardSeasons() async throws -> [LeaderboardSeasonSummary] {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.leaderboardSeasons()
        }

        let response: LeaderboardSeasonsResponse = try await client.performRequest(
            endpoint: "leaderboard/seasons",
            method: "GET",
            body: EmptyBody()
        )
        return response.seasons
    }

    func fetchSeasonLeaderboard(seasonKey: String) async throws -> AbsenceLeaderboardResponse {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.leaderboard(seasonKey: seasonKey)
        }

        return try await client.performRequest(
            endpoint: "leaderboard/seasons/\(seasonKey)",
            method: "GET",
            body: EmptyBody()
        )
    }

    private static func userResponse(from user: PublicUserResponse) -> UserResponse {
        UserResponse(
            userId: user.userId,
            email: user.email,
            firstName: user.firstName,
            lastName: user.lastName,
            description: user.description,
            status: user.status,
            emoji_id: user.emoji_id,
            device_token: nil,
            platform: "ios",
            is_public: true,
            avatar_url: user.avatar_url,
            roles: user.roles,
            can_suggest_photos: true,
            show_in_leaderboards: true,
            badges: user.badges
        )
    }
}
