import Foundation

final class SemesterProgressService {
    private let client = APIClient.shared
    private let endpoint = "get_semester_progress"

    private struct Request: Encodable {
        let group: Int
    }

    func fetchSemesterProgress(groupId: Int) async throws -> SemesterProgressResponse {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.semesterProgressResponse()
        }

        return try await client.performRequest(endpoint: endpoint, body: Request(group: groupId))
    }
}
