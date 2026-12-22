import SwiftUI
import Combine

final class AutomarkSkipStore: ObservableObject {
    static let shared = AutomarkSkipStore()

    @Published private(set) var skippedKeys: Set<String>
    @Published private(set) var pendingKeys: Set<String> = []

    private let service = UserService()
    private var revision = 0
    private var lastRefresh: Date?
    private static let defaultsKeyPrefix = "automarkSkipKeys"

    private init() {
        skippedKeys = Self.loadKeys(for: Self.currentUserId)
    }

    func isSkipped(_ lesson: Lesson) -> Bool {
        guard let key = Self.skip(for: lesson)?.key else { return false }
        return skippedKeys.contains(key)
    }

    func isPending(_ lesson: Lesson) -> Bool {
        guard let key = Self.skip(for: lesson)?.key else { return false }
        return pendingKeys.contains(key)
    }

    func canSkip(_ lesson: Lesson, isMarked: Bool) -> Bool {
        guard UserDefaults.standard.bool(forKey: "isAutoAttendanceOn"),
              !isMarked,
              Self.skip(for: lesson) != nil,
              let end = lesson.fullEndDate else { return false }
        return end > Date()
    }

    func menuSection(for lesson: Lesson, isMarked: Bool) -> RowContextMenuSection? {
        guard canSkip(lesson, isMarked: isMarked) else { return nil }
        let skipped = isSkipped(lesson)
        let item = RowContextMenuItem(
            title: skipped ? "Всё-таки пойду" : "Не пойду",
            systemImage: skipped ? "checkmark.circle" : "figure.walk.departure"
        ) { [weak self] in
            HapticManager.shared.impact(.medium)
            Task { await self?.setSkipped(!skipped, for: lesson) }
        }
        return RowContextMenuSection(title: "Автопосещение", items: [item])
    }

    func refreshIfStale() async {
        guard UserDefaults.standard.bool(forKey: "isAutoAttendanceOn") else { return }
        if let lastRefresh, Date().timeIntervalSince(lastRefresh) < 60 { return }
        lastRefresh = Date()
        await refresh()
    }

    func refresh() async {
        let userId = Self.currentUserId
        guard !DemoModeStore.isEnabled, userId != nil else {
            skippedKeys = Self.loadKeys(for: userId)
            return
        }

        let startedAt = revision
        do {
            let skips = try await service.fetchAutomarkSkips()
            guard revision == startedAt, pendingKeys.isEmpty else { return }
            apply(Set(skips.map(\.key)), for: userId)
        } catch {
            skippedKeys = Self.loadKeys(for: userId)
        }
    }

    @discardableResult
    func setSkipped(_ isSkipped: Bool, for lesson: Lesson) async -> Bool {
        guard let skip = Self.skip(for: lesson), !pendingKeys.contains(skip.key) else { return false }
        let userId = Self.currentUserId
        let previous = skippedKeys
        revision += 1

        var next = skippedKeys
        if isSkipped { next.insert(skip.key) } else { next.remove(skip.key) }
        pendingKeys.insert(skip.key)
        apply(next, for: userId)

        defer { pendingKeys.remove(skip.key) }
        do {
            try await service.setAutomarkSkip(skip: skip, isSkipped: isSkipped)
            return true
        } catch {
            apply(previous, for: userId)
            print("Не удалось сохранить «Не пойду»: \(error)")
            return false
        }
    }

    static func skip(for lesson: Lesson) -> AutomarkSkip? {
        let parts = lesson.startTime.split(separator: ":")
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return AutomarkSkip(
            lesson_date: Formatters.serverDate.string(from: lesson.date),
            lesson_start: String(format: "%02d:%02d", hour, minute),
            subject: lesson.cleanSubjectName
        )
    }

    private func apply(_ keys: Set<String>, for userId: String?) {
        let pruned = Self.pruned(keys)
        if pruned != skippedKeys {
            skippedKeys = pruned
        }
        UserDefaults.standard.set(Array(pruned), forKey: Self.defaultsKey(for: userId))
    }

    private static func pruned(_ keys: Set<String>) -> Set<String> {
        let today = Formatters.serverDate.string(from: Date())
        return keys.filter { ($0.split(separator: "|").first.map(String.init) ?? "") >= today }
    }

    private static var currentUserId: String? {
        if DemoModeStore.isEnabled { return "demo" }
        return APIClient.shared.authenticatedUserId
    }

    private static func defaultsKey(for userId: String?) -> String {
        "\(defaultsKeyPrefix).\(userId ?? "anonymous")"
    }

    private static func loadKeys(for userId: String?) -> Set<String> {
        pruned(Set(UserDefaults.standard.stringArray(forKey: defaultsKey(for: userId)) ?? []))
    }
}

struct AutomarkSkipMenuButton: View {
    let lesson: Lesson
    let isMarked: Bool
    @ObservedObject private var store = AutomarkSkipStore.shared

    var body: some View {
        if store.canSkip(lesson, isMarked: isMarked) {
            let skipped = store.isSkipped(lesson)
            Section("Автопосещение") {
                Button {
                    HapticManager.shared.impact(.medium)
                    Task { await store.setSkipped(!skipped, for: lesson) }
                } label: {
                    Label(skipped ? "Всё-таки пойду" : "Не пойду",
                          systemImage: skipped ? "checkmark.circle" : "figure.walk.departure")
                    Text(skipped ? "Автопосещение отметит как обычно" : "Автопосещение пропустит только эту пару")
                }
            }
        }
    }
}
