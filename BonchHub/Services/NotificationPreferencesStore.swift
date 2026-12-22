import Foundation
import Combine

enum NotificationPrefValue: Codable, Equatable {
    case bool(Bool)
    case int(Int)
    case string(String)
    case other

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else {
            self = .other
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .bool(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .other: try container.encodeNil()
        }
    }
}

enum NotificationPrefKey {
    static let zachetka = "lk_zachetka"
    static let diary = "lk_diary"
    static let absence = "lk_absence"
    static let attestation = "lk_attestation"
    static let groupFiles = "lk_group_files"
    static let reviewComment = "review_comment"
    static let socialFollow = "social_follow"
    static let suggestionStatus = "suggestion_status"
    static let wallPost = "wall_post"
    static let wallComment = "wall_comment"
    static let feedReply = "feed_reply"
    static let groupAnnouncements = "group_announcements"
    static let groupHomework = "group_homework"
    static let messagesFullText = "messages_full_text"
    static let pairBeforeMinutes = "pair_before_mins"
}

@MainActor
final class NotificationPreferencesStore: ObservableObject {
    static let shared = NotificationPreferencesStore()

    static let pairBeforeOptions = [5, 10, 15, 20, 30, 60]
    static let defaultPairBeforeMinutes = 15

    @Published private(set) var values: [String: NotificationPrefValue]

    private static let cacheKey = "notificationPrefsCache"
    private let userService = UserService()
    private var writeGeneration: [String: Int] = [:]
    private var loadTask: Task<Void, Never>?

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.cacheKey),
           let cached = try? JSONDecoder().decode([String: NotificationPrefValue].self, from: data) {
            values = cached
        } else {
            values = [:]
        }
    }

    func isOn(_ key: String) -> Bool {
        if case .bool(let value) = values[key] { return value }
        return true
    }

    var pairBeforeMinutes: Int {
        if case .int(let value) = values[NotificationPrefKey.pairBeforeMinutes], value > 0 { return value }
        return Self.defaultPairBeforeMinutes
    }

    func setOn(_ key: String, _ enabled: Bool) {
        write(key, .bool(enabled))
    }

    func setPairBeforeMinutes(_ minutes: Int) {
        write(NotificationPrefKey.pairBeforeMinutes, .int(minutes))
    }

    func reload() async {
        if let loadTask {
            await loadTask.value
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            guard !DemoModeStore.isEnabled,
                  let fetched = try? await userService.fetchNotificationPreferences() else { return }
            var merged = fetched
            for key in writeGeneration.keys { merged[key] = values[key] }
            apply(merged)
        }
        loadTask = task
        await task.value
        loadTask = nil
    }

    func reset() {
        loadTask?.cancel()
        loadTask = nil
        writeGeneration = [:]
        apply([:])
    }

    private func write(_ key: String, _ value: NotificationPrefValue) {
        let previous = values[key]
        guard previous != value else { return }
        var updated = values
        updated[key] = value
        apply(updated)

        guard !DemoModeStore.isEnabled else { return }
        let generation = (writeGeneration[key] ?? 0) + 1
        writeGeneration[key] = generation
        Task { [weak self] in
            guard let self else { return }
            let succeeded = (try? await userService.updateNotificationPreferences([key: value])) != nil
            guard writeGeneration[key] == generation else { return }
            writeGeneration[key] = nil
            if !succeeded {
                var reverted = values
                reverted[key] = previous
                apply(reverted)
            }
        }
    }

    private func apply(_ newValues: [String: NotificationPrefValue]) {
        let before = pairBeforeMinutes
        values = newValues
        if let data = try? JSONEncoder().encode(newValues) {
            UserDefaults.standard.set(data, forKey: Self.cacheKey)
        }
        if pairBeforeMinutes != before {
            LessonReminderScheduler.shared.scheduleUpdate()
        }
    }
}
