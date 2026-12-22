import Foundation
import WidgetKit

struct SharedScheduleManager {
    private let appGroupIdentifier = "group.org.bonchhub.community"
    
    private var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: appGroupIdentifier)
    }
    
    private var fileContainerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)
    }
    
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "ru_RU")
        cal.firstWeekday = 2
        return cal
    }
    
    var selectedGroup: GroupResponse? {
        guard let defaults = sharedDefaults,
              let id = defaults.string(forKey: "selectedGroupId"),
              let name = defaults.string(forKey: "selectedGroupName") else {
            return nil
        }
        return GroupResponse(group_name: name, group_id: id)
    }
    
    func saveGroup(_ group: GroupResponse) {
        guard let defaults = sharedDefaults else { return }
        defaults.set(group.group_id, forKey: "selectedGroupId")
        defaults.set(group.group_name, forKey: "selectedGroupName")
        defaults.synchronize()
        WidgetCenter.shared.reloadAllTimelines()
        
        #if os(iOS)
        WatchSessionManager.shared.sendScheduleSnapshotToWatch(
            group: group,
            schedules: cachedSchedulesToSync(anchoringAt: Date())
        )
        #endif
    }
    
    func clearGroup() {
        guard let defaults = sharedDefaults else { return }
        defaults.removeObject(forKey: "selectedGroupId")
        defaults.removeObject(forKey: "selectedGroupName")
        defaults.synchronize()
        WidgetCenter.shared.reloadAllTimelines()
    }
    
    func saveSchedule(_ lessons: [Lesson], for date: Date) {
        guard let url = getFileUrl(for: date, groupId: selectedGroup?.group_id) else { return }
        
        do {
            let data = try JSONEncoder().encode(lessons)
            try data.write(to: url, options: .atomic)
            WidgetCenter.shared.reloadAllTimelines()
            
            #if os(iOS)
            if let group = selectedGroup {
                WatchSessionManager.shared.sendScheduleSnapshotToWatch(
                    group: group,
                    schedules: cachedSchedulesToSync(anchoringAt: date, including: lessons)
                )
            }
            #endif
        } catch {
            print(error)
        }
    }
    
    func loadSchedule(for date: Date) -> [Lesson]? {
        guard let url = getFileUrl(for: date, groupId: selectedGroup?.group_id),
              FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode([Lesson].self, from: data)
    }
    
    func cacheDate(for date: Date) -> Date? {
        guard let url = getFileUrl(for: date, groupId: selectedGroup?.group_id) else { return nil }
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attributes?[.modificationDate] as? Date
    }

    func getNextLesson() -> Lesson? {
        getNextLesson(at: Date())
    }

    func getNextLesson(at now: Date) -> Lesson? {
        
        let targetDate: Date
        if calendar.component(.weekday, from: now) == 1 {
            targetDate = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        } else {
            targetDate = now
        }
        
        guard let lessons = loadSchedule(for: targetDate) else { return nil }
        
        if calendar.component(.weekday, from: now) == 1 {
            let mondayStart = calendar.startOfDay(for: targetDate)
            return lessons
                .filter { calendar.isDate($0.date, inSameDayAs: mondayStart) }
                .sorted { lhs, rhs in
                    guard let lStart = lhs.fullStartDate, let rStart = rhs.fullStartDate else { return false }
                    return lStart < rStart
                }
                .first
        }
        
        let upcomingLessons = lessons
            .filter { lesson in
                guard let end = lesson.fullEndDate else { return false }
                return end > now
            }
            .sorted { lhs, rhs in
                guard let lStart = lhs.fullStartDate, let rStart = rhs.fullStartDate else { return false }
                return lStart < rStart
            }
        
        guard let nextLesson = upcomingLessons.first else { return nil }
        
        if calendar.isDate(nextLesson.date, inSameDayAs: now) {
            return nextLesson
        }
        
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else {
            return nextLesson
        }
        
        if calendar.isDate(nextLesson.date, inSameDayAs: tomorrow) {
            return nextLesson
        }
        
        let hasLessonsTomorrow = lessons.contains { lesson in
            calendar.isDate(lesson.date, inSameDayAs: tomorrow)
        }
        
        return hasLessonsTomorrow ? nextLesson : nil
    }

    func lessonsAround(date: Date) -> [Lesson] {
        let dates = [date, calendar.date(byAdding: .day, value: 1, to: date)]
            .compactMap { $0 }

        let allLessons = dates.flatMap { loadSchedule(for: $0) ?? [] }
        return Array(Set(allLessons)).sorted { lhs, rhs in
            let lDate = lhs.fullStartDate ?? lhs.date
            let rDate = rhs.fullStartDate ?? rhs.date
            return lDate < rDate
        }
    }
    
    private func getFileUrl(for date: Date, groupId: String?) -> URL? {
        guard let container = fileContainerURL, let groupId = groupId else { return nil }
        
        let weekOfYear = calendar.component(.weekOfYear, from: date)
        let yearForWeek = calendar.component(.yearForWeekOfYear, from: date)
        let fileName = "schedule_\(groupId)_\(yearForWeek)_\(weekOfYear).json"
        
        return container.appendingPathComponent(fileName)
    }

    #if os(iOS)
    func syncCurrentScheduleToWatch() {
        guard let group = selectedGroup else { return }
        let now = Date()
        let schedules = cachedSchedulesToSync(anchoringAt: now)
        WatchSessionManager.shared.sendScheduleSnapshotToWatch(group: group, schedules: schedules)
    }
    #endif

    #if os(iOS)
    private func cachedSchedulesToSync(anchoringAt date: Date, including anchorLessons: [Lesson]? = nil) -> [WatchWeekSchedulePayload] {
        guard let group = selectedGroup else { return [] }

        let anchorWeeks = [date, calendar.date(byAdding: .weekOfYear, value: 1, to: date)]
            .compactMap { $0 }

        var schedules: [WatchWeekSchedulePayload] = []

        for candidateDate in anchorWeeks {
            let weekOfYear = calendar.component(.weekOfYear, from: candidateDate)
            let yearForWeek = calendar.component(.yearForWeekOfYear, from: candidateDate)
            let lessons: [Lesson]

            if calendar.component(.weekOfYear, from: candidateDate) == calendar.component(.weekOfYear, from: date),
               calendar.component(.yearForWeekOfYear, from: candidateDate) == calendar.component(.yearForWeekOfYear, from: date),
               let anchorLessons {
                lessons = anchorLessons
            } else {
                lessons = loadSchedule(for: candidateDate) ?? []
            }

            guard !lessons.isEmpty else { continue }

            schedules.append(
                WatchWeekSchedulePayload(
                    groupId: group.group_id,
                    weekOfYear: weekOfYear,
                    yearForWeek: yearForWeek,
                    scheduleData: (try? JSONEncoder().encode(lessons)) ?? Data()
                )
            )
        }

        return schedules
    }
    #endif
}
