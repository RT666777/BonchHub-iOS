import Foundation

final class ZachetkaService {
    private let client = APIClient.shared
    private let endpoint = "get_zachetka"

    private struct ZachetkaRequest: Encodable {
        let user_id: String
    }

    func fetchZachetka(userId: String? = nil) async throws -> ZachetkaResponse {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.zachetkaResponse()
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let request = ZachetkaRequest(user_id: resolvedUserId)
        return try await LKAccess.shared.perform(
            "zachetka",
            server: { try await client.performRequest(endpoint: endpoint, body: request) },
            phone: { try await LKDirectService.zachetka($0) },
            isStale: { LKAccess.isStale(isCached: $0.isCached, updatedAt: $0.updatedAt) }
        )
    }
}
