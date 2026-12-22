import Foundation

final class AttestationService {
    private let client = APIClient.shared
    private let endpoint = "get_attestations"

    func fetchAttestations(userId: String? = nil, semester: String?) async throws -> AttestationResponse {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.attestationResponse(selectedSemester: semester ?? "")
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let request = AttestationRequest(user_id: resolvedUserId, semestr: semester)
        return try await LKAccess.shared.perform(
            "attestations",
            server: { try await client.performRequest(endpoint: endpoint, body: request) },
            phone: { try await LKDirectService.attestations($0, semester: semester) },
            isStale: { LKAccess.isStale(isCached: $0.is_cached, updatedAt: $0.updated_at) }
        )
    }
}
