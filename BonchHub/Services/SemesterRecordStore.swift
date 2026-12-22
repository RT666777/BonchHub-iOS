import Combine
import Foundation

struct TermAttendanceMarksResponse: Codable, Equatable {
    let term_key: String
    let starts_on: String
    let ends_on: String
    let group_id: Int?
    let marks: [AttendanceMarkEntry]
}

@MainActor
final class SemesterRecordStore: ObservableObject {
    static let shared = SemesterRecordStore()

    @Published private(set) var record: SemesterRecord?

    private static let refreshInterval: TimeInterval = 5 * 60

    private struct Snapshot: Codable, Equatable {
        var journal: [JournalEntry]?
        var attendance: TermAttendanceMarksResponse?
    }

    private var userKey: String?
    private var snapshot = Snapshot()
    private var lastFetch: Date?
    private var loadTask: Task<Void, Never>?
    private var loadToken = UUID()
    private var mapCancellable: AnyCancellable?

    private init() {
        mapCancellable = SemesterProgressStore.shared.$map
            .sink { [weak self] map in self?.rebuild(map: map) }
    }

    func load(forceRefresh: Bool = false) {
        guard let key = currentUserKey else {
            reset(to: nil)
            return
        }
        if key != userKey {
            reset(to: key)
        }
        rebuild(map: SemesterProgressStore.shared.map)

        if !forceRefresh, let lastFetch, Date().timeIntervalSince(lastFetch) < Self.refreshInterval {
            return
        }
        guard loadTask == nil else { return }

        let token = UUID()
        loadToken = token
        loadTask = Task { [weak self] in
            async let journal = Self.fetchJournal()
            async let attendance = Self.fetchAttendance()
            let (journalResult, attendanceResult) = await (journal, attendance)

            guard let self else { return }
            defer {
                if self.loadToken == token { self.loadTask = nil }
            }
            guard !Task.isCancelled, self.userKey == key else { return }

            self.lastFetch = Date()
            var next = self.snapshot
            if let journalResult { next.journal = journalResult }
            if let attendanceResult { next.attendance = attendanceResult }
            guard next != self.snapshot else { return }
            self.snapshot = next
            Self.save(next, key: key)
            self.rebuild(map: SemesterProgressStore.shared.map)
        }
    }

    private func rebuild(map: SubjectCourseMap?) {
        let next = makeRecord(map: map)
        if next != record {
            record = next
        }
    }

    private func makeRecord(map: SubjectCourseMap?) -> SemesterRecord? {
        guard let map, currentUserKey == userKey,
              let attendance = snapshot.attendance,
              attendance.term_key == map.term.key,
              let ownGroup = attendance.group_id, ownGroup == map.groupId
        else { return nil }

        let journal = (snapshot.journal ?? []).map {
            SemesterJournalCell(date: $0.date, subject: $0.subject, text: $0.mark)
        }
        let marks = attendance.marks.compactMap { mark -> SemesterAttendanceMark? in
            guard let date = mark.lesson_date, !mark.subject.isEmpty, !mark.lesson_time.isEmpty else {
                return nil
            }
            return SemesterAttendanceMark(
                lessonDate: date,
                lessonTime: mark.lesson_time,
                subject: mark.subject,
                isAutomatic: mark.isAutomatic
            )
        }
        return SemesterRecord(map: map, journal: journal, attendance: marks)
    }

    private var currentUserKey: String? {
        if DemoModeStore.isEnabled { return "demo" }
        guard let id = APIClient.shared.authenticatedUserId?.trimmingCharacters(in: .whitespacesAndNewlines),
              !id.isEmpty else { return nil }
        return "live_\(id)"
    }

    private func reset(to key: String?) {
        loadTask?.cancel()
        loadTask = nil
        lastFetch = nil
        userKey = key
        snapshot = key.map(Self.restore) ?? Snapshot()
        rebuild(map: SemesterProgressStore.shared.map)
    }

    private static func defaultsKey(_ key: String) -> String { "semester_record_\(key)" }

    private static func restore(key: String) -> Snapshot {
        var snapshot = UserDefaults.standard.data(forKey: defaultsKey(key))
            .flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) } ?? Snapshot()
        if snapshot.journal == nil {
            snapshot.journal = diaryCache(key: key)
        }
        return snapshot
    }

    private static func save(_ snapshot: Snapshot, key: String) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        UserDefaults.standard.set(data, forKey: defaultsKey(key))
    }

    private static func diaryCache(key: String) -> [JournalEntry]? {
        guard key.hasPrefix("live_") else { return nil }
        let userId = String(key.dropFirst("live_".count))
        guard let data = UserDefaults.standard.data(forKey: "diary_cache_live_\(userId)") else { return nil }
        return try? JSONDecoder().decode([JournalEntry].self, from: data)
    }

    private static func fetchJournal() async -> [JournalEntry]? {
        if DemoModeStore.isEnabled { return DemoDataFactory.semesterRecordJournal() }
        guard let userId = APIClient.shared.authenticatedUserId, !userId.isEmpty else { return nil }
        let request = GetJournalRequest(userId: userId)
        do {
            let response: JournalResponse = try await LKAccess.shared.perform(
                "journal",
                server: {
                    try await APIClient.shared.performRequest(
                        endpoint: "get_journal",
                        method: "POST",
                        body: request
                    ) as JournalResponse
                },
                phone: { try await LKDirectService.journal($0) },
                isStale: { LKAccess.isStale(isCached: $0.is_cached, updatedAt: $0.updated_at) }
            )
            return response.data
        } catch {
            return nil
        }
    }

    private static func fetchAttendance() async -> TermAttendanceMarksResponse? {
        if DemoModeStore.isEnabled { return DemoDataFactory.termAttendanceMarks() }
        guard let userId = APIClient.shared.authenticatedUserId, !userId.isEmpty else { return nil }
        do {
            return try await APIClient.shared.performRequest(
                endpoint: "get_term_attendance_marks",
                body: GetLKMidenRequest(user_id: userId)
            )
        } catch {
            return nil
        }
    }
}
