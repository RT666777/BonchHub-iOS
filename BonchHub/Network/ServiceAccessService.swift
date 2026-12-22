import Foundation

final class ServiceAccessService {
    private let client = APIClient.shared
    private let endpoint = "get_service_access"

    private struct ServiceAccessRequest: Encodable {
        let user_id: String
    }

    func fetchServiceAccess(userId: String? = nil) async throws -> ServiceAccessResponse {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.serviceAccessResponse()
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let request = ServiceAccessRequest(user_id: resolvedUserId)
        return try await LKAccess.shared.perform(
            "service_access",
            server: { try await client.performRequest(endpoint: endpoint, body: request) },
            phone: { try await LKDirectService.serviceAccess($0) },
            isStale: { LKAccess.isStale(isCached: $0.isCached, updatedAt: $0.updatedAt) }
        )
    }
}
