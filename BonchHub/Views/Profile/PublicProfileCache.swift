import Foundation

actor PublicProfileCache {
    static let shared = PublicProfileCache()

    private struct DiskSnapshot: Codable {
        let profiles: [PublicUserResponse]
    }

    private var cache: [String: PublicUserResponse] = [:]
    private var inFlightLoads: [LoadKey: Task<PublicUserResponse, Error>] = [:]
    private var unavailableProfiles: [LoadKey: Date] = [:]
    private var didHydrateFromDisk = false
    private let unavailableProfileRetryInterval: TimeInterval = 5 * 60
    private let fileManager = FileManager.default

    private nonisolated static var currentCacheNamespace: String {
        UserDefaults.standard.bool(forKey: "isDemoModeEnabled") ? "demo" : "live"
    }

    private func cacheURL(namespace: String) -> URL? {
        guard let directory = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }

        let targetDirectory = directory.appendingPathComponent("PublicProfileCache", isDirectory: true)
        if !fileManager.fileExists(atPath: targetDirectory.path) {
            try? fileManager.createDirectory(at: targetDirectory, withIntermediateDirectories: true)
        }

        return targetDirectory.appendingPathComponent("\(namespace).json")
    }
    
    func get(_ userId: String) -> PublicUserResponse? {
        hydrateFromDiskIfNeeded(namespace: Self.currentCacheNamespace)
        return cache[sanitizedUserId(userId)]
    }
    
    func profile(withUsername username: String) -> PublicUserResponse? {
        hydrateFromDiskIfNeeded(namespace: Self.currentCacheNamespace)
        guard !username.isEmpty else { return nil }
        return cache.values.first { ($0.username ?? "").lowercased() == username }
    }

    func insert(_ profile: PublicUserResponse) {
        let namespace = Self.currentCacheNamespace
        hydrateFromDiskIfNeeded(namespace: namespace)
        let sanitizedProfile = sanitizedProfile(profile)
        cache[sanitizedProfile.userId] = sanitizedProfile
        unavailableProfiles = unavailableProfiles.filter { $0.key.userId != sanitizedProfile.userId }
        saveToDisk(namespace: namespace)
    }

    func insert(contentsOf profiles: [PublicUserResponse]) {
        guard !profiles.isEmpty else { return }

        let namespace = Self.currentCacheNamespace
        hydrateFromDiskIfNeeded(namespace: namespace)

        var didChange = false
        for profile in profiles {
            let sanitizedProfile = sanitizedProfile(profile)
            guard !sanitizedProfile.userId.isEmpty else { continue }
            if cache[sanitizedProfile.userId] != sanitizedProfile {
                cache[sanitizedProfile.userId] = sanitizedProfile
                didChange = true
            }
            unavailableProfiles = unavailableProfiles.filter { $0.key.userId != sanitizedProfile.userId }
        }

        guard didChange else { return }
        saveToDisk(namespace: namespace)
    }

    func remove(_ userId: String) {
        let namespace = Self.currentCacheNamespace
        hydrateFromDiskIfNeeded(namespace: namespace)
        cache[sanitizedUserId(userId)] = nil
        saveToDisk(namespace: namespace)
    }

    func load(
        _ userId: String,
        accessContext: PublicProfileAccessContext = .publicLookup
    ) async throws -> PublicUserResponse {
        let key = sanitizedUserId(userId)
        let loadKey = LoadKey(userId: key, accessContext: accessContext)
        hydrateFromDiskIfNeeded(namespace: Self.currentCacheNamespace)

        if let cachedProfile = cache[key] {
            return cachedProfile
        }

        try throwIfTemporarilyUnavailable(loadKey)

        if let task = inFlightLoads[loadKey] {
            return try await task.value
        }

        return try await refresh(key, accessContext: accessContext)
    }

    func refresh(
        _ userId: String,
        accessContext: PublicProfileAccessContext = .publicLookup
    ) async throws -> PublicUserResponse {
        try await refresh(
            userId,
            accessContext: accessContext,
            shouldUseUnavailableCache: true,
            shouldRecordUnavailable: true
        )
    }

    func prefetch(_ userId: String) async {
        let key = sanitizedUserId(userId)
        hydrateFromDiskIfNeeded(namespace: Self.currentCacheNamespace)
        guard cache[key] == nil else { return }

        _ = try? await refresh(
            key,
            accessContext: .publicLookup,
            shouldUseUnavailableCache: false,
            shouldRecordUnavailable: false
        )
    }

    private func sanitizedUserId(_ userId: String) -> String {
        userId.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func hydrateFromDiskIfNeeded(namespace: String) {
        guard !didHydrateFromDisk else { return }
        didHydrateFromDisk = true

        guard let cacheURL = cacheURL(namespace: namespace),
              let data = try? Data(contentsOf: cacheURL),
              let snapshot = try? JSONDecoder().decode(DiskSnapshot.self, from: data) else {
            return
        }

        for profile in snapshot.profiles {
            let sanitizedProfile = sanitizedProfile(profile)
            guard !sanitizedProfile.userId.isEmpty else { continue }
            cache[sanitizedProfile.userId] = sanitizedProfile
        }
    }

    private func saveToDisk(namespace: String) {
        guard let cacheURL = cacheURL(namespace: namespace) else { return }

        let snapshot = DiskSnapshot(profiles: Array(cache.values))
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: cacheURL, options: [.atomic])
    }

    private func sanitizedProfile(_ profile: PublicUserResponse) -> PublicUserResponse {
        profile.trimmingWhitespace()
    }

    private func throwIfTemporarilyUnavailable(_ loadKey: LoadKey) throws {
        guard let failedAt = unavailableProfiles[loadKey] else { return }

        if Date().timeIntervalSince(failedAt) < unavailableProfileRetryInterval {
            throw APIClientError.httpStatus(404, body: "{\"detail\":\"User not found or profile is private\"}")
        }

        unavailableProfiles[loadKey] = nil
    }

    private func refresh(
        _ userId: String,
        accessContext: PublicProfileAccessContext,
        shouldUseUnavailableCache: Bool,
        shouldRecordUnavailable: Bool
    ) async throws -> PublicUserResponse {
        let key = sanitizedUserId(userId)
        let loadKey = LoadKey(userId: key, accessContext: accessContext)

        if shouldUseUnavailableCache {
            try throwIfTemporarilyUnavailable(loadKey)
        }

        if let task = inFlightLoads[loadKey] {
            return try await task.value
        }

        let task = Task {
            try await ProfileService().fetchPublicProfile(
                userId: key,
                accessContext: accessContext
            )
        }
        inFlightLoads[loadKey] = task

        do {
            let profile = sanitizedProfile(try await task.value)
            cache[profile.userId] = profile
            cache[key] = profile
            unavailableProfiles[loadKey] = nil
            inFlightLoads[loadKey] = nil
            saveToDisk(namespace: Self.currentCacheNamespace)
            return profile
        } catch {
            if shouldRecordUnavailable, Self.isUnavailableProfileError(error) {
                unavailableProfiles[loadKey] = Date()
            }
            inFlightLoads[loadKey] = nil
            throw error
        }
    }

    private static func isUnavailableProfileError(_ error: Error) -> Bool {
        guard let apiError = error as? APIClientError else {
            return false
        }

        switch apiError.statusCode {
        case 403, 404:
            return true
        default:
            return false
        }
    }

    private struct LoadKey: Hashable {
        let userId: String
        let accessContextIdentifier: String

        init(userId: String, accessContext: PublicProfileAccessContext) {
            self.userId = userId
            switch accessContext {
            case .publicLookup:
                accessContextIdentifier = "publicLookup"
            case .existingDirectChat:
                accessContextIdentifier = "existingDirectChat"
            }
        }
    }
}
