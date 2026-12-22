import Foundation

class ScheduleService {
    private let client = APIClient.shared
    
    func fetchSchedule(group: String, date: Date) async throws -> [ServerScheduleResponse] {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.scheduleResponse()
        }
        
        let dateString = Formatters.serverDate.string(from: date)
        
        let requestBody = ScheduleRequest(group: group, date: dateString)
        return try await client.performRequest(endpoint: "get_schedule", body: requestBody)
    }
    
    func fetchSemesterSchedule(groupId: Int) async throws -> SemesterScheduleResponse {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.semesterScheduleResponse(groupId: groupId)
        }

        return try await client.performRequest(
            endpoint: "get_semester_schedule",
            body: SemesterScheduleRequest(group: groupId)
        )
    }

    func fetchExams(group: String) async throws -> [ExamResponse] {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.exams()
        }
        
        let requestBody = ExamRequest(group: group)
        return try await client.performRequest(endpoint: "get_exams", body: requestBody)
    }
    
    func fetchSession(group: String) async throws -> [SessionResponse] {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.session()
        }
        
        guard let groupInt = Int(group) else {
            throw URLError(.badURL)
        }
        let requestBody = SessionRequest(group: groupInt)
        return try await client.performRequest(endpoint: "get_session", body: requestBody)
    }
    
    func fetchGroups() async throws -> [FacultyGroupsResponse] {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.availableGroups
        }
        
        return try await client.performRequest(endpoint: "get_faculty_groups", method: "GET", body: nil as EmptyBody?)
    }
    
    func fetchUserGroup(userId: String? = nil) async throws -> Int? {
        if DemoModeStore.isEnabled {
            return Int(UserDefaults.standard.string(forKey: "selectedGroupId") ?? DemoDataFactory.defaultGroup.group_id)
        }
        
        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let request = GetUserRequest(userId: resolvedUserId)
        let response: GetGroupResponse = try await client.performRequest(endpoint: "get_user_group", body: request)
        return response.group_id
    }
    
    func setUserGroup(userId: String? = nil, groupId: Int) async throws {
        if DemoModeStore.isEnabled {
            return
        }
        
        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let request = UpdateGroupRequest(user_id: resolvedUserId, group_id: groupId)
        try await client.performRequestWithoutResponse(endpoint: "set_user_group", body: request)
    }
    
    func fetchScheduleChanges(groupId: Int) async throws -> [ScheduleChangeItem] {
        if DemoModeStore.isEnabled {
            return []
        }
        
        let requestBody = ScheduleChangeRequest(group: groupId)
        return try await client.performRequest(endpoint: "get_schedule_changes", body: requestBody)
    }
    
    func fetchAvailableAttendances(userId: String? = nil) async throws -> [AvailableLessonResponse] {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.availableAttendances
        }
        
        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let request = GetLKMidenRequest(user_id: resolvedUserId)
        return try await LKAccess.shared.perform(
            "available_attendance",
            server: {
                let response: AvailableAttendanceResponse = try await client.performRequest(endpoint: "get_available_attendance", body: request)
                return response.lessons
            },
            phone: { try await LKDirectService.availableAttendance($0) }
        )
    }

    func fetchAttendanceMarksWeek(userId: String? = nil, weekStart: Date) async throws -> GetAttendanceMarksWeekResponse {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.attendanceMarks(weekStart: Formatters.serverDate.string(from: weekStart))
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)

        let request = GetAttendanceMarksWeekRequest(
            user_id: resolvedUserId,
            week_start: Formatters.serverDate.string(from: weekStart)
        )
        return try await client.performRequest(endpoint: "get_attendance_marks_week", body: request)
    }
    
    func markManualAttendance(userId: String? = nil, raspId: String, weekId: String) async throws -> MarkManualAttendanceResponse {
        if DemoModeStore.isEnabled {
            return MarkManualAttendanceResponse(success: true, message: "Тестовая отметка сохранена.", time: nil)
        }
        
        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let request = MarkManualAttendanceRequest(user_id: resolvedUserId, rasp_id: raspId, week_id: weekId)
        return try await LKAccess.shared.perform(
            "mark_attendance",
            kind: .idempotentAction,
            server: { try await client.performRequest(endpoint: "mark_attendance_manual", body: request) },
            phone: { try await LKDirectService.markAttendance($0, raspID: raspId, weekID: weekId) }
        )
    }
}
