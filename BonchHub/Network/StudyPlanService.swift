import Foundation

final class StudyPlanService {
    private let client = APIClient.shared
    private let endpoint = "get_study_plan"

    private struct StudyPlanRequest: Encodable {
        let user_id: String
    }

    func fetchStudyPlan(userId: String? = nil) async throws -> StudyPlanResponse {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.studyPlanResponse()
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let request = StudyPlanRequest(user_id: resolvedUserId)
        return try await LKAccess.shared.perform(
            "study_plan",
            server: { try await client.performRequest(endpoint: endpoint, body: request) },
            phone: { try await LKDirectService.studyPlan($0) },
            isStale: { LKAccess.isStale(isCached: $0.isCached, updatedAt: $0.updatedAt) }
        )
    }
}
