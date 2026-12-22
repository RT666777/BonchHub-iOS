import Combine
import Foundation
import UIKit

typealias LKLoadTicket = LKRevisionLedger.Ticket

@MainActor
final class LKUpdatesStore: ObservableObject {
    static let shared = LKUpdatesStore()

    let changes = PassthroughSubject<LKResource, Never>()

    private static let reconcileFloor: TimeInterval = 10

    private static let liveInterval: Duration = .seconds(30)

    private let client = APIClient.shared
    private let socket = UserMessagingWebSocketClient.shared
    private let subscriberID = UUID()

    private var ledger = LKRevisionLedger()
    private var activeUserID: String?
    private var isSubscribed = false

    private var reconcileTask: Task<Void, Never>?
    private var lastReconciledAt: Date?

    private var liveWatchers = 0
    private var liveTask: Task<Void, Never>?
    private var lifecycleObservers: [NSObjectProtocol] = []

    private var isForeground = true

    private init() {}

    func activate() {
        guard !DemoModeStore.isEnabled,
              let userID = try? client.resolvedCurrentUserId(),
              !userID.isEmpty else {
            deactivate()
            return
        }

        guard activeUserID != userID else {
            reconcileInBackground()
            return
        }

        deactivate()
        activeUserID = userID
        isForeground = UIApplication.shared.applicationState != .background
        ledger = LKRevisionLedger(appliedRevisions: Self.loadAppliedRevisions(userID: userID))
        observeLifecycle()
        subscribeToTopic(userID: userID)
        startLiveLoopIfNeeded()
        reconcileInBackground(force: true)
    }

    func deactivate() {
        if isSubscribed {
            socket.removeTopicSubscriber(id: subscriberID)
            isSubscribed = false
        }
        for observer in lifecycleObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        lifecycleObservers = []

        reconcileTask?.cancel()
        reconcileTask = nil
        liveTask?.cancel()
        liveTask = nil
        lastReconciledAt = nil
        ledger = LKRevisionLedger()
        activeUserID = nil
    }

    private func observeLifecycle() {
        let center = NotificationCenter.default
        lifecycleObservers.append(
            center.addObserver(
                forName: UIApplication.willEnterForegroundNotification,
                object: nil,
                queue: .main
            ) { _ in
                Task { @MainActor in
                    LKUpdatesStore.shared.handleWillEnterForeground()
                }
            }
        )
        lifecycleObservers.append(
            center.addObserver(
                forName: UIApplication.didEnterBackgroundNotification,
                object: nil,
                queue: .main
            ) { _ in
                Task { @MainActor in
                    LKUpdatesStore.shared.handleDidEnterBackground()
                }
            }
        )
    }

    private func handleWillEnterForeground() {
        isForeground = true
        startLiveLoopIfNeeded()
        reconcileInBackground(force: true)
    }

    private func handleDidEnterBackground() {
        isForeground = false
        liveTask?.cancel()
        liveTask = nil
    }

    private func subscribeToTopic(userID: String) {
        isSubscribed = true
        socket.registerTopicSubscriber(
            id: subscriberID,
            topics: ["lk:\(userID)"],
            handler: { [weak self] _, data in
                await self?.applyFrame(data)
            },
            onResubscribed: { [weak self] in
                await self?.reconcileNow()
            }
        )
    }

    func isStale(_ resource: LKResource) -> Bool {
        guard activeUserID != nil else { return true }
        return ledger.isStale(resource)
    }

    func shouldReload(_ resource: LKResource) async -> Bool {
        await settle()
        reconcileInBackground()
        return isStale(resource)
    }

    func shouldReload(anyOf resources: [LKResource]) async -> Bool {
        await settle()
        reconcileInBackground()
        return resources.contains { isStale($0) }
    }

    func settle() async {
        guard let reconcileTask else { return }
        await reconcileTask.value
    }

    func beginLoad(_ resource: LKResource) -> LKLoadTicket {
        ledger.ticket(for: resource)
    }

    func finishLoad(_ ticket: LKLoadTicket) {
        guard activeUserID != nil, ledger.commit(ticket) else { return }
        persistAppliedRevisions()
    }

    func beginLoad(of resources: [LKResource]) -> [LKLoadTicket] {
        resources.map { beginLoad($0) }
    }

    func finishLoad(_ tickets: [LKLoadTicket]) {
        for ticket in tickets {
            finishLoad(ticket)
        }
    }

    func track<T>(_ resource: LKResource, _ load: () async throws -> T) async rethrows -> T {
        let ticket = beginLoad(resource)
        let value = try await load()
        finishLoad(ticket)
        return value
    }

    func retainLive() {
        liveWatchers += 1
        startLiveLoopIfNeeded()
    }

    func releaseLive() {
        guard liveWatchers > 0 else { return }
        liveWatchers -= 1
        guard liveWatchers == 0 else { return }
        liveTask?.cancel()
        liveTask = nil
    }

    private func startLiveLoopIfNeeded() {
        guard liveTask == nil, activeUserID != nil, liveWatchers > 0, isForeground else { return }

        liveTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.liveInterval)
                guard !Task.isCancelled, let self else { return }
                await self.reconcileNow()
            }
        }
    }

    func reconcileInBackground(force: Bool = false) {
        Task { @MainActor [weak self] in
            await self?.reconcile(force: force)
        }
    }

    private func reconcileNow() async {
        await reconcile(force: true)
    }

    private func reconcile(force: Bool) async {
        guard activeUserID != nil else { return }

        if let reconcileTask {
            await reconcileTask.value
            return
        }
        if !force, let lastReconciledAt,
           Date().timeIntervalSince(lastReconciledAt) < Self.reconcileFloor {
            return
        }

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performReconcile()
        }
        reconcileTask = task
        await task.value
        if reconcileTask == task {
            reconcileTask = nil
        }
    }

    private func performReconcile() async {
        guard let userID = activeUserID, client.hasAuthenticatedSession else { return }

        do {
            let response: LKUpdatesResponseDTO = try await client.performRequest(
                endpoint: "get_lk_updates",
                method: "POST",
                body: LKUpdatesRequestDTO(user_id: userID),
                timeoutInterval: 15
            )
            guard activeUserID == userID else { return }
            lastReconciledAt = Date()
            apply(response.resources)
        } catch {
        }
    }

    private func apply(_ rows: [LKResourceRevisionDTO]) {
        let revisions = rows.compactMap { row -> (resource: LKResource, revision: String?)? in
            guard let resource = LKResource(rawValue: row.resource) else { return nil }
            return (resource, row.revision)
        }

        for resource in ledger.apply(revisions) {
            changes.send(resource)
        }
    }

    private func applyFrame(_ data: Data) {
        guard let frame = try? JSONDecoder().decode(LKUpdatedFrameDTO.self, from: data),
              frame.type == "lk_updated",
              let resource = LKResource(rawValue: frame.resource) else { return }

        ledger.markChanged(resource)
        changes.send(resource)
    }

    private static func storageKey(userID: String) -> String {
        "lk_applied_revisions_\(DemoModeStore.cacheNamespace)_\(userID)"
    }

    private static func loadAppliedRevisions(userID: String) -> [LKResource: String] {
        let stored = UserDefaults.standard.dictionary(forKey: storageKey(userID: userID)) as? [String: String]
        guard let stored else { return [:] }

        var revisions: [LKResource: String] = [:]
        for (name, revision) in stored {
            guard let resource = LKResource(rawValue: name) else { continue }
            revisions[resource] = revision
        }
        return revisions
    }

    private func persistAppliedRevisions() {
        guard let userID = activeUserID else { return }
        let stored = Dictionary(
            uniqueKeysWithValues: ledger.appliedRevisions.map { ($0.key.rawValue, $0.value) }
        )
        UserDefaults.standard.set(stored, forKey: Self.storageKey(userID: userID))
    }
}

private struct LKUpdatesRequestDTO: Encodable {
    let user_id: String
}

private struct LKUpdatesResponseDTO: Decodable {
    let resources: [LKResourceRevisionDTO]
}

private struct LKResourceRevisionDTO: Decodable {
    let resource: String
    let revision: String?
}

private struct LKUpdatedFrameDTO: Decodable {
    let type: String
    let resource: String
}
