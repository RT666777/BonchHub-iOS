import Foundation

@MainActor
final class UsernameDirectory {
    static let shared = UsernameDirectory()

    private let service = UsernameService()
    private var unknown: [String: Date] = [:]
    private var inFlight: [String: Task<PublicUserResponse, Error>] = [:]

    private let unknownRetryInterval: TimeInterval = 5 * 60

    private init() {}

    func cachedProfile(for username: String) async -> PublicUserResponse? {
        let key = Self.key(username)
        guard !key.isEmpty else { return nil }
        return await PublicProfileCache.shared.profile(withUsername: key)
    }

    func profile(for username: String) async throws -> PublicUserResponse {
        let key = Self.key(username)
        guard !key.isEmpty else { throw UsernameUpdateError.notFound }

        if let cached = await PublicProfileCache.shared.profile(withUsername: key) {
            return cached
        }

        if let refusedAt = unknown[key] {
            guard Date().timeIntervalSince(refusedAt) >= unknownRetryInterval else {
                throw UsernameUpdateError.notFound
            }
            unknown[key] = nil
        }

        if let task = inFlight[key] {
            return try await task.value
        }

        let task = Task<PublicUserResponse, Error> { [service] in
            try await service.resolve(key)
        }
        inFlight[key] = task

        do {
            let profile = try await task.value
            inFlight[key] = nil
            unknown[key] = nil
            await PublicProfileCache.shared.insert(profile)
            return profile
        } catch {
            inFlight[key] = nil
            if Self.isMissing(error) {
                unknown[key] = Date()
                throw UsernameUpdateError.notFound
            }
            throw error
        }
    }

    func forgetRefusal(for username: String) {
        unknown[Self.key(username)] = nil
    }

    private static func key(_ username: String) -> String {
        Username.normalized(username).lowercased()
    }

    private static func isMissing(_ error: Error) -> Bool {
        if let error = error as? UsernameUpdateError, error == .notFound { return true }
        if let apiError = error as? APIClientError {
            return apiError.statusCode == 404 || apiError.statusCode == 403
        }
        return false
    }
}
