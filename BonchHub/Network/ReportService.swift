import Foundation

final class ReportService {
    static let shared = ReportService()
    private let client = APIClient.shared

    private init() {}

    func createReport(context: ReportContext, description: String) async throws -> CreateReportResponse {
        let trimmedDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDescription.isEmpty else {
            throw APIClientError.unsupported("Укажите причину жалобы.")
        }

        if DemoModeStore.isEnabled {
            return CreateReportResponse(status: "success", report_id: -1)
        }

        let subject = context.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let locationType = context.locationType.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLocationId = context.locationId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let locationId = trimmedLocationId?.isEmpty == true ? nil : trimmedLocationId

        guard !subject.isEmpty else {
            throw APIClientError.unsupported("Не удалось определить тему жалобы.")
        }

        guard !locationType.isEmpty else {
            throw APIClientError.unsupported("Не удалось определить место жалобы.")
        }

        let request = CreateReportRequest(
            subject: subject,
            description: trimmedDescription,
            location_type: locationType,
            location_id: locationId,
            metadata: context.metadata
        )

        return try await client.performRequest(
            endpoint: "reports/create",
            body: request,
            successfulStatusCodes: [200, 201],
            requiresAuthenticatedSession: true
        )
    }
}
