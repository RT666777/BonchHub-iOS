import Foundation
import Combine

@MainActor
final class TeacherDirectoryStore: ObservableObject {
    @Published private(set) var teachers: [TeacherProfile] {
        didSet {
            guard !isApplyingDetails else { return }
            revision &+= 1
        }
    }

    private(set) var revision = 0
    private var isApplyingDetails = false
    @Published private(set) var isLoading = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var loadingTeacherIDs: Set<Int> = []
    @Published var errorMessage: String?
    
    private let service = TeacherDirectoryService.shared
    private let usesMockData: Bool

    private static var didRevalidateAvatarsThisSession = false

    init() {
        let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        self.usesMockData = DemoModeStore.isEnabled || isPreview
        
        if usesMockData {
            let ownReviews = DemoTeacherReviewAuthoring.shared.reviewsByTeacher
            self.teachers = TeacherReviewsMockStore().sortedTeachers.map { teacher in
                guard let review = ownReviews[teacher.id] else { return teacher }
                return teacher.applyingOwnReview(Self.listReview(from: review), previousRating: nil)
            }
        } else if let cachedTeachers = TeacherDirectoryCache.loadTeachers()?.value {
            self.teachers = cachedTeachers
        } else {
            self.teachers = []
        }
    }
    
    var isDemo: Bool {
        usesMockData
    }

    var reviewAuthoring: any TeacherReviewAuthoring {
        usesMockData ? DemoTeacherReviewAuthoring.shared : RemoteTeacherReviewAuthoring()
    }
    
    func teacher(with id: TeacherProfile.ID) -> TeacherProfile? {
        teachers.first { $0.id == id }
    }
    
    func isLoadingDetails(for id: TeacherProfile.ID) -> Bool {
        loadingTeacherIDs.contains(id)
    }
    
    func loadTeachers(forceRefresh: Bool = false) async {
        guard !usesMockData else { return }
        guard !isLoading, !isRefreshing else { return }
        
        let cachedSnapshot = TeacherDirectoryCache.loadTeachers()
        
        if teachers.isEmpty, let cachedTeachers = cachedSnapshot?.value {
            teachers = cachedTeachers
        }
        
        let shouldFetch = forceRefresh || teachers.isEmpty || (cachedSnapshot?.isExpired ?? true)
        guard shouldFetch else {
            revalidateAvatarsIfNeeded()
            return
        }

        if teachers.isEmpty {
            isLoading = true
        } else {
            isRefreshing = true
        }

        defer {
            isLoading = false
            isRefreshing = false
        }

        do {
            let freshTeachers = try await service.fetchTeachers()
            if forceRefresh {
                TeacherDirectoryCache.removeAllTeacherDetails()
                teachers = freshTeachers
            } else {
                teachers = mergeCurrentDetails(into: freshTeachers)
            }
            TeacherDirectoryCache.saveTeachers(teachers)
            Self.didRevalidateAvatarsThisSession = true
            errorMessage = nil
        } catch {
            guard !error.isCancellation else { return }
            if teachers.isEmpty, let cachedTeachers = cachedSnapshot?.value {
                teachers = cachedTeachers
            }
            errorMessage = "Не удалось обновить список преподавателей."
            print("[TeacherDirectoryStore] Failed to load teachers: \(error)")
        }
    }
    
    private func revalidateAvatarsIfNeeded() {
        guard !usesMockData, !Self.didRevalidateAvatarsThisSession else { return }
        guard !isLoading, !isRefreshing else { return }
        guard teachers.contains(where: { $0.avatarURL == nil }) else {
            Self.didRevalidateAvatarsThisSession = true
            return
        }

        Self.didRevalidateAvatarsThisSession = true
        Task { [weak self] in
            await self?.refreshSummariesSilently()
        }
    }

    private func refreshSummariesSilently() async {
        guard !isLoading, !isRefreshing else { return }
        do {
            let freshTeachers = try await service.fetchTeachers()
            teachers = mergeCurrentDetails(into: freshTeachers)
            TeacherDirectoryCache.saveTeachers(teachers)
        } catch {
            if !error.isCancellation {
                Self.didRevalidateAvatarsThisSession = false
                print("[TeacherDirectoryStore] Silent avatar revalidation failed: \(error)")
            }
        }
    }

    func loadTeacherDetails(id: TeacherProfile.ID, forceRefresh: Bool = false) async {
        guard !usesMockData else { return }
        guard !loadingTeacherIDs.contains(id) else { return }
        
        loadingTeacherIDs.insert(id)
        defer { loadingTeacherIDs.remove(id) }

        let cachedDetails = await Task.detached(priority: .userInitiated) {
            TeacherDirectoryCache.loadTeacherDetails(for: id)
        }.value
        if let cachedDetails {
            applyTeacher(cachedDetails.value)
        }

        do {
            let detailedTeacher = try await service.fetchTeacherDetails(id: id)
            let summaryChanged = applyTeacher(detailedTeacher)
            TeacherDirectoryCache.saveTeacherDetails(detailedTeacher)
            if summaryChanged {
                TeacherDirectoryCache.saveTeachers(teachers)
            }
            errorMessage = nil
        } catch {
            guard !error.isCancellation else { return }
            errorMessage = teacher(with: id)?.hasLoadedDetails == true ? nil : "Не удалось загрузить отзывы преподавателя."
            print("[TeacherDirectoryStore] Failed to load details for \(id): \(error)")
        }
    }
    
    @discardableResult
    private func applyTeacher(_ updatedTeacher: TeacherProfile) -> Bool {
        guard let index = teachers.firstIndex(where: { $0.id == updatedTeacher.id }) else {
            teachers.append(updatedTeacher)
            return true
        }
        let current = teachers[index]
        guard current != updatedTeacher else { return false }

        let summaryChanged = current.summarySnapshot != updatedTeacher.summarySnapshot
        let rowChanged = summaryChanged
            || current.averageRating != updatedTeacher.averageRating
            || current.reviewCount != updatedTeacher.reviewCount
        isApplyingDetails = !rowChanged
        teachers[index] = updatedTeacher
        isApplyingDetails = false
        return summaryChanged
    }
    
    private func mergeCurrentDetails(into freshTeachers: [TeacherProfile]) -> [TeacherProfile] {
        let currentTeachers = Dictionary(uniqueKeysWithValues: teachers.map { ($0.id, $0) })
        
        return freshTeachers.map { teacher in
            guard let currentTeacher = currentTeachers[teacher.id], currentTeacher.hasLoadedDetails else {
                return teacher
            }
            
            return currentTeacher.updatingSummary(from: teacher)
        }
    }

    func applyOwnReviewChange(
        teacherID: TeacherProfile.ID,
        from old: OwnTeacherReview?,
        to new: OwnTeacherReview?
    ) {
        guard let index = teachers.firstIndex(where: { $0.id == teacherID }) else { return }
        var teacher = teachers[index]

        if let old, old.id != new?.id {
            teacher = teacher.removingReview(id: old.id, rating: old.content.rating)
        }
        if let new {
            let previousRating = old?.id == new.id ? old?.content.rating : nil
            teacher = teacher.applyingOwnReview(Self.listReview(from: new), previousRating: previousRating)
        }
        teachers[index] = teacher

        guard !usesMockData else { return }
        TeacherDirectoryCache.saveTeacherDetails(teacher)
        TeacherDirectoryCache.saveTeachers(teachers)
        Task { [weak self] in
            await self?.loadTeacherDetails(id: teacherID, forceRefresh: true)
        }
    }

    private static func listReview(from review: OwnTeacherReview) -> TeacherReview {
        review.listReview.sanitizedPreview(teacherID: review.teacherID) { key, fullText in
            TeacherReviewTextCache.saveText(fullText, forKey: key)
        }
    }
}
