import Combine
import Foundation

@MainActor
final class OnlineUsersStore: ObservableObject {
    @Published private(set) var users: [PublicUserResponse] = []

    private static let rosterLimit = 50

    private static let warmedAvatarCount = 12

    private static let avatarWarmupDeadline: Duration = .milliseconds(400)

    private static let reconciliationInterval: Duration = .seconds(180)

    private static let pollingIntervalWithoutStream: Duration = .seconds(60)

    private static let rosterTopic = "online-roster"

    private static let refillThrottle: Duration = .seconds(60)
    private static let refillJitter: ClosedRange<Double> = 2 ... 12

    private let excludedUserId: String
    private let client = APIClient.shared
    private let presenceStore = PresenceStore.shared
    private let socket = UserMessagingWebSocketClient.shared
    private let subscriberID = UUID()

    private var ledger = OnlineRosterLedger<PublicUserResponse>(
        limit: OnlineUsersStore.rosterLimit,
        id: \.userId
    )
    private var refreshTask: Task<Void, Never>?
    private var publishTask: Task<Void, Never>?
    private var isObserving = false
    private var hasLiveStream = false
    private var refillTask: Task<Void, Never>?
    private var lastRefill: ContinuousClock.Instant?

    init(excludedUserId: String) {
        self.excludedUserId = excludedUserId.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func observeWhileVisible() async {
        startObserving()
        defer { stopObserving() }

        await refresh()

        while !Task.isCancelled {
            let interval = hasLiveStream
                ? Self.reconciliationInterval
                : Self.pollingIntervalWithoutStream
            do {
                try await Task.sleep(for: interval)
            } catch {
                return
            }
            await refresh()
        }
    }

    private func startObserving() {
        guard !isObserving else { return }
        isObserving = true
        hasLiveStream = false

        if !DemoModeStore.isEnabled {
            socket.registerTopicSubscriber(
                id: subscriberID,
                topics: [Self.rosterTopic],
                handler: { [weak self] _, data in
                    await self?.handleFrame(data)
                },
                onLive: { [weak self] in
                    await self?.streamDidGoLive()
                }
            )
        }

    }

    private func stopObserving() {
        isObserving = false
        hasLiveStream = false
        socket.removeTopicSubscriber(id: subscriberID)
        refreshTask?.cancel()
        refreshTask = nil
        refillTask?.cancel()
        refillTask = nil
        publishTask?.cancel()
        publishTask = nil
        ledger.cancelSnapshot()
    }

    private func streamDidGoLive() async {
        guard isObserving else { return }
        hasLiveStream = true
        if let refreshTask {
            await refreshTask.value
        }
        await refresh()
    }

    func refresh() async {
        if let refreshTask {
            await refreshTask.value
            return
        }

        let task = Task { [weak self] in
            guard let self else { return }
            await performRefresh()
        }
        refreshTask = task
        await task.value
        if refreshTask == task {
            refreshTask = nil
        }
    }

    private func performRefresh() async {

        guard !DemoModeStore.isEnabled, client.hasAuthenticatedSession else {
            ledger.applySnapshot([], seq: nil)
            schedulePublish()
            return
        }

        ledger.beginSnapshot()
        do {
            let response: OnlineUsersResponseDTO = try await client.performRequest(
                endpoint: "presence/online",
                method: "POST",
                body: OnlineUsersRequestDTO(limit: Self.rosterLimit),
                timeoutInterval: 15
            )
            let roster = filtered(response.items)
            ledger.applySnapshot(roster, seq: response.seq)
            if rosterReflectsRealPresence {
                presenceStore.seedOnline(roster.map(\.userId), seq: response.seq)
            }
            schedulePublish()
        } catch {
            ledger.cancelSnapshot()
        }
    }

    private func handleFrame(_ data: Data) {
        guard isObserving, rosterReflectsRealPresence else { return }
        guard
            let frame = try? JSONDecoder().decode(OnlineRosterFrameDTO.self, from: data),
            frame.type == "presence_roster",
            !frame.userId.isEmpty,
            frame.userId != excludedUserId
        else { return }

        let event: OnlineRosterLedger<PublicUserResponse>.Event
        switch frame.op {
        case .join:
            guard let user = frame.user, user.userId == frame.userId else { return }
            event = .join(user, seq: frame.seq)
        case .leave:
            event = .leave(id: frame.userId, seq: frame.seq)
        }

        guard ledger.apply(event) else { return }
        if case .join = event {
            presenceStore.seedOnline([frame.userId], seq: frame.seq)
        }
        schedulePublish()

        if ledger.hasRoomForUnseen {
            scheduleRefill()
        }
    }

    private func scheduleRefill() {
        guard refillTask == nil else { return }
        let clock = ContinuousClock()
        var delay = Duration.seconds(Double.random(in: Self.refillJitter))
        if let lastRefill {
            let earliest = lastRefill + Self.refillThrottle
            delay = max(delay, earliest - clock.now)
        }
        refillTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.refillTask = nil
            self.lastRefill = clock.now
            guard self.ledger.hasRoomForUnseen else { return }
            await self.refresh()
        }
    }

    private func filtered(_ fetched: [PublicUserResponse]) -> [PublicUserResponse] {
        fetched.filter { user in
            !user.userId.isEmpty && user.userId != excludedUserId
        }
    }

    private func schedulePublish() {
        guard publishTask == nil else { return }

        let shown = Set(users.map(\.userId))
        let urls = ledger.members
            .filter { !shown.contains($0.userId) }
            .prefix(Self.warmedAvatarCount)
            .compactMap { $0.avatar_url.flatMap(URL.init(string:)) }
            .filter { ImageCacheService.shared.memoryImage(for: $0) == nil }

        guard !urls.isEmpty else {
            publish()
            return
        }

        publishTask = Task { [weak self] in
            await Self.warmAvatars(Array(urls))
            guard !Task.isCancelled, let self else { return }
            self.publishTask = nil
            self.publish()
        }
    }

    private static func warmAvatars(_ urls: [URL]) async {
        let warmup = Task.detached(priority: .userInitiated) {
            await withTaskGroup(of: Void.self) { group in
                for url in urls {
                    group.addTask {
                        _ = await ImageCacheService.shared.image(for: url)
                    }
                }
            }
        }

        let deadline = avatarWarmupDeadline
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await warmup.value }
            group.addTask { try? await Task.sleep(for: deadline) }
            await group.next()
            group.cancelAll()
        }
    }

    private func publish() {
        let roster = ledger.members
        guard roster != users else { return }
        users = roster

        Task {
            await PublicProfileCache.shared.insert(contentsOf: roster)
        }
    }

    private var rosterReflectsRealPresence: Bool {
        return true
    }
}
