import Foundation

@MainActor
final class VideoPlaybackResolver {
    static let shared = VideoPlaybackResolver()

    private struct Playback: Decodable {
        let url: String
        let expiresAt: TimeInterval
    }

    private var cache: [Int: (url: URL, expiresAt: Date)] = [:]
    private var inFlight: [Int: Task<URL?, Never>] = [:]
    private let client: APIClient

    init(client: APIClient = .shared) {
        self.client = client
    }

    static func install() {
        ChatInlineVideoAutoplay.shared.resolver = { source in
            guard case let .messaging(videoID) = source else { return nil }
            return await shared.url(forMessagingVideo: videoID)
        }
    }

    func url(forMessagingVideo videoID: Int) async -> URL? {
        if let cached = cache[videoID], cached.expiresAt.timeIntervalSinceNow > 30 * 60 {
            return cached.url
        }
        if let task = inFlight[videoID] {
            return await task.value
        }
        let task = Task<URL?, Never> { [client] in
            guard let playback: Playback = try? await client.performRequest(
                endpoint: "messaging/videos/\(videoID)/playback",
                method: "GET",
                body: Optional<String>.none,
                requiresAuthenticatedSession: true
            ), let url = URL(string: playback.url) else { return nil }
            return url
        }
        inFlight[videoID] = task
        let url = await task.value
        inFlight[videoID] = nil
        if let url {
            cache[videoID] = (url, Date(timeIntervalSinceNow: 6 * 60 * 60))
        }
        return url
    }
}
