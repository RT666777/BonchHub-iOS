import Foundation

nonisolated enum NavigatorOverlayClient {
    enum Outcome: Sendable {
        case notModified
        case updated(NavigatorOverlayStore.Stored)
    }

    static let timeout: TimeInterval = 20
    static let maximumByteCount = 4 * 1024 * 1024

    static func fetch(campus: String = NavigatorOverlayStore.defaultCampus, etag: String?) async throws -> Outcome {
        let client = APIClient.shared
        guard var components = URLComponents(string: "\(client.baseURL)/navigator/overlay") else {
            throw URLError(.badURL)
        }
        components.queryItems = [URLQueryItem(name: "campus", value: campus)]
        guard let url = components.url else { throw URLError(.badURL) }

        var request = await client.prepareRequest(url: url, method: "GET", timeoutInterval: timeout)
        if let etag, !etag.isEmpty {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

        let session = await client.session
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }

        switch http.statusCode {
        case 304:
            return .notModified
        case 200:
            guard data.count <= maximumByteCount else {
                throw APIClientError.unsupported("Оверлей навигатора не влезает в разумный размер.")
            }
            let (_, document) = try NavigatorOverlayWire.decode(data)
            return .updated(
                NavigatorOverlayStore.Stored(
                    etag: http.value(forHTTPHeaderField: "ETag"),
                    savedAt: Date(),
                    document: document
                )
            )
        default:
            throw await client.rejection(http, data: data, endpoint: "navigator/overlay")
        }
    }
}
