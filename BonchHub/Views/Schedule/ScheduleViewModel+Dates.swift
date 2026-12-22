import Foundation
import SwiftUI
import Combine

extension ScheduleViewModel {
    
    static let scheduleDaysPerWeek = 6

    var currentWeekDates: [Date] {
        guard let weekRange = calendar.dateInterval(of: .weekOfYear, for: referenceDate) else { return [] }
        let start = weekRange.start
        return (0..<Self.scheduleDaysPerWeek).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }
    
    var nextLessonId: String? {
        nextLessonIdCache
    }
    
    var nextLessonDate: Date? {
        let now = Date()
        guard calendar.isDate(selectedDate, equalTo: now, toGranularity: .weekOfYear) else {
            return nil
        }
        
        return displayedLessons
            .compactMap { $0.fullStartDate }
            .filter { $0 > now }
            .min()
    }
    
    func hasExams(on date: Date) -> Bool {
        let startOfDay = calendar.startOfDay(for: date)
        return currentWeekDaySnapshots.first { $0.date == startOfDay }?.hasExams
            ?? lessons(for: startOfDay).contains { $0.type.isAssessment }
    }
    
    func resetToCurrentDate() {
        let today = calendar.startOfDay(for: normalizedScheduleDate(Date()))
        let isSameWeek = calendar.isDate(referenceDate, equalTo: today, toGranularity: .weekOfYear)
        pinnedScheduleDay = today
        pendingFreeDaySkipLanding = nil

        if isSameWeek, calendar.isDate(selectedDate, inSameDayAs: today) {
            if selectedDate != today {
                selectedDate = today
            }
            loadSchedule()
            return
        }

        if isSameWeek {
            referenceDate = today
            selectedDate = today
        } else {
            isWeekPageSelectionLocked = true

            transitionDirection = today > referenceDate ? .trailing : .leading

            withAnimation(.easeInOut(duration: 0.25)) {
                self.weekTransitionID = UUID()
                self.contentTransitionID = UUID()
                self.referenceDate = today
                self.selectedDate = today
            }

            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(450))
                self.isWeekPageSelectionLocked = false
            }
        }

        loadSchedule()
    }
    
    enum WeekLandingDay {
        case first
        case last
    }

    func changeWeek(by value: Int, landingOn landingDay: WeekLandingDay = .first, skipsFreeDays: Bool = false) {
        self.transitionDirection = value > 0 ? .trailing : .leading
        isWeekPageSelectionLocked = true

        guard let newReferenceDate = calendar.date(byAdding: .weekOfYear, value: value, to: referenceDate),
              let startOfWeek = calendar.dateInterval(of: .weekOfYear, for: newReferenceDate)?.start else {
            isWeekPageSelectionLocked = false
            return
        }

        let landingDayOffset: Int
        switch landingDay {
        case .first: landingDayOffset = 0
        case .last: landingDayOffset = Self.scheduleDaysPerWeek - 1
        }

        var targetDate = calendar.date(byAdding: .day, value: landingDayOffset, to: startOfWeek) ?? startOfWeek
        pendingFreeDaySkipLanding = nil

        if skipsFreeDays {
            let weekDates = (0..<Self.scheduleDaysPerWeek).compactMap {
                calendar.date(byAdding: .day, value: $0, to: startOfWeek)
            }
            let lessonDays = weekDates.filter(hasVisibleLessons(on:))
            if let landing = landingDay == .first ? lessonDays.first : lessonDays.last {
                targetDate = landing
            } else {
                pendingFreeDaySkipLanding = landingDay
            }
        }

        pinnedScheduleDay = calendar.startOfDay(for: targetDate)

        withAnimation(.easeInOut(duration: 0.25)) {
            weekTransitionID = UUID()
            contentTransitionID = UUID()
            referenceDate = newReferenceDate
            selectedDate = targetDate
        }

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            self.isWeekPageSelectionLocked = false
        }

        loadSchedule()
    }
    
    func jumpToDate(_ date: Date) {
        let targetDate = normalizedScheduleDate(date)
        let isSameWeek = calendar.isDate(referenceDate, equalTo: targetDate, toGranularity: .weekOfYear)
        
        selectDate(targetDate)
        
        if isSameWeek {
            loadSchedule()
        }
    }
    
    func selectDate(_ date: Date, pins: Bool = true) {
        let normalizedDate = normalizedScheduleDate(date)
        let startOfSelectedDay = calendar.startOfDay(for: normalizedDate)
        if pins {
            pinnedScheduleDay = startOfSelectedDay
            pendingFreeDaySkipLanding = nil
        }
        let isSameWeek = calendar.isDate(referenceDate, equalTo: startOfSelectedDay, toGranularity: .weekOfYear)
        
        guard !isSameWeek else {
            selectedDate = startOfSelectedDay
            return
        }
        
        transitionDirection = startOfSelectedDay > referenceDate ? .trailing : .leading
        isWeekPageSelectionLocked = true
        
        withAnimation(.easeInOut(duration: 0.25)) {
            weekTransitionID = UUID()
            contentTransitionID = UUID()
            referenceDate = startOfSelectedDay
            selectedDate = startOfSelectedDay
        }
        
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            self.isWeekPageSelectionLocked = false
        }
        
        loadSchedule()
    }
    
    func selectDateFromPager(_ date: Date) {
        guard !isWeekPageSelectionLocked else { return }
        selectDate(date, pins: false)
    }

    func hasVisibleLessons(on date: Date) -> Bool {
        let hidden = HiddenLessonsStore.shared
        return lessons(for: date).contains { !hidden.isHidden($0) }
    }
    
    var currentWeekCaption: ScheduleWeekCaption {
        let startOfWeek = calendar.dateInterval(of: .weekOfYear, for: referenceDate)?.start
            ?? calendar.startOfDay(for: referenceDate)
        return ScheduleWeekCaption(weekStart: startOfWeek, calendar: calendar)
    }
    
    func lessons(for date: Date) -> [Lesson] {
        let startOfDay = calendar.startOfDay(for: date)
        return lessonsByDate[startOfDay] ?? []
    }

    func rebuildLessonCaches() {
        rebuildDisplayedLessons()
        groupLessonsByDate()
        rebuildWeekPresentationCache()
        rebuildNextLessonCache()
        rebuildAttendanceCache()
    }

    private func rebuildDisplayedLessons() {
        displayedLessons = lessons
    }

    func rebuildWeekPresentationCache() {
        currentWeekDaySnapshots = currentWeekDates.map { date in
            let dayLessons = lessons(for: date)
            return ScheduleDaySnapshot(
                date: calendar.startOfDay(for: date),
                lessons: dayLessons,
                hasExams: dayLessons.contains { $0.type.isAssessment },
                hasLessons: !dayLessons.isEmpty
            )
        }
        isDisplayedWeekNotCollected = displayedWeekIsNotCollected(
            semesterSchedule: SemesterScheduleStore.shared.schedule
        )
        applyPendingFreeDaySkipLanding()
    }

    private func applyPendingFreeDaySkipLanding() {
        guard let landing = pendingFreeDaySkipLanding else { return }
        let lessonDays = currentWeekDaySnapshots.map(\.date).filter(hasVisibleLessons(on:))
        guard let target = landing == .first ? lessonDays.first : lessonDays.last else { return }
        pendingFreeDaySkipLanding = nil

        let selectedDay = calendar.startOfDay(for: selectedDate)
        guard pinnedScheduleDay == selectedDay, !lessonDays.contains(selectedDay) else { return }
        pinnedScheduleDay = target
        selectedDate = target
    }

    func displayedWeekIsNotCollected(semesterSchedule: SemesterSchedule?) -> Bool {
        let weekHasLessons = currentWeekDaySnapshots.contains { $0.hasLessons }
        return !weekHasLessons
            && semesterSchedule?.state(forWeekContaining: referenceDate) == .notCollected
    }

    func hasLessons(inWeekStarting weekStart: Date) -> Bool {
        lessons.contains { calendar.isDate($0.date, equalTo: weekStart, toGranularity: .weekOfYear) }
    }

    func rebuildNextLessonCache(now: Date = Date()) {
        nextLessonIdCache = computedNextLessonId(now: now)
    }

    func refreshNextLessonHighlight(now: Date = Date()) {
        let updatedID = computedNextLessonId(now: now)
        guard updatedID != nextLessonIdCache else { return }

        objectWillChange.send()
        nextLessonIdCache = updatedID
    }

    private func computedNextLessonId(now: Date) -> String? {
        guard calendar.isDate(now, equalTo: referenceDate, toGranularity: .weekOfYear) else {
            return nil
        }

        let hidden = HiddenLessonsStore.shared
        return displayedLessons
            .lazy
            .filter { !hidden.isHidden($0) }
            .compactMap { lesson in
                lesson.fullStartDate.map { (lesson, $0) }
            }
            .filter { $0.1 > now }
            .min { $0.1 < $1.1 }?
            .0.id
    }
    
    private func normalizedScheduleDate(_ date: Date) -> Date {
        if calendar.component(.weekday, from: date) == 1 {
            return calendar.date(byAdding: .day, value: 1, to: date) ?? date
        }
        
        return date
    }
}
