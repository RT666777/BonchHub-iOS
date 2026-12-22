import Foundation
import Observation

@MainActor
@Observable
final class UsernameAvailabilityChecker {
    enum State: Equatable {
        case idle
        case invalid(String)
        case checking
        case available(String)
        case taken(String)
        case own
    }

    private(set) var state: State = .idle

    private static let checkDelay: Duration = .milliseconds(300)

    @ObservationIgnored private var checkTask: Task<Void, Never>?
    @ObservationIgnored private var pendingValue: String?

    var blocksSaving: Bool {
        switch state {
        case .invalid, .taken:
            return true
        case .idle, .checking, .available, .own:
            return false
        }
    }

    func check(_ text: String, current: String?) {
        cancel()

        let value = Username.normalized(text)
        if value.isEmpty {
            state = .idle
            return
        }
        if let error = Username.validate(value) {
            state = .invalid(error.message)
            return
        }
        if let current, current.lowercased() == value.lowercased() {
            state = .own
            return
        }

        state = .checking
        pendingValue = value
        checkTask = Task { [weak self] in
            try? await Task.sleep(for: Self.checkDelay)
            guard !Task.isCancelled else { return }

            let next: State
            do {
                let answer = try await UsernameService().checkAvailability(value)
                next = Self.state(from: answer, value: value)
            } catch where !error.isCancellation {
                next = .idle
            } catch {
                return
            }

            guard let self, !Task.isCancelled, self.pendingValue == value else { return }
            self.pendingValue = nil
            self.state = next
        }
    }

    func settle(_ state: State) {
        cancel()
        self.state = state
    }

    func cancel() {
        checkTask?.cancel()
        checkTask = nil
        pendingValue = nil
    }

    private static func state(from answer: UsernameAvailabilityResponse, value: String) -> State {
        switch answer.parsedStatus {
        case .available:
            return .available(value)
        case .taken:
            return .taken(value)
        case .own:
            return .own
        case .invalid:
            return .invalid(answer.message ?? "Недопустимое имя пользователя.")
        }
    }
}
