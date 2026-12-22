import Foundation

enum UsernameUpdateError: LocalizedError, Equatable {
    case invalidFormat(String)
    case taken
    case profilePrivate
    case notFound
    case refused(String)
    case unavailable

    var errorDescription: String? {
        switch self {
        case let .invalidFormat(message):
            return message
        case .taken:
            return "Это имя пользователя занято."
        case .profilePrivate:
            return "Имя пользователя доступно только публичному профилю."
        case .notFound:
            return "Пользователь не найден."
        case let .refused(message):
            return message
        case .unavailable:
            return "Не удалось сохранить имя пользователя. Попробуйте позже."
        }
    }
}

struct UsernameService {
    private let client = APIClient.shared

    func checkAvailability(_ username: String) async throws -> UsernameAvailabilityResponse {
        let value = Username.normalized(username)

        if DemoModeStore.isEnabled {
            return DemoUsernames.availability(for: value)
        }

        return try await client.performRequest(
            endpoint: "username/check",
            body: UsernameRequest(username: value),
            requiresAuthenticatedSession: true
        )
    }

    func setUsername(_ username: String) async throws -> UserResponse {
        let value = Username.normalized(username)

        if DemoModeStore.isEnabled {
            return try DemoUsernames.setUsername(value)
        }

        do {
            return try await client.performRequest(
                endpoint: "me/username",
                method: "PUT",
                body: UsernameRequest(username: value),
                requiresAuthenticatedSession: true
            )
        } catch {
            throw Self.updateError(from: error)
        }
    }

    func clearUsername() async throws -> UserResponse {
        if DemoModeStore.isEnabled {
            return try DemoUsernames.setUsername(nil)
        }

        do {
            return try await client.performRequest(
                endpoint: "me/username",
                method: "DELETE",
                body: nil as EmptyBody?,
                requiresAuthenticatedSession: true
            )
        } catch {
            throw Self.updateError(from: error)
        }
    }

    func resolve(_ username: String) async throws -> PublicUserResponse {
        let value = Username.normalized(username)
        guard !value.isEmpty else { throw UsernameUpdateError.notFound }

        if DemoModeStore.isEnabled {
            guard let user = DemoUsernames.profile(for: value) else {
                throw UsernameUpdateError.notFound
            }
            return user
        }

        return try await client.performRequest(
            endpoint: "resolve_username",
            body: UsernameRequest(username: value)
        )
    }

    private static func updateError(from error: Error) -> Error {
        guard let apiError = error as? APIClientError,
              case let .httpStatus(_, body) = apiError,
              let detail = UsernameRefusalDTO.decode(from: body) else {
            return error
        }

        switch detail.code {
        case "taken":
            return UsernameUpdateError.taken
        case "profile_private":
            return UsernameUpdateError.profilePrivate
        case "invalid_format":
            return UsernameUpdateError.invalidFormat(detail.message ?? "Недопустимое имя пользователя.")
        case "user_not_found":
            return UsernameUpdateError.notFound
        default:
            if let message = detail.message, !message.isEmpty {
                return UsernameUpdateError.refused(message)
            }
            return UsernameUpdateError.unavailable
        }
    }
}

private struct UsernameRefusalDTO: Decodable {
    struct Detail: Decodable {
        let code: String
        let message: String?
    }

    let detail: Detail

    static func decode(from body: String?) -> Detail? {
        guard let data = body?.data(using: .utf8) else { return nil }
        return (try? JSONDecoder().decode(UsernameRefusalDTO.self, from: data))?.detail
    }
}

private enum DemoUsernames {
    static func availability(for value: String) -> UsernameAvailabilityResponse {
        if let error = Username.validate(value) {
            return UsernameAvailabilityResponse(
                status: "invalid",
                username: value,
                message: error.message,
                reason: nil
            )
        }
        if let owner = profile(for: value) {
            let isOwn = owner.userId == DemoModeStore.profile()?.userId
            return UsernameAvailabilityResponse(
                status: isOwn ? "own" : "taken",
                username: owner.username ?? value,
                message: isOwn ? "Это ваше имя пользователя." : "Это имя пользователя занято.",
                reason: nil
            )
        }
        return UsernameAvailabilityResponse(
            status: "available",
            username: value,
            message: "Имя свободно.",
            reason: nil
        )
    }

    static func setUsername(_ value: String?) throws -> UserResponse {
        var current = DemoModeStore.profile() ?? DemoDataFactory.reviewUserProfile
        if let value {
            if current.is_public == false {
                throw UsernameUpdateError.profilePrivate
            }
            if let error = Username.validate(value) {
                throw UsernameUpdateError.invalidFormat(error.message)
            }
            if let owner = profile(for: value), owner.userId != current.userId {
                throw UsernameUpdateError.taken
            }
        }
        current.username = value
        DemoModeStore.saveProfile(current)
        return current
    }

    static func profile(for value: String) -> PublicUserResponse? {
        let needle = value.lowercased()
        if let own = DemoModeStore.profile(),
           let username = own.username,
           username.lowercased() == needle {
            return PublicUserResponse(own: own)
        }
        return DemoDataFactory.publicUsers.first {
            ($0.username ?? "").lowercased() == needle
        }
    }
}
