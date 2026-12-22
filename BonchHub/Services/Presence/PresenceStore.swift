import Foundation
import Combine

@MainActor
final class PresenceStore: ObservableObject {
    static let shared = PresenceStore()

    @Published private(set) var entries: [String: UserPresence] = [:]

    private let client = APIClient.shared
    private let socket = UserMessagingWebSocketClient.shared
    private let subscriberID = UUID()
    private var isRegistered = false

    private var refCounts: [String: Int] = [:]

    private var versions: [String: Int] = [:]

    private var pendingFetch: Set<String> = []
    private var fetchTask: Task<Void, Never>?

    private static let queryBatchLimit = 200

    private static let fetchCoalescingWindow: Duration = .milliseconds(60)

    private init() {
    }

    func presence(for userId: String) -> UserPresence? {
        presence(for: userId, in: entries)
    }

    func presencePublisher(for userId: String) -> AnyPublisher<UserPresence?, Never> {
        $entries
            .map { [weak self] entries in self?.presence(for: userId, in: entries) }
            .removeDuplicates()
            .eraseToAnyPublisher()
    }

    private func presence(for userId: String, in entries: [String: UserPresence]) -> UserPresence? {
        return entries[userId]
    }

    func seedOnline(_ userIds: [String], seq: Int?) {
        let online = UserPresence(online: true, lastSeen: nil)
        var updated = entries
        var hasChanges = false
        for userId in userIds where refCounts[userId] != nil {
            guard admit(userId, seq: seq, isSnapshot: true) else { continue }
            guard updated[userId] != online else { continue }
            updated[userId] = online
            hasChanges = true
        }
        guard hasChanges else { return }
        entries = updated
    }

    private func admit(_ userId: String, seq: Int?, isSnapshot: Bool) -> Bool {
        guard let seq else { return true }
        if let known = versions[userId], isSnapshot ? seq < known : seq <= known {
            return false
        }
        versions[userId] = seq
        return true
    }

    func retain(_ userId: String) {
        retain(contentsOf: CollectionOfOne(userId))
    }

    func release(_ userId: String) {
        release(contentsOf: CollectionOfOne(userId))
    }

    func retain(contentsOf userIds: some Sequence<String>) {
        guard !DemoModeStore.isEnabled else { return }
        var hasNewcomers = false
        for userId in userIds where !userId.isEmpty {
            let count = refCounts[userId, default: 0]
            refCounts[userId] = count + 1
            guard count == 0 else { continue }
            pendingFetch.insert(userId)
            hasNewcomers = true
        }
        guard hasNewcomers else { return }
        scheduleFetch()
        syncTopics()
    }

    func release(contentsOf userIds: some Sequence<String>) {
        var hasLeavers = false
        for userId in userIds {
            guard let count = refCounts[userId] else { continue }
            if count <= 1 {
                refCounts.removeValue(forKey: userId)
                hasLeavers = true
            } else {
                refCounts[userId] = count - 1
            }
        }
        guard hasLeavers else { return }
        syncTopics()
    }

    private func syncTopics() {
        guard !DemoModeStore.isEnabled else { return }
        let topics = Set(refCounts.keys.map { "presence:\($0)" })

        if isRegistered {
            socket.updateTopicSubscription(id: subscriberID, topics: topics)
            return
        }
        guard !topics.isEmpty else { return }
        isRegistered = true
        socket.registerTopicSubscriber(
            id: subscriberID,
            topics: topics,
            handler: { [weak self] _, data in
                await self?.applyFrame(data)
            },
            onResubscribed: { [weak self] in
                await self?.refetchWatched()
            }
        )
    }

    private func applyFrame(_ data: Data) {
        guard
            let frame = try? JSONDecoder().decode(PresenceTopicFrameDTO.self, from: data),
            frame.type == "presence"
        else { return }
        guard refCounts[frame.userId] != nil else { return }
        guard admit(frame.userId, seq: frame.seq, isSnapshot: false) else { return }
        let presence = UserPresence(frame: frame)
        guard entries[frame.userId] != presence else { return }
        entries[frame.userId] = presence
    }

    private func refetchWatched() {
        pendingFetch.formUnion(refCounts.keys)
        scheduleFetch()
    }

    private func scheduleFetch() {
        guard fetchTask == nil else { return }
        fetchTask = Task { [weak self] in
            try? await Task.sleep(for: Self.fetchCoalescingWindow)
            guard let self else { return }
            fetchTask = nil
            guard !Task.isCancelled else { return }
            await flushFetch()
        }
    }

    private func flushFetch() async {
        let ids = pendingFetch
        pendingFetch.removeAll()
        guard !ids.isEmpty, client.hasAuthenticatedSession else { return }

        for chunk in Array(ids).chunked(into: Self.queryBatchLimit) {
            await fetchSnapshot(for: chunk)
        }
    }

    private func fetchSnapshot(for ids: [String]) async {
        do {
            let response: PresenceQueryResponseDTO = try await client.performRequest(
                endpoint: "presence/query",
                method: "POST",
                body: PresenceQueryRequestDTO(userIds: ids),
                timeoutInterval: 15
            )
            var updated = entries
            var hasChanges = false
            for (userId, dto) in response.presence {
                guard refCounts[userId] != nil else { continue }
                guard admit(userId, seq: response.seq, isSnapshot: true) else { continue }
                let presence = UserPresence(dto: dto)
                guard updated[userId] != presence else { continue }
                updated[userId] = presence
                hasChanges = true
            }
            if hasChanges {
                entries = updated
            }
        } catch {
        }
    }
}

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0 ..< Swift.min($0 + size, count)])
        }
    }
}
