import Foundation

enum PushNotificationLink {
    private enum Key {
        static let link = "link"
        static let type = "type"
        static let chatId = "chatId"
        static let senderUserId = "senderUserId"
        static let chatType = "chatType"
        static let reviewId = "review_id"
        static let teacherId = "teacher_id"
        static let postId = "post_id"
    }

    static func link(from userInfo: [AnyHashable: Any]) -> DeepLink? {
        if let urlString = string(userInfo[Key.link]), let link = DeepLink(urlString: urlString) {
            return link
        }
        return legacyLink(from: userInfo)
    }

    enum Kind: String, CaseIterable {
        case scheduleChange = "schedule_change"
        case autoMark = "auto_mark"
        case lkMessage = "lk_message"
        case lkGroupFiles = "lk_group_files"
        case lkZachetka = "lk_zachetka"
        case lkAttestation = "lk_attestation"
        case lkDiary = "lk_diary"
        case lkAbsence = "lk_absence"
        case messengerMessage = "messenger_message"
        case reviewComment = "review_comment"
        case suggestionStatus = "suggestion_status"
        case taskLessonMoved = "task_lesson_moved"
        case taskReminder = "task_reminder"
        case feedReply = "feed_reply"
        case socialRequest = "social_request"
        case socialFriend = "social_friend"
        case lessonReminder = "lesson_reminder"
    }

    private static func legacyLink(from userInfo: [AnyHashable: Any]) -> DeepLink? {
        guard let rawType = string(userInfo[Key.type]), let kind = Kind(rawValue: rawType) else {
            return nil
        }

        switch kind {
        case .scheduleChange:
            return DeepLink(destination: .scheduleChanges)
        case .autoMark, .lessonReminder:
            return DeepLink(destination: .tabRoot(.schedule))
        case .lkMessage:
            return DeepLink(destination: .messages(.teachers))
        case .lkGroupFiles:
            return DeepLink(destination: .messages(.groupFiles))
        case .lkZachetka:
            return DeepLink(destination: .menu(.zachetka))
        case .lkAttestation:
            return DeepLink(destination: .menu(.attestation))
        case .lkDiary, .lkAbsence:
            return DeepLink(destination: .menu(.diary))
        case .messengerMessage:
            guard let chatID = integer(userInfo[Key.chatId]) else {
                return DeepLink(destination: .messages(.users))
            }
            let isGroup = string(userInfo[Key.chatType]) == "group"
            return DeepLink(
                destination: .chat(chatID: chatID, peerUserID: isGroup ? nil : string(userInfo[Key.senderUserId]))
            )
        case .reviewComment:
            guard let reviewID = integer(userInfo[Key.reviewId]),
                  let teacherID = integer(userInfo[Key.teacherId]) else {
                return DeepLink(destination: .menu(.teachers))
            }
            return DeepLink(destination: .reviewComments(reviewID: reviewID, teacherID: teacherID))
        case .suggestionStatus:
            return DeepLink(destination: .profile(.mySuggestions))
        case .taskLessonMoved, .taskReminder:
            return DeepLink(destination: .menu(.tasks))
        case .socialRequest:
            return DeepLink(destination: .profile(.friendRequests))
        case .socialFriend:
            return DeepLink(destination: .profile(.friends))
        case .feedReply:
            guard let postID = integer(userInfo[Key.postId]) else {
                return DeepLink(destination: .menu(.feed))
            }
            return DeepLink(destination: .feedPost(postID: postID))
        }
    }

    private static func integer(_ value: Any?) -> Int? {
        switch value {
        case let number as Int:
            return number
        case let number as NSNumber:
            return number.intValue
        case let text as String:
            return Int(text.trimmingCharacters(in: .whitespaces))
        default:
            return nil
        }
    }

    private static func string(_ value: Any?) -> String? {
        guard let text = value as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
