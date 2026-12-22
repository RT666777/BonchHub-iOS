import Foundation
import UIKit

@MainActor
final class DatingDemoBackend: DatingBackend {
    private let userID: String
    private var viewer: DatingViewerContext
    private let directory: URL

    private var own: DatingOwnProfile?
    private var blockedIDs: [String] = []

    private var likedIDs: Set<String> = []
    private var skippedIDs: [String] = []
    private var likesSentAt: [Date] = []
    private var matchedIDs: Set<String> = []
    private var matchList: [DatingMatch] = []
    private var sent: [DatingSentLike] = []
    private var dismissedLikeIDs: Set<String> = []
    private var seenLikeIDs: Set<String> = []

    private static let latency: Duration = .milliseconds(350)
    private static let pageSize = 6

    init(userID: String, viewer: DatingViewerContext) {
        self.userID = userID
        self.viewer = viewer
        self.directory = Self.directory(for: userID)
        loadFromDisk()
    }

    func update(viewer: DatingViewerContext) {
        self.viewer = viewer
    }

    func me() async throws -> DatingOwnProfile? {
        try await Task.sleep(for: Self.latency)
        return own
    }

    func save(_ draft: DatingProfileDraft) async throws -> DatingOwnProfile {
        try await Task.sleep(for: Self.latency)
        let normalized = DatingRules.normalized(draft)
        if let issue = DatingRules.issues(normalized).first {
            throw DatingError.refused(message: issue.message)
        }
        let previousPhotos = own?.content.photos ?? []
        var profile = own ?? DatingOwnProfile(
            userID: userID,
            firstName: viewer.firstName,
            content: normalized,
            status: .active,
            academic: nil,
            isVerifiedStudent: viewer.isVerifiedStudent,
            createdAt: Date()
        )
        profile.firstName = viewer.firstName
        profile.content = normalized
        profile.academic = normalized.showsAcademic ? viewer.academic : nil
        profile.isVerifiedStudent = viewer.isVerifiedStudent
        own = profile
        removeUnusedPhotos(previous: previousPhotos, current: normalized.photos)
        persist()
        return profile
    }

    func uploadPhoto(_ photo: PreparedPhoto) async throws -> DatingPhoto {
        let id = UUID().uuidString
        let folder = directory.appendingPathComponent("photos", isDirectory: true)
        let url = folder.appendingPathComponent("\(id).jpg")
        let data = photo.uploadData
        try await Task.detached(priority: .userInitiated) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        }.value
        ImageCacheService.shared.store(photo.displayImage, for: url)
        return DatingPhoto(id: id, url: url)
    }

    func setPaused(_ paused: Bool) async throws -> DatingOwnProfile {
        try await Task.sleep(for: Self.latency)
        guard var profile = own else { throw DatingError.profileRequired }
        if case .hiddenByModeration = profile.status { return profile }
        profile.status = paused ? .paused : .active
        own = profile
        persist()
        return profile
    }

    func deleteProfile() async throws {
        try await Task.sleep(for: Self.latency)
        own = nil
        likedIDs = []
        skippedIDs = []
        matchedIDs = []
        matchList = []
        sent = []
        dismissedLikeIDs = []
        seenLikeIDs = []
        try? FileManager.default.removeItem(at: directory.appendingPathComponent("photos", isDirectory: true))
        persist()
    }

    func deck(mode: DatingMode?, filters: DatingFilters, cursor: String?) async throws -> DatingDeckPage {
        try await Task.sleep(for: Self.latency)
        guard let me = viewerCandidate else { throw DatingError.profileRequired }
        let pendingIncoming = Set(currentIncoming().map(\.profile.id))
        let excluded = likedIDs.union(skippedIDs).union(blockedIDs).union(matchedIDs).union(pendingIncoming)
        let visible = DatingMockData.seeds
            .map(\.candidate)
            .filter { !excluded.contains($0.profile.id) }
            .filter { DatingRules.isVisible($0, to: me, mode: mode, filters: filters) }
            .map(\.profile)

        let start = cursor.flatMap { id in visible.firstIndex { $0.id == id }.map { $0 + 1 } } ?? 0
        let page = Array(visible.dropFirst(start).prefix(Self.pageSize))
        let hasMore = start + page.count < visible.count
        return DatingDeckPage(
            profiles: page,
            nextCursor: hasMore ? page.last?.id : nil,
            quota: quota,
            hasSkipped: !skippedIDs.isEmpty
        )
    }

    func like(userID other: String, target: DatingLikeTarget, comment: String?, mode: DatingMode?) async throws -> DatingLikeResult {
        try await Task.sleep(for: Self.latency)
        guard let me = viewerCandidate else { throw DatingError.profileRequired }
        guard let seed = DatingMockData.seeds.first(where: { $0.candidate.profile.id == other }),
              !blockedIDs.contains(other) else {
            throw DatingError.notFound
        }

        let incoming = currentIncoming().first { $0.profile.id == other }
        if incoming == nil {
            guard !quota.isExhausted else { throw DatingError.quotaExhausted(resetsAt: quota.resetsAt) }
            likesSentAt.append(Date())
        }
        likedIDs.insert(other)
        skippedIDs.removeAll { $0 == other }

        let trimmed = comment?.trimmingCharacters(in: .whitespacesAndNewlines)
        let sharedMode = mode ?? DatingRules.sharedMode(me, seed.candidate, preferred: nil) ?? me.profile.modes.first ?? .friendship

        let cleanComment = trimmed?.isEmpty == false ? trimmed : nil
        if let incoming {
            let match = DatingMatch(
                id: "match-\(other)",
                profile: incoming.profile,
                target: incoming.target,
                startedByMe: false,
                comment: incoming.comment,
                mode: incoming.mode,
                peerUserID: other,
                createdAt: Date()
            )
            remember(match)
            return .matched(match, quota)
        }
        if seed.likesMe {
            let match = DatingMatch(
                id: "match-\(other)",
                profile: seed.candidate.profile,
                target: target,
                startedByMe: true,
                comment: cleanComment,
                mode: sharedMode,
                peerUserID: other,
                createdAt: Date()
            )
            remember(match)
            return .matched(match, quota)
        }
        sent.removeAll { $0.id == other }
        sent.insert(
            DatingSentLike(
                id: other,
                profile: seed.candidate.profile,
                target: target,
                comment: cleanComment,
                mode: sharedMode,
                createdAt: Date()
            ),
            at: 0
        )
        return .sent(quota)
    }

    func skip(userID other: String) async throws {
        skippedIDs.removeAll { $0 == other }
        skippedIDs.append(other)
    }

    func undoSkip(userID other: String) async throws {
        skippedIDs.removeAll { $0 == other }
    }

    func resetSkipped() async throws {
        try await Task.sleep(for: Self.latency)
        skippedIDs = []
    }

    func incomingLikes(cursor: String?) async throws -> DatingLikesPage {
        try await Task.sleep(for: Self.latency)
        guard own != nil else { throw DatingError.profileRequired }
        return DatingLikesPage(likes: currentIncoming(), nextCursor: nil)
    }

    func markLikesSeen(_ ids: [String]) async throws {
        seenLikeIDs.formUnion(ids)
    }

    func dismissLike(id: String) async throws {
        dismissedLikeIDs.insert(id)
    }

    func matches() async throws -> [DatingMatch] {
        try await Task.sleep(for: Self.latency)
        return matchList.filter { !blockedIDs.contains($0.peerUserID) }
    }

    func sentLikes() async throws -> [DatingSentLike] {
        try await Task.sleep(for: Self.latency)
        return sent.filter { !blockedIDs.contains($0.id) }
    }

    func withdrawLike(userID other: String) async throws {
        try await Task.sleep(for: Self.latency)
        sent.removeAll { $0.id == other }
        if !skippedIDs.contains(other) { skippedIDs.append(other) }
    }

    private func remember(_ match: DatingMatch) {
        matchedIDs.insert(match.peerUserID)
        sent.removeAll { $0.id == match.peerUserID }
        matchList.removeAll { $0.peerUserID == match.peerUserID }
        matchList.insert(match, at: 0)
    }

    private func currentIncoming() -> [DatingIncomingLike] {
        guard let own, !own.content.photos.isEmpty, let me = viewerCandidate else { return [] }
        let photos = own.content.photos
        let answers = own.content.answers
        let now = Date()
        return DatingMockData.seeds.compactMap { seed -> DatingIncomingLike? in
            guard let incoming = seed.incoming else { return nil }
            let profile = seed.candidate.profile
            let id = "like-\(profile.id)"
            guard !blockedIDs.contains(profile.id), !matchedIDs.contains(profile.id),
                  !dismissedLikeIDs.contains(id), !likedIDs.contains(profile.id) else { return nil }

            let target: DatingLikeTarget
            switch incoming.target {
            case .mainPhoto: target = .photo(id: photos[0].id)
            case .lastPhoto: target = .photo(id: photos[photos.count - 1].id)
            case .firstAnswer: target = answers.first.map { .prompt(id: $0.promptID) } ?? .photo(id: photos[0].id)
            case .lastAnswer: target = answers.last.map { .prompt(id: $0.promptID) } ?? .photo(id: photos[0].id)
            }
            guard let mode = DatingRules.sharedMode(me, seed.candidate, preferred: nil) else { return nil }
            return DatingIncomingLike(
                id: id,
                profile: profile,
                target: target,
                comment: incoming.comment,
                mode: mode,
                createdAt: now.addingTimeInterval(-incoming.hoursAgo * 3600),
                isNew: !seenLikeIDs.contains(id)
            )
        }
    }

    func block(userID other: String) async throws {
        try await Task.sleep(for: Self.latency)
        if !blockedIDs.contains(other) { blockedIDs.append(other) }
        persist()
    }

    func unblock(userID other: String) async throws {
        try await Task.sleep(for: Self.latency)
        blockedIDs.removeAll { $0 == other }
        likedIDs.remove(other)
        skippedIDs.removeAll { $0 == other }
        persist()
    }

    func blocked() async throws -> [DatingProfile] {
        try await Task.sleep(for: Self.latency)
        return blockedIDs.compactMap { id in
            DatingMockData.seeds.first { $0.candidate.profile.id == id }?.candidate.profile
        }
    }

    private var quota: DatingQuota {
        DatingRules.quota(likesSentAt: likesSentAt, now: Date())
    }

    private var viewerCandidate: DatingRules.Candidate? {
        guard let own else { return nil }
        let preview = DatingProfile(
            id: userID,
            firstName: own.firstName,
            age: own.content.birthDate.map { DatingRules.age(birth: $0, now: Date()) } ?? 0,
            modes: own.content.modes,
            photos: own.content.photos,
            about: own.content.about,
            answers: own.content.answers,
            interestIDs: own.content.interestIDs,
            academic: own.academic,
            isVerifiedStudent: own.isVerifiedStudent
        )
        return DatingRules.Candidate(
            profile: preview,
            gender: own.content.gender,
            audience: own.content.audience,
            groupID: viewer.groupID,
            hidesFromClassmates: own.content.hidesFromClassmates
        )
    }

    private struct Stored: Codable {
        var own: DatingOwnProfile?
        var blockedIDs: [String]
    }

    nonisolated static var rootDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Dating", isDirectory: true)
    }

    nonisolated static func directory(for userID: String) -> URL {
        let safe = userID.unicodeScalars
            .map { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" ? String($0) : "_" }
            .joined()
        return rootDirectory.appendingPathComponent(safe.isEmpty ? "anonymous" : safe, isDirectory: true)
    }

    nonisolated static func eraseAll() {
        try? FileManager.default.removeItem(at: rootDirectory)
    }

    private var stateURL: URL { directory.appendingPathComponent("state.json") }

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: stateURL),
              let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return }
        own = stored.own
        own?.content.photos = stored.own?.content.photos.map { Self.relocated($0, userID: userID) } ?? []
        blockedIDs = stored.blockedIDs
    }

    nonisolated static func relocated(_ photo: DatingPhoto, userID: String) -> DatingPhoto {
        guard photo.url.isFileURL else { return photo }
        let url = directory(for: userID)
            .appendingPathComponent("photos", isDirectory: true)
            .appendingPathComponent(photo.url.lastPathComponent)
        return DatingPhoto(id: photo.id, url: url)
    }

    private func persist() {
        let stored = Stored(own: own, blockedIDs: blockedIDs)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(stored)
            try data.write(to: stateURL, options: .atomic)
        } catch {
            print("[Dating] Не удалось сохранить анкету: \(error)")
        }
    }

    private func removeUnusedPhotos(previous: [DatingPhoto], current: [DatingPhoto]) {
        let kept = Set(current.map(\.id))
        for photo in previous where !kept.contains(photo.id) && photo.url.isFileURL {
            try? FileManager.default.removeItem(at: photo.url)
        }
    }
}
