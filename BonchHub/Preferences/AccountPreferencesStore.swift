import Foundation
import UIKit
import Network

extension Notification.Name {
    static let accountPreferencesApplied = Notification.Name("accountPreferencesApplied")
}

@MainActor
final class AccountPreferencesStore {
    static let shared = AccountPreferencesStore()
    private let defaults = UserDefaults.standard
    private var owner: String?
    private var state = AccountPreferencesState()
    private var baseline: [String: PreferenceValue] = [:]
    private var applying = false
    private var generation = UUID()
    private var task: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var monitor: NWPathMonitor?
    private var legacyOwner: String?
    private var guest = AccountPreferencesState()
    private var retryDelay: Double = 2

    func start() {
        guard observers.isEmpty else { return }
        if !DemoModeStore.isEnabled, let id = APIClient.shared.authenticatedUserId,
           id == defaults.string(forKey: "lastUserId") {
            legacyOwner = id
        }
        baseline = PreferencesDefaultsAdapter.read(defaults)
        if let data = defaults.data(forKey: "accountPreferences.guest"),
           let saved = try? JSONDecoder().decode(AccountPreferencesState.self, from: data) { guest = saved }
        observers.append(NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: defaults, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.capture() }
        })
        for name in [UIApplication.didBecomeActiveNotification, UIApplication.willResignActiveNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.capture(); self?.sync() }
            })
        }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor [weak self] in self?.sync() }
        }
        monitor.start(queue: DispatchQueue(label: "account-preferences.network"))
        self.monitor = monitor
    }

    func activate(userID: String) {
        start()
        guard !DemoModeStore.isEnabled, !userID.isEmpty,
              APIClient.shared.authenticatedUserId == userID else { deactivate(); return }
        if owner == userID { sync(); return }
        let recoveringProjection = owner == nil && defaults.string(forKey: "accountPreferences.activeOwner") == userID && legacyOwner == userID
        let currentProjection = PreferencesDefaultsAdapter.read(defaults)
        deactivate()
        owner = userID
        generation = UUID()
        if let data = defaults.data(forKey: storageKey(userID)),
           let restored = try? JSONDecoder().decode(AccountPreferencesState.self, from: data) {
            state = restored
            if recoveringProjection, let previous = restored.localProjection {
                state.capture(before: previous, after: currentProjection)
            }
        } else {
            state = AccountPreferencesState()
            var imported = legacyOwner == userID ? currentProjection : [:]
            imported.merge(guest.values) { _, new in new }
            state.capture(before: [:], after: imported)
        }
        legacyOwner = nil
        guest = AccountPreferencesState()
        defaults.removeObject(forKey: "accountPreferences.guest")
        defaults.set(userID, forKey: "accountPreferences.activeOwner")
        apply()
        persist()
        sync()
    }

    func deactivate() {
        guard owner != nil else { return }
        capture(schedule: false)
        task?.cancel(); task = nil
        generation = UUID()
        owner = nil
        defaults.removeObject(forKey: "accountPreferences.activeOwner")
        state = AccountPreferencesState()
        guard !DemoModeStore.isEnabled else { return }
        applying = true
        PreferencesDefaultsAdapter.write([:], defaults)
        baseline = PreferencesDefaultsAdapter.read(defaults)
        NotificationCenter.default.post(name: .accountPreferencesApplied, object: nil)
        baseline = PreferencesDefaultsAdapter.read(defaults)
        applying = false
    }

    func forgetCurrentAccount() {
        let id = owner
        deactivate()
        if let id { defaults.removeObject(forKey: storageKey(id)) }
    }

    private func storageKey(_ id: String) -> String { "accountPreferences.v1." + id }
    private func persist() {
        state.localProjection = baseline
        guard let owner, let data = try? JSONEncoder().encode(state) else { return }
        defaults.set(data, forKey: storageKey(owner))
    }
    private func capture(schedule: Bool = true) {
        guard !applying, !DemoModeStore.isEnabled else { return }
        let current = PreferencesDefaultsAdapter.read(defaults)
        guard let owner else {
            guard APIClient.shared.authenticatedUserId == nil, current != baseline else { return }
            guest.capture(before: baseline, after: current)
            baseline = current
            if let data = try? JSONEncoder().encode(guest) { defaults.set(data, forKey: "accountPreferences.guest") }
            return
        }
        guard APIClient.shared.authenticatedUserId == owner else { return }
        guard current != baseline else { return }
        state.capture(before: baseline, after: current)
        baseline = current
        persist()
        if schedule { sync() }
    }
    private func apply() {
        let previous = PreferencesDefaultsAdapter.read(defaults)
        applying = true
        PreferencesDefaultsAdapter.write(state.values, defaults)
        baseline = PreferencesDefaultsAdapter.read(defaults)
        if previous != baseline { NotificationCenter.default.post(name: .accountPreferencesApplied, object: nil) }
        baseline = PreferencesDefaultsAdapter.read(defaults)
        applying = false
    }
    func localPreferencesDidChange() {
        capture()
        sync()
    }

    func sync() {
        guard task == nil, let owner, !DemoModeStore.isEnabled,
              APIClient.shared.authenticatedUserId == owner else { return }
        let epoch = generation
        task = Task {
            defer { if generation == epoch { task = nil } }
            while !Task.isCancelled, generation == epoch {
                do {
                    try await Task.sleep(for: .milliseconds(400))
                    let snapshot: PreferencesSnapshot = try await APIClient.shared.performRequest(
                        endpoint: "account/preferences", method: "GET", body: nil as EmptyBody?, requiresAuthenticatedSession: true)
                    guard valid(owner, epoch), snapshot.ownerId == owner else { return }
                    capture(schedule: false)
                    state.receive(snapshot)
                    apply(); persist()
                    while !state.pending.isEmpty {
                        let sent = Array(state.pending.values.sorted { $0.key < $1.key }.prefix(100))
                        let reply: PreferencesSnapshot = try await APIClient.shared.performRequest(
                            endpoint: "account/preferences", method: "PATCH", body: PreferencesPatch(ownerId: owner, operations: sent), requiresAuthenticatedSession: true)
                        guard valid(owner, epoch), reply.ownerId == owner else { return }
                        capture(schedule: false)
                        state.receive(reply, sent: sent)
                        apply(); persist()
                    }
                    retryDelay = 2
                    return
                } catch {
                    guard valid(owner, epoch), !Task.isCancelled else { return }
                    try? await Task.sleep(for: .seconds(retryDelay))
                    retryDelay = min(retryDelay * 2, 60)
                }
            }
        }
    }
    private func valid(_ id: String, _ epoch: UUID) -> Bool {
        generation == epoch && owner == id && APIClient.shared.authenticatedUserId == id && !DemoModeStore.isEnabled
    }
}
