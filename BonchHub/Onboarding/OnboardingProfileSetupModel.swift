import Combine
import Foundation
import Observation

@MainActor
@Observable
final class OnboardingProfileSetupModel {
    enum Phase: Equatable {
        case editing
        case saving
        case failed(String)
    }

    static let nameLimit = 30

    let usernameChecker = UsernameAvailabilityChecker()

    private(set) var phase: Phase = .editing

    private var firstNameEdit: String?
    private var lastNameEdit: String?
    private var isPublicEdit: Bool?
    private var usernameEdit: String?

    private var revision = 0

    @ObservationIgnored private let source: ProfileViewModel
    @ObservationIgnored private var profileChanges: AnyCancellable?

    var profile: ProfileViewModel {
        _ = revision
        return source
    }

    init(profile: ProfileViewModel, proposesPublicProfile: Bool) {
        self.source = profile
        if proposesPublicProfile { isPublicEdit = true }

        profileChanges = profile.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.revision &+= 1
                if self.usernameEdit == nil { self.recheckUsername() }
            }
        recheckUsername()
    }

    private func recheckUsername() {
        if isPublic {
            usernameChecker.check(username, current: currentUsername)
        } else {
            usernameChecker.cancel()
        }
    }

    var firstName: String {
        get { firstNameEdit ?? profile.firstName }
        set { firstNameEdit = String(newValue.prefix(Self.nameLimit)); noteEdit() }
    }

    var lastName: String {
        get { lastNameEdit ?? profile.lastName }
        set { lastNameEdit = String(newValue.prefix(Self.nameLimit)); noteEdit() }
    }

    var isPublic: Bool {
        get { isPublicEdit ?? profile.isPublicProfile }
        set {
            isPublicEdit = newValue
            noteEdit()
            recheckUsername()
        }
    }

    var username: String {
        get { usernameEdit ?? currentUsername ?? "" }
        set {
            let filtered = Username.filtered(newValue)
            usernameEdit = filtered
            noteEdit()
            usernameChecker.check(filtered, current: currentUsername)
        }
    }

    var currentUsername: String? {
        profile.username.map(Username.normalized).flatMap { $0.isEmpty ? nil : $0 }
    }

    var displayName: String {
        let name = "\(trimmed(firstName)) \(trimmed(lastName))"
            .trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Пользователь" : name
    }

    private var isNameChanged: Bool {
        trimmed(firstName) != profile.firstName || trimmed(lastName) != profile.lastName
    }

    private var isVisibilityChanged: Bool {
        isPublic != profile.isPublicProfile
    }

    var opensProfile: Bool {
        isPublic && !profile.isPublicProfile
    }

    private var pendingUsername: String?? {
        guard isPublic else { return nil }
        let desired = Username.normalized(username)
        let current = currentUsername
        if desired.isEmpty {
            return current == nil ? nil : .some(nil)
        }
        return desired == current ? nil : .some(desired)
    }

    var hasChanges: Bool {
        isNameChanged || isVisibilityChanged || pendingUsername != nil
    }

    var nameProblem: String? {
        guard isNameChanged else { return nil }
        if trimmed(firstName).isEmpty { return "Укажите имя." }
        if trimmed(lastName).isEmpty { return "Укажите фамилию." }
        return nil
    }

    var canSave: Bool {
        guard phase != .saving, nameProblem == nil else { return false }
        if case let .some(.some(value)) = pendingUsername {
            return Username.validate(value) == nil && !usernameChecker.blocksSaving
        }
        return true
    }

    func save() async -> Bool {
        guard hasChanges else { return true }
        guard canSave else { return false }

        usernameChecker.cancel()
        phase = .saving

        do {
            if isNameChanged {
                let didSave = await profile.updateProfileInfo(
                    firstName: trimmed(firstName),
                    lastName: trimmed(lastName),
                    description: profile.description,
                    status: profile.status
                )
                guard didSave else {
                    throw SaveFailure(errorDescription: profile.profileUpdateError ?? "Не удалось сохранить имя.")
                }
            }
            firstNameEdit = nil
            lastNameEdit = nil

            if isVisibilityChanged {
                try await profile.setPublicProfile(isPublic)
            }
            isPublicEdit = nil

            if let pendingUsername {
                if let value = pendingUsername {
                    try await profile.saveUsername(value)
                } else {
                    try await profile.removeUsername()
                }
            }
            usernameEdit = nil

            phase = .editing
            return true
        } catch let error as UsernameUpdateError {
            fail(with: error)
        } catch where error.isShownAsRateLimitAlert {
            phase = .editing
        } catch {
            phase = .failed(Self.message(for: error))
        }
        return false
    }

    private struct SaveFailure: LocalizedError {
        let errorDescription: String?
    }

    private func fail(with error: UsernameUpdateError) {
        let value = Username.normalized(username)
        switch error {
        case .taken:
            usernameChecker.settle(.taken(value))
            phase = .editing
        case let .invalidFormat(message):
            usernameChecker.settle(.invalid(message))
            phase = .editing
        case .profilePrivate:
            profile.noteProfileIsPrivate()
            isPublicEdit = true
            phase = .failed(error.errorDescription ?? "Профиль скрыт.")
        default:
            phase = .failed(error.errorDescription ?? "Не удалось сохранить.")
        }
    }

    private func noteEdit() {
        if case .failed = phase { phase = .editing }
    }

    private func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "Не удалось сохранить. Проверьте соединение."
    }
}
