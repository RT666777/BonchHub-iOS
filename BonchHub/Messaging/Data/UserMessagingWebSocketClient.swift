import Foundation
import OSLog
import UIKit

actor UserMessagingWebSocketClient {
    static let shared = UserMessagingWebSocketClient()
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "BonchHub",
        category: "messaging.websocket"
    )

    private static let reconnectBaseDelay: TimeInterval = 1
    private static let reconnectMaxDelay: TimeInterval = 60
    private static let reconnectJitterFraction: Double = 0.3
    private static let heartbeatInterval: TimeInterval = 25

    private static let refusedReconnectDelay: TimeInterval = 30

    var onEvent: (@Sendable (RealtimeEventEnvelopeDTO) async -> Void)?
    var onConnectionStateChange: (@Sendable (UserMessagingConnectionState) async -> Void)?

    var onResyncRequired: (@Sendable (Int) async -> Void)?

    private let client = APIClient.shared
    private var task: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var heartbeatTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var reconnectAttempt = 0
    private var isManualDisconnect = false
    private var isConnected = false
    private var replayCursor = 0
    private var desiredPresenceState: PresenceState = .active
    private var notificationObservers: [NSObjectProtocol] = []

    private var topicSubscribers: [UUID: TopicSubscriber] = [:]
    private var subscribedTopics: Set<String> = []
    private var confirmedTopics: Set<String> = []

    init() {
        Task { [weak self] in
            await self?.bootstrap()
        }
    }

    private func bootstrap() async {
        desiredPresenceState = await Self.currentPresenceState()
        registerForLifecycleNotifications()
    }

    nonisolated func setReplayCursor(_ cursor: Int) {
        Task { await self.applyReplayCursor(cursor) }
    }

    nonisolated func connectIfNeeded(cursor: Int? = nil) {
        Task { await self.performConnectIfNeeded(cursor: cursor) }
    }

    nonisolated func reconnect(cursor: Int? = nil) {
        Task { await self.performReconnect(cursor: cursor) }
    }

    nonisolated func disconnect(manual: Bool = true) {
        Task { await self.performDisconnect(manual: manual) }
    }

    nonisolated func setOnEvent(_ handler: (@Sendable (RealtimeEventEnvelopeDTO) async -> Void)?) {
        Task { await self.assignOnEvent(handler) }
    }

    nonisolated func setOnResyncRequired(_ handler: (@Sendable (Int) async -> Void)?) {
        Task { await self.assignOnResyncRequired(handler) }
    }

    nonisolated func setOnConnectionStateChange(
        _ handler: (@Sendable (UserMessagingConnectionState) async -> Void)?
    ) {
        Task { await self.assignOnConnectionStateChange(handler) }
    }

    nonisolated func registerTopicSubscriber(
        id: UUID,
        topics: Set<String>,
        handler: @escaping @Sendable (String, Data) async -> Void,
        onResubscribed: (@Sendable () async -> Void)? = nil,
        onLive: (@Sendable () async -> Void)? = nil
    ) {
        Task {
            await self.addTopicSubscriber(
                id: id,
                topics: topics,
                handler: handler,
                onResubscribed: onResubscribed,
                onLive: onLive
            )
        }
    }

    nonisolated func updateTopicSubscription(id: UUID, topics: Set<String>) {
        Task { await self.applyTopicSubscription(id: id, topics: topics) }
    }

    nonisolated func removeTopicSubscriber(id: UUID) {
        Task { await self.discardTopicSubscriber(id: id) }
    }

    private func assignOnEvent(_ handler: (@Sendable (RealtimeEventEnvelopeDTO) async -> Void)?) {
        onEvent = handler
    }

    private func assignOnConnectionStateChange(
        _ handler: (@Sendable (UserMessagingConnectionState) async -> Void)?
    ) {
        onConnectionStateChange = handler
    }

    private func assignOnResyncRequired(_ handler: (@Sendable (Int) async -> Void)?) {
        onResyncRequired = handler
    }

    private func addTopicSubscriber(
        id: UUID,
        topics: Set<String>,
        handler: @escaping @Sendable (String, Data) async -> Void,
        onResubscribed: (@Sendable () async -> Void)?,
        onLive: (@Sendable () async -> Void)?
    ) async {
        topicSubscribers[id] = TopicSubscriber(
            topics: topics,
            handler: handler,
            onResubscribed: onResubscribed,
            onLive: onLive
        )
        await syncTopics()
        await notifyLiveSubscribers()
    }

    private func applyTopicSubscription(id: UUID, topics: Set<String>) async {
        guard var subscriber = topicSubscribers[id] else { return }
        guard subscriber.topics != topics else { return }
        subscriber.topics = topics
        subscriber.isLive = false
        topicSubscribers[id] = subscriber
        await syncTopics()
        await notifyLiveSubscribers()
    }

    private func discardTopicSubscriber(id: UUID) async {
        guard topicSubscribers.removeValue(forKey: id) != nil else { return }
        await syncTopics()
    }

    private var desiredTopics: Set<String> {
        topicSubscribers.values.reduce(into: Set<String>()) { union, subscriber in
            union.formUnion(subscriber.topics)
        }
    }

    private func syncTopics() async {
        guard isConnected else { return }

        let desired = desiredTopics
        let added = desired.subtracting(subscribedTopics)
        let removed = subscribedTopics.subtracting(desired)

        do {
            if !removed.isEmpty {
                try await send(payload: ["type": "unsubscribe", "topics": Array(removed)])
                subscribedTopics.subtract(removed)
            }
            if !added.isEmpty {
                try await send(payload: ["type": "subscribe", "topics": Array(added)])
                subscribedTopics.formUnion(added)
            }
        } catch {
            Self.logger.debug("Failed to sync topics: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func notifyLiveSubscribers() async {
        guard isConnected else { return }
        var callbacks: [@Sendable () async -> Void] = []
        for (id, subscriber) in topicSubscribers {
            guard
                let onLive = subscriber.onLive,
                !subscriber.isLive,
                !subscriber.topics.isEmpty,
                subscriber.topics.isSubset(of: confirmedTopics)
            else { continue }
            topicSubscribers[id]?.isLive = true
            callbacks.append(onLive)
        }
        for callback in callbacks {
            await callback()
        }
    }

    private func applyConfirmedTopics(_ topics: Set<String>) async {
        confirmedTopics = topics
        subscribedTopics = topics
        for id in topicSubscribers.keys where topicSubscribers[id]?.topics.isSubset(of: topics) == false {
            topicSubscribers[id]?.isLive = false
        }
        await notifyLiveSubscribers()
    }

    private func forgetConnectionTopics() {
        subscribedTopics.removeAll()
        confirmedTopics.removeAll()
        for id in topicSubscribers.keys {
            topicSubscribers[id]?.isLive = false
        }
    }

    private func notifyTopicSubscribersResubscribed() async {
        let callbacks = topicSubscribers.values.compactMap(\.onResubscribed)
        for callback in callbacks {
            await callback()
        }
    }

    private func dispatchTopicFrame(topic: String, data: Data) async {
        let handlers = topicSubscribers.values
            .filter { $0.topics.contains(topic) }
            .map(\.handler)

        for handler in handlers {
            await handler(topic, data)
        }
    }

    private func applyReplayCursor(_ cursor: Int) {
        replayCursor = max(replayCursor, max(0, cursor))
    }

    private func performConnectIfNeeded(cursor: Int?) async {
        guard task == nil else { return }

        await client.ensureFreshAccessToken()

        guard let accessToken = await client.accessToken, !accessToken.isEmpty else { return }
        if let cursor {
            applyReplayCursor(cursor)
        }
        guard let url = websocketURL() else { return }

        isManualDisconnect = false
        await onConnectionStateChange?(.connecting)

        let task = await client.session.webSocketTask(with: url)
        self.task = task
        task.resume()

        await sendAuth(token: accessToken, cursor: replayCursor)

        receiveTask?.cancel()
        receiveTask = Task { [weak self] in
            await self?.receiveLoop()
        }

        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            await self?.heartbeatLoop()
        }
    }

    private func performReconnect(cursor: Int?) async {
        if let cursor {
            applyReplayCursor(cursor)
        }
        await performDisconnect(manual: false)
        scheduleReconnect()
    }

    private func performDisconnect(manual: Bool) async {
        isManualDisconnect = manual
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        receiveTask?.cancel()
        receiveTask = nil
        heartbeatTask?.cancel()
        heartbeatTask = nil
        reconnectTask?.cancel()
        reconnectTask = nil
        isConnected = false
        forgetConnectionTopics()
        if manual {
            reconnectAttempt = 0
        }
        await onConnectionStateChange?(.disconnected)
    }

    private func teardownForRetry() async {
        let closeCode = task?.closeCode
        task = nil
        isConnected = false
        forgetConnectionTopics()
        heartbeatTask?.cancel()
        heartbeatTask = nil

        if isManualDisconnect {
            await onConnectionStateChange?(.disconnected)
            return
        }

        if Self.isAuthFailureCloseCode(closeCode) {
            do {
                try await client.refreshSession()
            } catch {
                await onConnectionStateChange?(.disconnected)
                return
            }
        }

        scheduleReconnect(wasRefused: Self.isRefusalCloseCode(closeCode))
    }

    private static func isAuthFailureCloseCode(
        _ closeCode: URLSessionWebSocketTask.CloseCode?
    ) -> Bool {
        guard let closeCode else { return false }
        return closeCode.rawValue == 4401
    }

    private static func isRefusalCloseCode(
        _ closeCode: URLSessionWebSocketTask.CloseCode?
    ) -> Bool {
        guard let closeCode else { return false }
        return closeCode.rawValue == 4429
    }

    private func receiveLoop() async {
        guard let task else { return }

        while !Task.isCancelled {
            do {
                let message = try await task.receive()
                try await handle(message: message)
            } catch {
                guard !Task.isCancelled else { return }
                Self.logger.debug("Receive loop ended: \(error.localizedDescription, privacy: .public)")
                await teardownForRetry()
                return
            }
        }
    }

    private func handle(message: URLSessionWebSocketTask.Message) async throws {
        let data: Data
        switch message {
        case let .data(value):
            data = value
        case let .string(value):
            data = Data(value.utf8)
        @unknown default:
            return
        }

        guard let rawObject = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }

        if let topic = rawObject["topic"] as? String {
            await dispatchTopicFrame(topic: topic, data: data)
            return
        }

        if let type = rawObject["type"] as? String {
            switch type {
            case "connected":
                reconnectAttempt = 0
                isConnected = true
                await onConnectionStateChange?(.connected)
                try await sendPresence(state: desiredPresenceState)
                forgetConnectionTopics()
                await syncTopics()
                await notifyTopicSubscribersResubscribed()
            case "error":
                let detail = (rawObject["detail"] as? String) ?? "unknown"
                Self.logger.error("Server error frame: \(detail, privacy: .public)")
            case "resync_required", "backlog_truncated":
                let cursor = (rawObject["cursor"] as? Int) ?? replayCursor
                Self.logger.notice(
                    "Server requested resync at cursor \(cursor, privacy: .public) (\(type, privacy: .public))"
                )
                await onResyncRequired?(cursor)
            case "subscribed", "unsubscribed":
                let topics = (rawObject["topics"] as? [String]) ?? []
                await applyConfirmedTopics(Set(topics))
            case "acknowledged", "pong", "presence":
                break
            default:
                Self.logger.debug("Ignoring unknown control frame \(type, privacy: .public)")
            }
            return
        }

        guard let event = try? JSONDecoder().decode(RealtimeEventEnvelopeDTO.self, from: data) else {
            return
        }

        await onEvent?(event)
        try await sendAck(eventId: event.eventId)
    }

    private func sendAck(eventId: Int) async throws {
        try await send(payload: ["type": "ack", "eventId": eventId])
    }

    private func scheduleReconnect(wasRefused: Bool = false) {
        reconnectTask?.cancel()
        reconnectAttempt += 1

        let base: TimeInterval
        let ceiling: TimeInterval
        if wasRefused {
            base = Self.refusedReconnectDelay
            ceiling = Self.refusedReconnectDelay * 2
        } else {
            base = Self.reconnectBaseDelay
            ceiling = Self.reconnectMaxDelay
        }

        let exponential = base * pow(2.0, Double(reconnectAttempt - 1))
        let capped = min(exponential, ceiling)
        let jitter = capped * Self.reconnectJitterFraction * Double.random(in: 0...1)
        let delay = capped + jitter

        reconnectTask = Task { [weak self] in
            guard let self else { return }
            await self.onConnectionStateChange?(.reconnecting)
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self.performConnectIfNeeded(cursor: nil)
        }
    }

    private func heartbeatLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(Self.heartbeatInterval))
            guard !Task.isCancelled else { return }
            guard isConnected else { continue }
            do {
                try await send(payload: ["type": "ping"])
            } catch {
                guard !Task.isCancelled else { return }
                Self.logger.debug("Heartbeat failed: \(error.localizedDescription, privacy: .public)")
                await teardownForRetry()
                return
            }
        }
    }

    private func sendPresence(state: PresenceState) async throws {
        try await send(payload: ["type": "presence", "state": state.rawValue])
    }

    private func websocketURL() -> URL? {
        guard var components = URLComponents(string: "\(client.baseURL)/messaging/ws") else {
            return nil
        }

        if components.scheme == "https" {
            components.scheme = "wss"
        } else if components.scheme == "http" {
            components.scheme = "ws"
        }

        return components.url
    }

    private func sendAuth(token: String, cursor: Int) async {
        var payload: [String: Any] = [
            "type": "auth",
            "token": token,
            "cursor": max(0, cursor),
            "presence": desiredPresenceState.rawValue,
            "capabilities": UserMessagingCapabilities.declared
        ]
        if let installationId = DeviceIdentity.shared.installationId {
            payload["installationId"] = installationId
        }
        do {
            try await send(payload: payload)
        } catch {
            Self.logger.error("Failed to send auth frame: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func send(payload: [String: Any]) async throws {
        guard let task else { return }
        let data = try JSONSerialization.data(withJSONObject: payload)
        guard let text = String(data: data, encoding: .utf8) else { return }
        try await task.send(.string(text))
    }

    private func registerForLifecycleNotifications() {
        let center = NotificationCenter.default
        notificationObservers.append(
            center.addObserver(
                forName: UIApplication.didEnterBackgroundNotification,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                Task { await self?.updatePresenceState(.background) }
            }
        )
        notificationObservers.append(
            center.addObserver(
                forName: UIApplication.willEnterForegroundNotification,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                Task { await self?.updatePresenceState(.active) }
            }
        )
    }

    private func updatePresenceState(_ state: PresenceState) async {
        desiredPresenceState = state
        guard isConnected else { return }
        do {
            try await sendPresence(state: state)
        } catch {
            Self.logger.error("Failed to send presence frame: \(error.localizedDescription, privacy: .public)")
        }
    }

    @MainActor
    private static func currentPresenceState() -> PresenceState {
        switch UIApplication.shared.applicationState {
        case .background:
            return .background
        default:
            return .active
        }
    }
}

extension UserMessagingWebSocketClient {
    enum PresenceState: String, Sendable {
        case active
        case background
    }

    fileprivate struct TopicSubscriber {
        var topics: Set<String>
        let handler: @Sendable (String, Data) async -> Void
        let onResubscribed: (@Sendable () async -> Void)?
        let onLive: (@Sendable () async -> Void)?
        var isLive = false
    }
}
