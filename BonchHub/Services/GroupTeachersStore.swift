import Foundation
import Combine

@MainActor
final class GroupTeachersStore: ObservableObject {
    struct SelectedGroup: Equatable {
        let id: Int
        let name: String?
    }

    @Published private(set) var links: [Int: GroupTeacherLink] = [:] {
        didSet { revision &+= 1 }
    }

    private(set) var revision = 0

    @Published private(set) var group: SelectedGroup?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    @Published private(set) var hasLoadedOnce = false

    private let service = TeacherDirectoryService.shared
    private let usesMockData: Bool

    init() {
        let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        self.usesMockData = DemoModeStore.isEnabled || isPreview
        self.group = Self.selectedGroup()
    }

    var hasSelectedGroup: Bool {
        group != nil
    }

    func link(for teacherID: TeacherProfile.ID) -> GroupTeacherLink? {
        links[teacherID]
    }

    func load(forceRefresh: Bool = false) async {
        applySelectedGroup(Self.selectedGroup())
        guard let group else { return }

        if usesMockData {
            links = Self.demoLinks()
            hasLoadedOnce = true
            return
        }

        let cachedSnapshot = TeacherDirectoryCache.loadGroupTeachers(for: group.id)

        if links.isEmpty, let cachedLinks = cachedSnapshot?.value {
            links = Self.indexed(cachedLinks)
        }

        let shouldFetch = forceRefresh || links.isEmpty || (cachedSnapshot?.isExpired ?? true)
        guard shouldFetch, !isLoading else {
            hasLoadedOnce = true
            return
        }

        isLoading = true
        defer {
            isLoading = false
            hasLoadedOnce = true
        }

        do {
            let freshLinks = try await service.fetchGroupTeachers(groupID: group.id)
            links = Self.indexed(freshLinks)
            TeacherDirectoryCache.saveGroupTeachers(freshLinks, for: group.id)
            errorMessage = nil
        } catch {
            guard !error.isCancellation else { return }
            errorMessage = "Не удалось обновить преподавателей группы."
            print("[GroupTeachersStore] Failed to load teachers for group \(group.id): \(error)")
        }
    }

    private func applySelectedGroup(_ selected: SelectedGroup?) {
        guard selected?.id != group?.id else {
            group = selected
            return
        }

        group = selected
        links = [:]
        errorMessage = nil
        hasLoadedOnce = false
    }

    private static func selectedGroup() -> SelectedGroup? {
        let defaults = UserDefaults.standard
        guard let rawID = defaults.string(forKey: "selectedGroupId"),
              let id = Int(rawID) else {
            return nil
        }

        let name = defaults.string(forKey: "selectedGroupName")?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return SelectedGroup(id: id, name: name?.isEmpty == false ? name : nil)
    }

    private static func indexed(_ links: [GroupTeacherLink]) -> [Int: GroupTeacherLink] {
        Dictionary(links.map { ($0.teacherID, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private static func demoLinks() -> [Int: GroupTeacherLink] {
        let teacherIDsByShortName = Dictionary(
            TeacherReviewsMockStore().teachers.compactMap { teacher -> (String, Int)? in
                guard let shortName = teacher.shortName else { return nil }
                return (shortName, teacher.id)
            },
            uniquingKeysWith: { first, _ in first }
        )

        var subjects: [Int: [String]] = [:]
        var lessonCounts: [Int: Int] = [:]

        for day in DemoDataFactory.scheduleResponse() {
            for pair in day.pairs {
                guard let teacherID = teacherIDsByShortName[pair.teacher] else { continue }

                lessonCounts[teacherID, default: 0] += 1
                if !subjects[teacherID, default: []].contains(pair.subject) {
                    subjects[teacherID, default: []].append(pair.subject)
                }
            }
        }

        return lessonCounts.reduce(into: [:]) { result, entry in
            result[entry.key] = GroupTeacherLink(
                teacherID: entry.key,
                subjects: subjects[entry.key] ?? [],
                lessonCount: entry.value
            )
        }
    }
}
