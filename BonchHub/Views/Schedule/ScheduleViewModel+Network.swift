import Foundation
import UIKit
import Combine
import SwiftUI

final class ScheduleRepository: @unchecked Sendable {
    private let service = ScheduleService()
    private let calendar = Calendar.currentRu

    func loadCachedLessons(for weekStart: Date) async -> [Lesson]? {
        SharedScheduleManager().loadSchedule(for: weekStart)
    }

    func saveLessonsToCache(_ lessons: [Lesson], for weekStart: Date) async {
        SharedScheduleManager().saveSchedule(lessons, for: weekStart)
        LessonReminderScheduler.shared.scheduleUpdate()
        CalendarSyncService.shared.scheduleUpdate()
    }

    typealias ScheduleReadyHandler = @Sendable ([Lesson]) async -> Void

    func fetchLatestLessons(
        groupId: String,
        weekStart: Date,
        onScheduleReady: ScheduleReadyHandler? = nil
    ) async throws -> [Lesson] {
        async let scheduleResult = service.fetchSchedule(group: groupId, date: weekStart)
        async let examsResult = service.fetchExams(group: groupId)
        async let sessionResult = service.fetchSession(group: groupId)

        let scheduleData = try await scheduleResult
        let processedSchedule = processScheduleResponse(scheduleData, startOfWeek: weekStart)
        await onScheduleReady?(Self.ordered(processedSchedule))

        var examsData: [ExamResponse] = []
        do {
            examsData = try await examsResult
        } catch {
            Self.logOptionalSourceFailure("get_exams", error)
        }

        var sessionData: [SessionResponse] = []
        do {
            sessionData = try await sessionResult
        } catch {
            Self.logOptionalSourceFailure("get_session", error)
        }

        let processedExams = processExamsResponse(examsData)
        let processedSession = processSessionResponse(sessionData)

        return Self.ordered(processedSchedule, processedExams, processedSession)
    }

    private static func logOptionalSourceFailure(_ endpoint: String, _ error: Error) {
        guard !error.isCancellation else { return }
        print("[Schedule] \(endpoint) не ответил, обновляем расписание без него: \(error)")
    }

    private static func ordered(_ groups: [Lesson]...) -> [Lesson] {
        var seenIDs = Set<String>()
        var merged: [Lesson] = []

        for group in groups {
            for lesson in group where seenIDs.insert(lesson.id).inserted {
                merged.append(lesson)
            }
        }

        return merged.sorted(by: Lesson.isOrderedBefore)
    }

    func prefetchNextWeekForWidget(groupId: String, currentWeekStart: Date, now: Date = Date()) async {
        guard let nextWeekStart = calendar.date(byAdding: .weekOfYear, value: 1, to: currentWeekStart) else { return }

        let cachedNextWeek = await loadCachedLessons(for: nextWeekStart)
        let weekday = calendar.component(.weekday, from: now)
        let isEndOfWeek = weekday == 6 || weekday == 7

        guard cachedNextWeek == nil || isEndOfWeek else { return }

        do {
            let scheduleData = try await service.fetchSchedule(group: groupId, date: nextWeekStart)
            let processedSchedule = Self.ordered(processScheduleResponse(scheduleData, startOfWeek: nextWeekStart))

            guard !processedSchedule.isEmpty, processedSchedule != cachedNextWeek else { return }

            await saveLessonsToCache(processedSchedule, for: nextWeekStart)
        } catch {
            print("Failed to prefetch next week: \(error)")
        }
    }

    private func processScheduleResponse(_ response: [ServerScheduleResponse], startOfWeek: Date) -> [Lesson] {
        response.flatMap { dayData -> [Lesson] in
            guard let lessonDate = calendar.date(byAdding: .day, value: dayData.day - 1, to: startOfWeek) else {
                return []
            }
            return Lesson.dayLessons(from: dayData.pairs, on: lessonDate)
        }
    }

    private func processExamsResponse(_ response: [ExamResponse]) -> [Lesson] {
        let rawLessons = response.map { Lesson(from: $0) }
        var mergedExams: [Lesson] = []

        for lesson in rawLessons {
            if let index = mergedExams.firstIndex(where: { existing in
                calendar.isDate(existing.date, inSameDayAs: lesson.date) &&
                existing.time == lesson.time &&
                existing.cleanSubjectName == lesson.cleanSubjectName &&
                existing.type == lesson.type
            }) {
                let existing = mergedExams[index]
                mergedExams[index] = existing.merged(with: lesson)
            } else {
                mergedExams.append(lesson)
            }
        }
        return mergedExams
    }

    private func processSessionResponse(_ response: [SessionResponse]) -> [Lesson] {
        let rawLessons = response.map { Lesson(from: $0) }
        var mergedSession: [Lesson] = []

        for lesson in rawLessons {
            if let index = mergedSession.firstIndex(where: { existing in
                calendar.isDate(existing.date, inSameDayAs: lesson.date) &&
                existing.time == lesson.time &&
                existing.cleanSubjectName == lesson.cleanSubjectName &&
                existing.type == lesson.type
            }) {
                let existing = mergedSession[index]
                mergedSession[index] = existing.merged(with: lesson)
            } else {
                mergedSession.append(lesson)
            }
        }
        return mergedSession
    }
}

extension ScheduleViewModel {

    func selectGroup(_ group: GroupResponse) {
        selectedGroup = group
        comparison.remove(group.group_id)

        let manager = SharedScheduleManager()
        manager.saveGroup(group)

        UserDefaults.standard.set(group.group_id, forKey: "selectedGroupId")
        UserDefaults.standard.set(group.group_name, forKey: "selectedGroupName")

        updateRecentGroups(with: group)
        loadSchedule()
        syncGroupWithServer()
    }

    private func updateRecentGroups(with group: GroupResponse) {
        var current = recentGroups
        current.removeAll { $0.group_id == group.group_id }
        current.insert(group, at: 0)

        if current.count > Self.recentGroupsStorageLimit {
            current = Array(current.prefix(Self.recentGroupsStorageLimit))
        }

        recentGroups = current

        if let data = try? JSONEncoder().encode(current) {
            UserDefaults.standard.set(data, forKey: "recentGroups")
        }
    }

    private static let recentGroupsStorageLimit = 10

    func toggleFavorite(_ group: GroupResponse) {
        var current = favoriteGroups
        if let index = current.firstIndex(where: { $0.group_id == group.group_id }) {
            current.remove(at: index)
        } else {
            current.append(group)
        }

        favoriteGroups = current

        if let data = try? JSONEncoder().encode(current) {
            UserDefaults.standard.set(data, forKey: "favoriteGroups")
        }
    }

    func loadGroups() {
        Task {
            do {
                let groups = try await service.fetchGroups()
                if groups != availableGroups {
                    availableGroups = groups
                }
            } catch {
                print(error)
            }
        }
    }

    func loadSchedule() {
        guard let groupId = selectedGroup?.group_id else {
            isGroupSelectionPresented = true
            return
        }

        loadTask?.cancel()
        if errorMessage != nil {
            errorMessage = nil
        }

        guard let startOfWeek = calendar.dateInterval(of: .weekOfYear, for: referenceDate)?.start else { return }

        loadAttendanceMarks(for: startOfWeek)
        comparison.show(weekStart: startOfWeek)

        let semesterSchedule = SemesterScheduleStore.shared
        if let groupIdValue = Int(groupId) {
            SemesterProgressStore.shared.load(groupId: groupIdValue)
            semesterSchedule.load(groupId: groupIdValue)
        }

        if !hasLessons(inWeekStarting: startOfWeek) {
            isLoading = true
        }

        loadTask = Task { [repository] in
            defer {
                if !Task.isCancelled {
                    finishLoading()
                }
            }

            let cachedLessons = await repository.loadCachedLessons(for: startOfWeek)
            guard !Task.isCancelled else { return }

            let instantLessons = cachedLessons
                ?? semesterSchedule.schedule?.lessons(forWeekContaining: startOfWeek)

            if let instantLessons {
                if !instantLessons.isEmpty, self.lessons != instantLessons {
                    self.lessons = instantLessons
                }
                finishLoading()
            }

            var onScheduleReady: ScheduleRepository.ScheduleReadyHandler?
            if !self.hasLessons(inWeekStarting: startOfWeek) {
                onScheduleReady = { [self] scheduleOnlyLessons in
                    await applyScheduleOnlyLessons(scheduleOnlyLessons)
                }
            }

            do {
                let sortedLatestLessons = try await repository.fetchLatestLessons(
                    groupId: groupId,
                    weekStart: startOfWeek,
                    onScheduleReady: onScheduleReady
                )

                guard !Task.isCancelled else { return }

                if self.lessons != sortedLatestLessons {
                    self.lessons = sortedLatestLessons
                }

                if cachedLessons != sortedLatestLessons {
                    await repository.saveLessonsToCache(sortedLatestLessons, for: startOfWeek)
                }

                semesterSchedule.recheckIfNotCollected(weekContaining: startOfWeek)

                await repository.prefetchNextWeekForWidget(groupId: groupId, currentWeekStart: startOfWeek)
            } catch {
                if lessons.isEmpty, !Task.isCancelled, !error.isCancellation {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    func applyScheduleOnlyLessons(_ scheduleOnlyLessons: [Lesson]) {
        guard !Task.isCancelled else { return }

        if lessons != scheduleOnlyLessons {
            lessons = scheduleOnlyLessons
        }
        finishLoading()
    }

    private func finishLoading() {
        if isLoading {
            isLoading = false
        }
    }

    func syncGroupWithServer() {
        AccountPreferencesStore.shared.localPreferencesDidChange()
    }

    func getAvailableAttendance(for lesson: Lesson) -> AvailableLessonResponse? {
        attendanceStateByLessonID[lesson.id]?.availableAttendance
            ?? resolvedAvailableAttendance(for: lesson, attendanceMark: attendanceMark(for: lesson))
    }

    func attendanceMark(for lesson: Lesson) -> AttendanceMarkEntry? {
        if let cachedState = attendanceStateByLessonID[lesson.id] {
            return cachedState.attendanceMark
        }

        return resolvedAttendanceMark(for: lesson)
    }

    func attendanceState(for lesson: Lesson) -> LessonAttendanceState {
        attendanceStateByLessonID[lesson.id] ?? {
            let mark = resolvedAttendanceMark(for: lesson)
            return LessonAttendanceState(
                availableAttendance: resolvedAvailableAttendance(for: lesson, attendanceMark: mark),
                attendanceMark: mark
            )
        }()
    }

    func rebuildAttendanceCache() {

        guard !displayedLessons.isEmpty else {
            publishAttendanceStates([:])
            return
        }

        var nextCache: [String: LessonAttendanceState] = [:]
        nextCache.reserveCapacity(displayedLessons.count)

        for lesson in displayedLessons {
            let mark = resolvedAttendanceMark(for: lesson)
            nextCache[lesson.id] = LessonAttendanceState(
                availableAttendance: resolvedAvailableAttendance(for: lesson, attendanceMark: mark),
                attendanceMark: mark
            )
        }

        publishAttendanceStates(nextCache)
    }

    private func publishAttendanceStates(_ states: [String: LessonAttendanceState]) {
        if states != attendanceStateByLessonID {
            attendanceStateByLessonID = states
        }
    }

    private func resolvedAvailableAttendance(for lesson: Lesson, attendanceMark: AttendanceMarkEntry?) -> AvailableLessonResponse? {
        guard attendanceMark == nil else { return nil }
        guard Calendar.currentRu.isDateInToday(lesson.date) else { return nil }

        let lessonTime = normalizedAttendanceTime(lesson.time)

        return availableAttendances.first { attendance in
            let isTimeMatch = normalizedAttendanceTime(attendance.time) == lessonTime
            let isSubjectMatch = lesson.subject.localizedCaseInsensitiveContains(attendance.subject) ||
                                 attendance.subject.localizedCaseInsensitiveContains(lesson.subject)

            return isTimeMatch && isSubjectMatch
        }
    }

    private func resolvedAttendanceMark(for lesson: Lesson) -> AttendanceMarkEntry? {
        guard let attendanceMarksWeekStart else { return nil }
        guard calendar.isDate(lesson.date, equalTo: attendanceMarksWeekStart, toGranularity: .weekOfYear) else {
            return nil
        }

        let lessonTime = normalizedAttendanceTime(lesson.time)
        let lessonSubject = normalizedAttendanceSubject(lesson.cleanSubjectName)

        let candidates = attendanceMarks.compactMap { mark -> (AttendanceMarkEntry, Int)? in
            guard let markDate = mark.lessonDateValue,
                  calendar.isDate(markDate, inSameDayAs: lesson.date) else {
                return nil
            }

            let markTime = normalizedAttendanceTime(mark.lesson_time)
            guard !markTime.isEmpty, markTime == lessonTime else { return nil }

            let markSubject = normalizedAttendanceSubject(mark.subject)
            let score: Int

            if markSubject == lessonSubject {
                score = 3
            } else if markSubject.contains(lessonSubject) || lessonSubject.contains(markSubject) {
                score = 2
            } else {
                score = 0
            }

            return score > 0 ? (mark, score) : nil
        }

        return candidates
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 {
                    return lhs.1 > rhs.1
                }
                return (lhs.0.markedAtValue ?? .distantPast) > (rhs.0.markedAtValue ?? .distantPast)
            }
            .first?
            .0
    }

    func startScreenAutoRefresh() {
        fetchAvailableAttendances()

        attendanceTimerCancellable = Timer.publish(every: 60, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.handleScreenRefreshTick()
            }

        lifecycleCancellable = NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.fetchAvailableAttendances()
            }
    }

    func stopScreenAutoRefresh() {
        attendanceTimerCancellable?.cancel()
        lifecycleCancellable?.cancel()
    }

    private func handleScreenRefreshTick() {
        fetchAvailableAttendances()
        refreshNextLessonHighlight()
    }

    func loadAttendanceMarks(for weekStart: Date, forceRefresh: Bool = false) {
        guard let userId = currentAuthenticatedScheduleUserId(),
              let weekStartKey = weekStartString(for: weekStart) else {
            attendanceMarks = []
            attendanceMarksWeekStart = nil
            return
        }

        let normalizedWeekStart = calendar.startOfDay(for: weekStart)
        attendanceMarksWeekStart = normalizedWeekStart

        if let cached = AttendanceMarksCache.load(for: userId, weekStart: weekStartKey) {
            let validatedMarks = validatedAttendanceMarks(
                cached.value,
                responseWeekStart: weekStartKey,
                expectedWeekStart: normalizedWeekStart
            )

            if validatedMarks != attendanceMarks {
                attendanceMarks = validatedMarks
            }

            if !forceRefresh && !cached.isExpired {
                return
            }
        } else if !attendanceMarks.isEmpty {
            attendanceMarks = []
        }

        attendanceMarksFetchTask?.cancel()
        attendanceMarksFetchTask = Task { [weak self] in
            guard let self else { return }

            defer {
                Task { @MainActor in
                    self.attendanceMarksFetchTask = nil
                }
            }

            do {
                let response = try await service.fetchAttendanceMarksWeek(userId: userId, weekStart: normalizedWeekStart)
                let validatedMarks = self.validatedAttendanceMarks(
                    response.marks,
                    responseWeekStart: response.week_start,
                    expectedWeekStart: normalizedWeekStart
                )

                AttendanceMarksCache.save(validatedMarks, for: userId, weekStart: weekStartKey)

                await MainActor.run {
                    guard self.attendanceMarksWeekStart == normalizedWeekStart else { return }

                    if self.attendanceMarks != validatedMarks {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            self.attendanceMarks = validatedMarks
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    self.disableUserScopedScheduleRequestsIfNeeded(error, userId: userId)
                }
                print("Ошибка получения отметок за неделю: \(error)")
            }
        }
    }

    func fetchAvailableAttendances() {
        guard let userId = currentAuthenticatedScheduleUserId() else { return }
        guard attendanceFetchTask == nil else { return }

        if let lastAttendanceFetchAt,
           Date().timeIntervalSince(lastAttendanceFetchAt) < attendanceFetchCooldown {
            return
        }

        lastAttendanceFetchAt = Date()

        attendanceFetchTask = Task { [weak self] in
            guard let self else { return }

            do {
                let attendances = try await service.fetchAvailableAttendances(userId: userId)
                await MainActor.run {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
                        self.availableAttendances = attendances
                    }
                    self.attendanceFetchTask = nil
                }
            } catch {
                await MainActor.run {
                    self.disableUserScopedScheduleRequestsIfNeeded(error, userId: userId)
                }
                print("Ошибка получения доступных отметок: \(error)")
                await MainActor.run {
                    self.attendanceFetchTask = nil
                }
            }
        }
    }

    func markAttendance(for lesson: Lesson, attendance: AvailableLessonResponse) async {

        guard let userId = currentAuthenticatedScheduleUserId() else { return }

        await MainActor.run {
            withAnimation(.easeInOut(duration: 0.2)) { self.isMarkingAttendance = true }
        }

        do {
            let response = try await service.markManualAttendance(
                userId: userId,
                raspId: attendance.rasp_id,
                weekId: attendance.week_id
            )
            if response.success {
                await MainActor.run {
                    let newMark = AttendanceMarkEntry(
                        rasp_id: attendance.rasp_id,
                        week_id: attendance.week_id,
                        subject: lesson.cleanSubjectName,
                        lesson_time: lesson.time,
                        lesson_date: Formatters.serverDate.string(from: lesson.date),
                        mark_type: "manual",
                        marked_at: response.time
                    )

                    withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
                        self.availableAttendances.removeAll { attendance in
                            attendance.rasp_id == newMark.rasp_id && attendance.week_id == newMark.week_id
                        }

                        let updatedMarks = self.validatedAttendanceMarks(
                            self.attendanceMarks + [newMark],
                            responseWeekStart: self.weekStartString(for: lesson.date),
                            expectedWeekStart: self.attendanceMarksWeekStart ?? lesson.date
                        )
                        self.attendanceMarks = updatedMarks
                    }

                    if let weekStartKey = self.weekStartString(for: lesson.date) {
                        AttendanceMarksCache.save(self.attendanceMarks, for: userId, weekStart: weekStartKey)
                    }
                }
            }
        } catch {
            disableUserScopedScheduleRequestsIfNeeded(error, userId: userId)
            print("Ошибка при отметке: \(error)")
        }

        await MainActor.run {
            withAnimation(.easeInOut(duration: 0.2)) { self.isMarkingAttendance = false }
        }
    }

    private func validatedAttendanceMarks(
        _ marks: [AttendanceMarkEntry],
        responseWeekStart: String?,
        expectedWeekStart: Date
    ) -> [AttendanceMarkEntry] {
        guard let expectedWeekStartKey = weekStartString(for: expectedWeekStart) else {
            return []
        }

        if let responseWeekStart, responseWeekStart != expectedWeekStartKey {
            return []
        }

        var deduplicated: [String: AttendanceMarkEntry] = [:]

        for mark in marks {
            guard let lessonDate = mark.lessonDateValue else { continue }
            guard calendar.isDate(lessonDate, equalTo: expectedWeekStart, toGranularity: .weekOfYear) else {
                continue
            }

            let normalizedSubject = normalizedAttendanceSubject(mark.subject)
            let normalizedTime = normalizedAttendanceTime(mark.lesson_time)

            guard !normalizedSubject.isEmpty, !normalizedTime.isEmpty else { continue }

            let dayKey = dayKey(for: lessonDate)
            let deduplicationKey = "\(dayKey)|\(normalizedTime)|\(normalizedSubject)"

            if let existing = deduplicated[deduplicationKey],
               (existing.markedAtValue ?? .distantPast) > (mark.markedAtValue ?? .distantPast) {
                continue
            }

            deduplicated[deduplicationKey] = mark
        }

        return deduplicated.values.sorted { lhs, rhs in
            let leftDate = lhs.lessonDateValue ?? .distantPast
            let rightDate = rhs.lessonDateValue ?? .distantPast

            if leftDate != rightDate {
                return leftDate < rightDate
            }

            let leftTime = normalizedAttendanceTime(lhs.lesson_time)
            let rightTime = normalizedAttendanceTime(rhs.lesson_time)
            if leftTime != rightTime {
                return leftTime < rightTime
            }

            return lhs.subject < rhs.subject
        }
    }

    private func normalizedAttendanceSubject(_ value: String) -> String {
        let baseValue = value.components(separatedBy: "(").first ?? value
        return baseValue
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "ru_RU"))
            .lowercased()
            .replacingOccurrences(of: "ё", with: "е")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()
    }

    private func normalizedAttendanceTime(_ value: String) -> String {
        let compact = value
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-")

        guard let regex = Self.attendanceTimeRangeRegex,
              let match = regex.firstMatch(in: compact, range: NSRange(compact.startIndex..., in: compact)),
              match.numberOfRanges == 5 else {
            return compact
        }

        let parts = (1...4).compactMap { index -> Int? in
            Range(match.range(at: index), in: compact).flatMap { Int(compact[$0]) }
        }
        guard parts.count == 4 else { return compact }

        return String(format: "%02d:%02d-%02d:%02d", parts[0], parts[1], parts[2], parts[3])
    }

    private static let attendanceTimeRangeRegex = try? NSRegularExpression(
        pattern: #"(\d{1,2})[:.](\d{2})-(\d{1,2})[:.](\d{2})"#
    )

    private func dayKey(for date: Date) -> String {
        Formatters.serverDate.string(from: date)
    }

    private func currentAuthenticatedScheduleUserId() -> String? {
        guard APIClient.shared.hasAuthenticatedSession,
              let userId = APIClient.shared.authenticatedUserId?.trimmingCharacters(in: .whitespacesAndNewlines),
              !userId.isEmpty,
              disabledUserScopedScheduleRequestsUserId != userId else {
            return nil
        }

        return userId
    }

    private func disableUserScopedScheduleRequestsIfNeeded(_ error: Error, userId: String) {
        guard let apiError = error as? APIClientError else { return }

        switch apiError.statusCode {
        case 403, 404:
            disabledUserScopedScheduleRequestsUserId = userId
            attendanceFetchTask?.cancel()
            attendanceFetchTask = nil
            attendanceMarksFetchTask?.cancel()
            attendanceMarksFetchTask = nil
            availableAttendances = []
            attendanceMarks = []
        default:
            break
        }
    }
}
