import Foundation
import Combine

@MainActor
final class TeacherScheduleStore: ObservableObject {
    @Published private(set) var lessons: [TeacherLesson]
    @Published private(set) var isLoading = false
    @Published private(set) var isRefreshing = false
    @Published var errorMessage: String?
    @Published private(set) var hasLoaded = false

    private let teacherID: Int
    private let service = TeacherDirectoryService.shared
    private let usesMockData: Bool

    init(teacherID: Int) {
        self.teacherID = teacherID

        let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        self.usesMockData = DemoModeStore.isEnabled || isPreview

        if usesMockData {
            self.lessons = []
        } else if let cachedSnapshot = TeacherScheduleCache.loadLessons(for: teacherID) {
            self.lessons = cachedSnapshot.value
            self.hasLoaded = true
        } else {
            self.lessons = []
        }
    }

    func loadSchedule(forceRefresh: Bool = false, fallbackTeacher: TeacherProfile? = nil) async {
        if usesMockData {
            if let fallbackTeacher {
                lessons = TeacherLessonsMockStore.lessons(forTeacherID: fallbackTeacher.id)
                hasLoaded = true
            }
            return
        }

        guard !isLoading, !isRefreshing else { return }

        let cachedSnapshot = TeacherScheduleCache.loadLessons(for: teacherID)
        if lessons.isEmpty, let cachedLessons = cachedSnapshot?.value {
            lessons = cachedLessons
            hasLoaded = true
        }

        let shouldFetch = forceRefresh || lessons.isEmpty || (cachedSnapshot?.isExpired ?? true)
        guard shouldFetch else { return }

        if lessons.isEmpty {
            isLoading = true
        } else {
            isRefreshing = true
        }

        defer {
            isLoading = false
            isRefreshing = false
        }

        do {
            let response = try await service.fetchTeacherSchedule(id: teacherID, startDate: Date())
            let freshLessons = TeacherScheduleAssembler.lessons(from: response)

            lessons = freshLessons
            hasLoaded = true
            TeacherScheduleCache.saveLessons(freshLessons, for: teacherID)
            errorMessage = nil
        } catch {
            guard !error.isCancellation else { return }

            if lessons.isEmpty, let cachedLessons = cachedSnapshot?.value {
                lessons = cachedLessons
            }

            errorMessage = "Не удалось обновить занятия преподавателя."
            print("[TeacherScheduleStore] Failed to load schedule for \(teacherID): \(error)")
        }
    }
}
