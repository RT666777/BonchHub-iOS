import Foundation
import UIKit

@MainActor
final class AppPresenceService {
    static let shared = AppPresenceService()

    private static let fallbackInterval: TimeInterval = 45
    private static let intervalBounds: ClosedRange<TimeInterval> = 15 ... 600

    private let client = APIClient.shared
    private var heartbeatTask: Task<Void, Never>?
    private var interval: TimeInterval = AppPresenceService.fallbackInterval

    private let session = UUID().uuidString.lowercased()
    private var sequence = 0
    private var lastSend: Task<Void, Never>?

    private init() {}

    func applicationDidBecomeActive() {
        guard !DemoModeStore.isEnabled else { return }

        startHeartbeat()
    }

    func applicationDidEnterBackground() {
        heartbeatTask?.cancel()
        heartbeatTask = nil

        guard !DemoModeStore.isEnabled else { return }

        let assertion = UIApplication.shared.beginBackgroundTask(withName: "app-presence-leave")
        let leave = enqueue(.background)
        Task {
            await leave.value
            if assertion != .invalid {
                UIApplication.shared.endBackgroundTask(assertion)
            }
        }
    }

    func reportActiveNow() {
        guard heartbeatTask != nil, !DemoModeStore.isEnabled else { return }
        _ = enqueue(.active)
    }

    private func startHeartbeat() {
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.enqueue(.active).value
                guard !Task.isCancelled else { return }

                let delay = self.interval
                try? await Task.sleep(for: .seconds(delay))
            }
        }
    }

    private func enqueue(_ state: PresenceState) -> Task<Void, Never> {
        let previous = lastSend
        sequence += 1
        let number = sequence
        let task = Task { [weak self] in
            await previous?.value
            await self?.send(state: state, sequence: number)
        }
        lastSend = task
        return task
    }

    private func send(state: PresenceState, sequence: Int) async {
        guard let installationId = DeviceIdentity.shared.installationId else { return }

        do {
            let response: AppPresenceResponse = try await client.performRequest(
                endpoint: "app_presence",
                method: "POST",
                body: AppPresenceRequest(
                    installationId: installationId,
                    state: state.rawValue,
                    session: session,
                    sequence: sequence
                ),
                timeoutInterval: 10
            )
            interval = Self.intervalBounds.clamped(response.heartbeatIntervalSeconds)
        } catch {
        }
    }

    private enum PresenceState: String {
        case active
        case background
    }
}

private struct AppPresenceRequest: Encodable {
    let installationId: String
    let state: String
    let session: String
    let sequence: Int
}

private extension ClosedRange where Bound == TimeInterval {
    func clamped(_ seconds: Int) -> TimeInterval {
        Swift.min(Swift.max(TimeInterval(seconds), lowerBound), upperBound)
    }
}
