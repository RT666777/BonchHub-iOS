import Combine
import Foundation

enum SemesterProgressCache {
    static let refreshAfter: TimeInterval = 60 * 60 * 6

    static let disk = SemesterSnapshotCache<SemesterProgressResponse>(filePrefix: "semester_progress")
}

@MainActor
final class SemesterProgressStore: ObservableObject {
    static let shared = SemesterProgressStore()

    @Published private(set) var map: SubjectCourseMap?
    @Published private(set) var isLoading = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var errorMessage: String?

    private(set) var groupId: Int?
    private var loadTask: Task<Void, Never>?
    private let service = SemesterProgressService()

    private init() {}

    func load(groupId: Int, forceRefresh: Bool = false) {
        if self.groupId != groupId {
            self.groupId = groupId
            map = nil
            errorMessage = nil
        }

        let cached = SemesterProgressCache.disk.load(forGroup: groupId)
        if let cached, map == nil {
            adopt(cached.value)
        }

        let needsRefresh = cached.map { $0.age() >= SemesterProgressCache.refreshAfter } ?? true
        guard forceRefresh || needsRefresh else { return }
        guard loadTask == nil else { return }

        let hasSomethingToShow = map != nil
        if hasSomethingToShow {
            isRefreshing = true
        } else {
            isLoading = true
        }

        loadTask = Task { [service] in
            defer {
                loadTask = nil
                isLoading = false
                isRefreshing = false
            }

            do {
                let response = try await service.fetchSemesterProgress(groupId: groupId)
                guard !Task.isCancelled, self.groupId == groupId else { return }

                SemesterProgressCache.disk.save(response, forGroup: groupId)
                adopt(response)
                errorMessage = nil
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                if map == nil {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func adopt(_ response: SemesterProgressResponse) {
        map = SubjectCourseMap(response: response)
    }

    func standing(for lesson: Lesson) -> SubjectCourseStanding? {
        map?.standing(for: lesson)
    }
}
