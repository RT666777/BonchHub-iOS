import Foundation
import Combine

@MainActor
final class StudyPlanViewModel: ObservableObject {
    enum FetchTrigger {
        case initial
        case backgroundValidation
        case pullToRefresh

        var shouldShowBlockingLoader: Bool { self == .initial }
        var shouldSurfaceErrors: Bool { self != .backgroundValidation }
    }

    @Published private(set) var semesters: [StudyPlanSemester] = []
    @Published var courseFilter: StudyPlanCourseFilter = .all
    @Published var controlFilter: StudyPlanControlFilter = .any
    @Published var searchText = ""
    @Published var isCached = false
    @Published var updatedAt: Date?
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let userId: String
    private let service = StudyPlanService()
    private let updates = LKUpdatesStore.shared
    private var updatesCancellable: AnyCancellable?
    private var termCancellable: AnyCancellable?
    @Published private(set) var currentTerm: SemesterTerm?
    private let cacheNamespace = DemoModeStore.cacheNamespace
    private var cacheKey: String { "study_plan_cache_\(cacheNamespace)_\(userId)" }
    private var hasResolvedCourseFilter = false

    let position: StudyPlanPosition?

    init(userId: String, position: StudyPlanPosition? = .stored()) {
        self.userId = userId
        self.position = position
        loadFromCache()
        observeUpdates()
        termCancellable = SemesterProgressStore.shared.$map
            .map { $0?.term }
            .removeDuplicates()
            .sink { [weak self] term in self?.currentTerm = term }
    }

    private func observeUpdates() {
        updatesCancellable = updates.changes
            .filter { $0 == .studyPlan }
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.load(trigger: .backgroundValidation)
                }
            }
    }

    func loadInitialData() async {
        if semesters.isEmpty {
            await load(trigger: .initial)
        } else if await updates.shouldReload(.studyPlan) {
            await load(trigger: .backgroundValidation)
        }
    }

    func load(trigger: FetchTrigger = .backgroundValidation) async {
        guard !userId.isEmpty else {
            errorMessage = "Не найден user_id для загрузки учебного плана."
            return
        }

        if trigger.shouldShowBlockingLoader && semesters.isEmpty {
            isLoading = true
        }

        if trigger.shouldSurfaceErrors {
            errorMessage = nil
        }

        defer { isLoading = false }

        do {
            let response = try await updates.track(.studyPlan) {
                try await service.fetchStudyPlan(userId: userId)
            }
            apply(response)
            saveToCache(response)
        } catch {
            if trigger.shouldSurfaceErrors && semesters.isEmpty {
                errorMessage = "Не удалось загрузить учебный план: \(error.localizedDescription)"
            }
        }
    }

    private func apply(_ response: StudyPlanResponse) {
        semesters = response.semesters.sorted { ($0.course, $0.semester) < ($1.course, $1.semester) }
        isCached = response.isCached
        updatedAt = Self.parseDate(response.updatedAt)
        reconcileCourseFilter()
    }

    private func reconcileCourseFilter() {
        let available = courses
        guard !available.isEmpty else { return }

        if !hasResolvedCourseFilter {
            hasResolvedCourseFilter = true
            if available.count > 1, let course = position?.course, available.contains(course) {
                courseFilter = .course(course)
            } else {
                courseFilter = .all
            }
        } else if case .course(let course) = courseFilter, !available.contains(course) {
            courseFilter = .all
        }
    }

    var courses: [Int] {
        Array(Set(semesters.map(\.course))).sorted()
    }

    var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var visibleSemesters: [StudyPlanSemester] {
        let query = self.query
        let controlFilter = self.controlFilter
        return semesters
            .filter(courseFilter.includes)
            .map { semester in
                semester.filtered { subject in
                    controlFilter.matches(subject) && (query.isEmpty || subject.matches(query: query))
                }
            }
            .filter { !$0.subjects.isEmpty }
    }

    var progress: StudyPlanProgress? {
        guard let position, hasCurrentSemester else { return nil }
        let scope = semesters.filter(courseFilter.includes)
        guard !scope.isEmpty else { return nil }
        let fraction = currentTerm.flatMap { StudyPlanProgress.elapsedFraction(of: $0, on: Date()) }
        return StudyPlanProgress(semesters: scope, position: position, currentFraction: fraction)
    }

    private var hasCurrentSemester: Bool {
        guard let position else { return false }
        return semesters.contains { $0.course == position.course && $0.semester == position.semester }
    }

    func stage(of semester: StudyPlanSemester) -> StudyPlanSemesterStage? {
        guard let position, hasCurrentSemester else { return nil }
        return position.stage(of: semester)
    }

    var summaryTitle: String {
        let scope: String
        switch courseFilter {
        case .all: scope = "Весь план"
        case .course(let course): scope = "\(course) курс"
        }
        guard controlFilter != .any else { return scope }
        return "\(scope) · \(controlFilter.title)"
    }

    func title(of semester: StudyPlanSemester) -> String {
        switch courseFilter {
        case .all: return semester.title
        case .course: return "\(semester.semester) семестр"
        }
    }

    var freshnessText: String? {
        guard let updatedAt else { return nil }
        let prefix = isCached ? "Данные группы обновлены" : "Обновлено"
        return "\(prefix): \(Self.freshnessFormatter.string(from: updatedAt))"
    }

    private static let freshnessFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "d MMMM, HH:mm"
        return formatter
    }()

    private static func parseDate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: raw) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: raw) { return date }
        let fallback = DateFormatter()
        fallback.locale = Locale(identifier: "en_US_POSIX")
        fallback.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return fallback.date(from: raw)
    }

    private func loadFromCache() {
        guard let data = UserDefaults.standard.data(forKey: cacheKey),
              let response = try? JSONDecoder().decode(StudyPlanResponse.self, from: data) else {
            return
        }
        apply(response)
    }

    private func saveToCache(_ response: StudyPlanResponse) {
        if let data = try? JSONEncoder().encode(response) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }
}
