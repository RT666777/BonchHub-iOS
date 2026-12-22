import Combine
import SwiftUI

@MainActor
final class GroupFilesViewModel: ObservableObject {
    enum FetchTrigger {
        case initial
        case backgroundValidation
        case pullToRefresh

        var showsBlockingLoader: Bool { self == .initial }
        var surfacesErrors: Bool { self != .backgroundValidation }
    }

    @Published private(set) var groupName: String?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var staleMessage: String?
    @Published private(set) var refreshedAt: Date?

    @Published private(set) var sections: [GroupFilesOrganizer.Section] = []
    @Published private(set) var senderSuggestions: [GroupFileSenderSuggestion] = []
    @Published private(set) var availableKinds: [FileKind] = []
    @Published private(set) var summaryText: String?
    @Published private(set) var isEmpty = true

    @Published var searchText = "" {
        didSet {
            guard searchText != oldValue else { return }
            rebuildSections()
        }
    }
    @Published var sort: GroupFilesSort = .newest {
        didSet {
            guard sort != oldValue else { return }
            UserDefaults.standard.set(sort.rawValue, forKey: Self.sortKey)
            rebuildSections()
        }
    }
    @Published var grouping: GroupFilesGrouping = .date {
        didSet {
            guard grouping != oldValue else { return }
            UserDefaults.standard.set(grouping.rawValue, forKey: Self.groupingKey)
            rebuildSections()
        }
    }
    @Published var senderFilter: GroupFileSenderFilter? {
        didSet {
            guard senderFilter != oldValue else { return }
            rebuildSections()
        }
    }
    @Published var kindFilter: FileKind? {
        didSet {
            guard kindFilter != oldValue else { return }
            rebuildSections()
        }
    }

    private var items: [GroupFileItem] = []
    private var teacherDirectory: [TeacherDirectoryEntry]?
    private let service = SUTMessageService()
    private let updates = LKUpdatesStore.shared
    private var updatesCancellable: AnyCancellable?
    private var loadTask: Task<Void, Never>?

    private static let sortKey = "group_files_sort"
    private static let groupingKey = "group_files_grouping"
    private static let refreshedAtKey = "group_files_refreshed_at"

    init() {
        restorePreferences()
        applyCachedResponse()
        rebuildSections()
        observeUpdates()
    }

    private func observeUpdates() {
        updatesCancellable = updates.changes
            .filter { $0 == .groupFiles }
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.load(trigger: .backgroundValidation)
                }
            }
    }

    var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isFiltering: Bool { kindFilter != nil }

    func loadTeacherDirectoryIfNeeded() {
        guard teacherDirectory == nil else { return }
        let teachers = DemoModeStore.isEnabled
            ? TeacherReviewsMockStore().sortedTeachers
            : TeacherDirectoryCache.loadTeachers()?.value ?? []
        teacherDirectory = teachers.compactMap { TeacherDirectoryEntry(fullName: $0.fullName, avatarURL: $0.avatarURL) }
        if !senderSuggestions.isEmpty { rebuildSections() }
    }

    var isNarrowedToNothing: Bool {
        sections.isEmpty && senderSuggestions.isEmpty && !items.isEmpty
    }

    func resetFilters() {
        searchText = ""
        kindFilter = nil
    }

    func loadInitialData() async {
        if items.isEmpty {
            await load(trigger: .initial)
        } else if await updates.shouldReload(.groupFiles) {
            await load(trigger: .backgroundValidation)
        }
    }

    func load(trigger: FetchTrigger) async {
        loadTask?.cancel()

        let task = Task { await performLoad(trigger: trigger) }
        loadTask = task
        await task.value
    }

    private func performLoad(trigger: FetchTrigger) async {
        if trigger.showsBlockingLoader && items.isEmpty {
            isLoading = true
        }
        if trigger.surfacesErrors, errorMessage != nil {
            errorMessage = nil
        }

        defer { if isLoading { isLoading = false } }

        let ticket = updates.beginLoad(.groupFiles)

        do {
            let result = try await service.fetchGroupFiles(userId: Self.storedUserId)
            guard !Task.isCancelled else { return }
            if !result.isFromCache {
                updates.finishLoad(ticket)
            }
            apply(result)
        } catch {
            guard !error.isCancellation else { return }

            if items.isEmpty {
                setErrorMessage("Не удалось загрузить файлы группы.")
            } else if trigger.surfacesErrors {
                setStaleMessage(Self.staleNotice)
            }
        }
    }

    private func apply(_ result: GroupFilesResult) {
        if let name = result.response.groupName, name != groupName {
            groupName = name
        }
        items = GroupFileItem.flatten(result.response.files)
        setErrorMessage(nil)
        setStaleMessage(result.isFromCache ? Self.staleNotice : nil)

        if !result.isFromCache {
            let now = Date()
            refreshedAt = now
            UserDefaults.standard.set(now.timeIntervalSince1970, forKey: Self.namespacedKey(Self.refreshedAtKey))
        }

        rebuildSections()
    }

    private func applyCachedResponse() {
        guard let cached = MessageCache.shared.getGroupFiles() else { return }
        groupName = cached.groupName
        items = GroupFileItem.flatten(cached.files)

        let stored = UserDefaults.standard.double(forKey: Self.namespacedKey(Self.refreshedAtKey))
        refreshedAt = stored > 0 ? Date(timeIntervalSince1970: stored) : nil
    }

    private func rebuildSections() {
        let rebuilt = GroupFilesOrganizer.sections(
            items: items,
            query: searchText,
            sender: senderFilter,
            kind: kindFilter,
            sort: sort,
            grouping: grouping
        )
        if rebuilt != sections { sections = rebuilt }

        let suggestions = senderFilter == nil
            ? GroupFileSenderFilter.suggestions(for: searchText, among: items, directory: teacherDirectory ?? [])
            : []
        if suggestions != senderSuggestions { senderSuggestions = suggestions }

        let present = Set(items.map(\.kind))
        let kinds = FileKind.allCases.filter(present.contains)
        if kinds != availableKinds { availableKinds = kinds }
        if items.isEmpty != isEmpty { isEmpty = items.isEmpty }

        let summary = makeSummaryText()
        if summary != summaryText { summaryText = summary }
    }

    private func setErrorMessage(_ value: String?) {
        if errorMessage != value { errorMessage = value }
    }

    private func setStaleMessage(_ value: String?) {
        if staleMessage != value { staleMessage = value }
    }

    private func makeSummaryText() -> String? {
        guard !items.isEmpty else { return nil }

        let visible = sections.reduce(0) { $0 + $1.items.count }
        let base = visible == items.count
            ? Self.countText(items)
            : items.contains(where: \.isLinks)
                ? "\(visible) из \(items.count)"
                : "\(visible) из \(RussianPlural.counted(items.count, "файла", "файлов", "файлов"))"

        guard let refreshedAt else { return base }
        return "\(base) · \(GroupFileDateLabel.refreshedAt(refreshedAt))"
    }

    private static func countText(_ items: [GroupFileItem]) -> String {
        let links = items.filter(\.isLinks).count
        let files = RussianPlural.counted(items.count - links, "файл", "файла", "файлов")
        guard links > 0 else { return files }
        return "\(files) · \(RussianPlural.counted(links, "ссылка", "ссылки", "ссылок"))"
    }

    private func restorePreferences() {
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: Self.sortKey), let value = GroupFilesSort(rawValue: raw) {
            sort = value
        }
        if let raw = defaults.string(forKey: Self.groupingKey), let value = GroupFilesGrouping(rawValue: raw) {
            grouping = value
        }
    }

    private static let staleNotice = "Не удалось обновить — показан сохранённый список."

    private static func namespacedKey(_ key: String) -> String {
        "\(key)_\(DemoModeStore.cacheNamespace)"
    }

    private static var storedUserId: String {
        UserDefaults.standard.string(forKey: "lastUserId") ?? ""
    }
}
