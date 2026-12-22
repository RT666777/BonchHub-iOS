import SwiftUI
import Combine

struct ScheduleDaySnapshot: Identifiable, Equatable {
    var id: Date { date }

    let date: Date
    let lessons: [Lesson]
    let hasExams: Bool
    let hasLessons: Bool
}

struct LessonAttendanceState: Equatable {
    let availableAttendance: AvailableLessonResponse?
    let attendanceMark: AttendanceMarkEntry?
}

@MainActor
class ScheduleViewModel: ObservableObject {
    @Published var selectedDate: Date = Date() {
        didSet {
            rebuildNextLessonCache()
        }
    }
    @Published var referenceDate: Date = Date() {
        didSet {
            rebuildWeekPresentationCache()
            rebuildNextLessonCache()
        }
    }
    @Published var lessons: [Lesson] = [] {
        didSet {
            rebuildLessonCaches()
            maybeStartInitialEntranceOnDataReady()
        }
    }
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    
    @Published var availableGroups: [FacultyGroupsResponse] = []
    @Published var selectedGroup: GroupResponse?
    @Published var isGroupSelectionPresented: Bool = false
    @Published var isChangesPresented: Bool = false
    @Published var recentGroups: [GroupResponse] = []
    @Published var favoriteGroups: [GroupResponse] = []
    let comparison = ScheduleComparisonStore()

    private(set) static var hasFinishedInitialEntrance = false
    static var hasShownDayEntranceAnimation = false
    static var hasShownHeaderEntranceAnimation = false

    private(set) var entrancePhase: ScheduleEntrancePhase {
        get { entrancePhaseSubject.value }
        set { entrancePhaseSubject.send(newValue) }
    }
    private let entrancePhaseSubject = CurrentValueSubject<ScheduleEntrancePhase, Never>(.idle)

    var entrancePhaseUpdates: AnyPublisher<ScheduleEntrancePhase, Never> {
        entrancePhaseSubject.removeDuplicates().eraseToAnyPublisher()
    }
    private static var didStartInitialEntrance = false
    private var entranceTask: Task<Void, Never>?

    private func maybeStartInitialEntranceOnDataReady() {
        guard !ScheduleViewModel.didStartInitialEntrance else { return }
        let animationsEnabled = (UserDefaults.standard.object(forKey: "isAnimationsEnabled") as? Bool) ?? true
        startInitialEntranceIfNeeded(for: selectedDate, animationsEnabled: animationsEnabled)
    }

    func startInitialEntranceIfNeeded(for day: Date, animationsEnabled: Bool) {
        guard !ScheduleViewModel.didStartInitialEntrance else { return }

        guard animationsEnabled else {
            finishInitialEntrance()
            return
        }

        let dayStart = calendar.startOfDay(for: day)
        let rowCount = entranceRowCount(for: dayStart)
        guard rowCount > 0 else {
            if isLoading {
                entrancePhase = .pending(day: dayStart)
            } else {
                finishInitialEntrance()
            }
            return
        }

        ScheduleViewModel.didStartInitialEntrance = true

        let timeline = ScheduleEntranceTimeline(day: dayStart, startedAt: Date(), rowCount: rowCount)
        entrancePhase = .running(timeline, badgesShown: false)

        entranceTask?.cancel()
        entranceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(timeline.badgesRevealOffset))
            guard !Task.isCancelled, let self else { return }
            self.entrancePhase = .running(timeline, badgesShown: true)

            try? await Task.sleep(for: .seconds(timeline.finishOffset - timeline.badgesRevealOffset))
            guard !Task.isCancelled else { return }
            self.finishInitialEntrance()
        }
    }

    private func entranceRowCount(for day: Date) -> Int {
        let layout = UserDefaults.standard.string(forKey: ScheduleLayout.storageKey)
            .flatMap(ScheduleLayout.init(rawValue:)) ?? .day

        switch layout {
        case .day:
            return (lessonsByDate[day] ?? []).count
        case .week:
            return currentWeekDaySnapshots.contains { $0.hasLessons } ? currentWeekDaySnapshots.count : 0
        }
    }

    private func finishInitialEntrance() {
        ScheduleViewModel.didStartInitialEntrance = true
        ScheduleViewModel.hasFinishedInitialEntrance = true
        entrancePhase = .finished
        NotificationCenter.default.post(name: .scheduleInitialEntranceAnimationDidFinish, object: nil)
    }
    
    @Published var weekTransitionID = UUID()
    @Published var contentTransitionID = UUID()
    @Published var transitionDirection: Edge = .trailing
    
    @Published var availableAttendances: [AvailableLessonResponse] = [] {
        didSet {
            rebuildAttendanceCache()
        }
    }
    @Published var attendanceMarks: [AttendanceMarkEntry] = [] {
        didSet {
            rebuildAttendanceCache()
        }
    }
    @Published var isMarkingAttendance: Bool = false

    var isWeekPageSelectionLocked: Bool = false
    var pinnedScheduleDay: Date?
    var dayScrollOffsets: [Date: CGFloat] = [:]
    var pendingFreeDaySkipLanding: WeekLandingDay?
    
    var attendanceTimerCancellable: AnyCancellable?
    var lifecycleCancellable: AnyCancellable?
    var demoModeCancellable: AnyCancellable?
    var attendanceUpdatesCancellable: AnyCancellable?
    var attendanceFetchTask: Task<Void, Never>?
    var attendanceMarksFetchTask: Task<Void, Never>?
    var lastAttendanceFetchAt: Date?
    let attendanceFetchCooldown: TimeInterval = 10
    var attendanceMarksWeekStart: Date? {
        didSet {
            rebuildAttendanceCache()
        }
    }
    var disabledUserScopedScheduleRequestsUserId: String?
    
    var displayedLessons: [Lesson] = []
    var lessonsByDate: [Date: [Lesson]] = [:]
    var currentWeekDaySnapshots: [ScheduleDaySnapshot] = []
    var isDisplayedWeekNotCollected = false
    private var semesterScheduleCancellable: AnyCancellable?
    var nextLessonIdCache: String?
    @Published var attendanceStateByLessonID: [String: LessonAttendanceState] = [:]
    
    let calendar = Calendar.currentRu
    let service = ScheduleService()
    let repository = ScheduleRepository()
    let fileManager = FileManager.default
    
    var loadTask: Task<Void, Never>?
    
    init() {
        restorePersistedGroupState()
        observePreferences()
        observeDemoMode()
        observeAttendanceUpdates()
        observeSemesterSchedule()

        resetToCurrentDate()
        loadGroups()
        syncGroupWithServer()
    }
    
    func groupLessonsByDate() {
        let grouped = Dictionary(grouping: displayedLessons) { lesson in
            calendar.startOfDay(for: lesson.date)
        }
        
        self.lessonsByDate = grouped.mapValues { dayLessons in
            dayLessons.sorted { lhs, rhs in
                if let lhsDate = lhs.fullStartDate, let rhsDate = rhs.fullStartDate {
                    return lhsDate < rhsDate
                }
                return lhs.number < rhs.number
            }
        }
    }
    
    private func restorePersistedGroupState() {
        if let savedId = UserDefaults.standard.string(forKey: "selectedGroupId"),
           let savedName = UserDefaults.standard.string(forKey: "selectedGroupName") {
            let group = GroupResponse(group_name: savedName, group_id: savedId)
            self.selectedGroup = group
            self.isGroupSelectionPresented = false
            
            let manager = SharedScheduleManager()
            if manager.selectedGroup?.group_id != group.group_id {
                manager.saveGroup(group)
            }
        } else {
            self.selectedGroup = nil
            SharedScheduleManager().clearGroup()
            self.isGroupSelectionPresented = true
        }
        
        if let data = UserDefaults.standard.data(forKey: "recentGroups"),
           let groups = try? JSONDecoder().decode([GroupResponse].self, from: data) {
            self.recentGroups = groups
        } else {
            self.recentGroups = []
        }

        if let data = UserDefaults.standard.data(forKey: "favoriteGroups"),
           let groups = try? JSONDecoder().decode([GroupResponse].self, from: data) {
            self.favoriteGroups = groups
        } else {
            self.favoriteGroups = []
        }
    }
    
    private func observeAttendanceUpdates() {
        attendanceUpdatesCancellable = LKUpdatesStore.shared.changes
            .filter { $0 == .attendance }
            .sink { [weak self] _ in
                guard let self, let weekStart = self.attendanceMarksWeekStart else { return }
                self.loadAttendanceMarks(for: weekStart, forceRefresh: true)
                self.fetchAvailableAttendances()
            }
    }

    private func observeSemesterSchedule() {
        semesterScheduleCancellable = SemesterScheduleStore.shared.$schedule
            .sink { [weak self] schedule in
                guard let self else { return }
                let isNotCollected = self.displayedWeekIsNotCollected(semesterSchedule: schedule)
                guard isNotCollected != self.isDisplayedWeekNotCollected else { return }
                self.objectWillChange.send()
                self.isDisplayedWeekNotCollected = isNotCollected
            }
    }

    private var preferencesCancellable: AnyCancellable?
    private func observePreferences() {
        preferencesCancellable = NotificationCenter.default.publisher(for: .accountPreferencesApplied)
            .sink { [weak self] _ in
                guard let self else { return }
                let previous = self.selectedGroup?.group_id
                self.restorePersistedGroupState()
                self.comparison.restore()
                if previous != self.selectedGroup?.group_id {
                    self.lessons = []
                    if self.selectedGroup != nil { self.loadSchedule() }
                }
            }
    }

    private func observeDemoMode() {
        demoModeCancellable = NotificationCenter.default.publisher(for: .demoModeDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                Task { @MainActor in
                    self.restorePersistedGroupState()
                    self.comparison.restore()
                    self.availableGroups = []
                    
                    if self.selectedGroup == nil {
                        self.lessons = []
                        self.errorMessage = nil
                    }
                    
                    self.loadGroups()
                    
                    if self.selectedGroup != nil {
                        self.resetToCurrentDate()
                    }
                    
                    self.fetchAvailableAttendances()
                }
            }
    }
}
