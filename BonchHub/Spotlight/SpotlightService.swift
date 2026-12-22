import Foundation

final class SpotlightService {
    private let client = APIClient.shared

    private struct PendingBody: Encodable {
        let platform: String
        let appVersion: String?
        let features: [String]
    }

    private struct ResponseBody: Encodable {
        let answers: [String: SpotlightAnswer]
        let platform: String
        let appVersion: String?
    }

    private static var appVersion: String? {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
    }

    private struct PendingResponse: Decodable {
        let spotlights: [Spotlight]
    }

    private struct EventBody: Encodable {
        let event: SpotlightEvent
    }

    private struct ResetBody: Encodable {
        let scope: String
    }

    func fetchPending() async throws -> [Spotlight] {
        let body = PendingBody(platform: "ios", appVersion: Self.appVersion, features: ["forms"])
        let response: PendingResponse = try await client.performRequest(
            endpoint: "spotlights/pending",
            body: body,
            timeoutInterval: 15
        )
        return response.spotlights
    }

    func report(_ event: SpotlightEvent, spotlightID: Int) async throws {
        try await client.performRequestWithoutResponse(
            endpoint: "spotlights/\(spotlightID)/events",
            body: EventBody(event: event)
        )
    }

    func submit(_ answers: [String: SpotlightAnswer], spotlightID: Int) async throws {
        _ = try await client.performDataRequest(
            endpoint: "spotlights/\(spotlightID)/response",
            body: ResponseBody(answers: answers, platform: "ios", appVersion: Self.appVersion),
            timeoutInterval: 20
        )
    }

}
