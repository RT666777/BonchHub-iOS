import Foundation

struct CreateReportRequest: Encodable {
    let subject: String
    let description: String
    let location_type: String
    let location_id: String?
    let metadata: [String: JSONValue]?
}

struct CreateReportResponse: Decodable {
    let status: String
    let report_id: Int
}

struct ReportContext: Identifiable, Hashable {
    let id = UUID()
    let subject: String
    let locationType: String
    let locationId: String?
    let metadata: [String: JSONValue]?
    let descriptionPlaceholder: String
    let footerText: String
    let successMessage: String

    init(
        subject: String,
        locationType: String,
        locationId: String? = nil,
        metadata: [String: JSONValue]? = nil,
        descriptionPlaceholder: String = "Опишите, что произошло...",
        footerText: String = "Жалоба будет отправлена на проверку модерацией.",
        successMessage: String = "Спасибо, жалоба отправлена на проверку модерацией."
    ) {
        self.subject = subject
        self.locationType = locationType
        self.locationId = locationId
        self.metadata = metadata
        self.descriptionPlaceholder = descriptionPlaceholder
        self.footerText = footerText
        self.successMessage = successMessage
    }
}
