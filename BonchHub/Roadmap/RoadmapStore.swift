import Combine
import Foundation

nonisolated enum RoadmapClient {
    enum Outcome: Sendable {
        case notModified
        case updated(etag: String?, document: RoadmapDocument)
    }

    static let timeout: TimeInterval = 15
    static let maximumByteCount = 1024 * 1024

    static func fetch(etag: String?) async throws -> Outcome {
        let client = APIClient.shared
        guard let url = URL(string: "\(client.baseURL)/roadmap") else { throw URLError(.badURL) }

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
                throw APIClientError.unsupported("Дорожная карта не влезает в разумный размер.")
            }
            let document = try JSONDecoder().decode(RoadmapDocument.self, from: data)
            return .updated(etag: http.value(forHTTPHeaderField: "ETag"), document: document)
        default:
            throw await client.rejection(http, data: data, endpoint: "roadmap")
        }
    }
}

@MainActor
final class RoadmapStore: ObservableObject {
    static let shared = RoadmapStore()

    @Published private(set) var document: RoadmapDocument

    private var etag: String?
    private var lastCheck: Date?
    private var inFlight: Task<Void, Never>?

    private static let minimumInterval: TimeInterval = 60

    private struct Stored: Codable {
        let etag: String?
        let document: RoadmapDocument
    }

    private static var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("roadmap.json")
    }

    private init() {
        if let url = Self.fileURL,
           let data = try? Data(contentsOf: url),
           let stored = try? JSONDecoder().decode(Stored.self, from: data) {
            etag = stored.etag
            document = Self.shown(stored.document)
        } else {
            document = .bundled
        }
    }

    func refresh(force: Bool = false) async {
        if let inFlight {
            await inFlight.value
            if !force { return }
        }
        if !force, let lastCheck, Date().timeIntervalSince(lastCheck) < Self.minimumInterval {
            return
        }
        let task = Task { await self.load() }
        inFlight = task
        await task.value
        inFlight = nil
    }

    private func load() async {
        do {
            switch try await RoadmapClient.fetch(etag: etag) {
            case .notModified:
                break
            case .updated(let newETag, let fetched):
                etag = newETag
                let shown = Self.shown(fetched)
                if shown != document {
                    document = shown
                }
                persist(Stored(etag: newETag, document: fetched))
            }
            lastCheck = Date()
        } catch {
        }
    }

    private static func shown(_ fetched: RoadmapDocument) -> RoadmapDocument {
        fetched.revision == 0 ? .bundled : fetched
    }

    private func persist(_ stored: Stored) {
        guard let url = Self.fileURL, let data = try? JSONEncoder().encode(stored) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutable = url
        try? mutable.setResourceValues(values)
    }
}
