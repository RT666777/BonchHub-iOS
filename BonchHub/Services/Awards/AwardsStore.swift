import Combine
import Foundation
import SwiftUI
import UIKit

@MainActor
final class AwardsStore: ObservableObject {
    static let shared = AwardsStore(repository: { AwardsRepositoryProvider.current() })

    @Published private(set) var awardsByUser: [String: [UserAward]] = [:]
    @Published private(set) var pinLimit = UserAward.defaultPinLimit
    @Published private(set) var cardStickerLimit = AwardCardPlacement.defaultLimit

    private let repositoryProvider: @Sendable () -> any AwardsRepository
    private var repository: any AwardsRepository { repositoryProvider() }
    private var loadTasks: [String: Task<Void, Never>] = [:]
    private var lastForegroundRefresh: Date?
    private var observers: [NSObjectProtocol] = []

    private static let foregroundRefreshInterval: TimeInterval = 5 * 60

    init(repository: @escaping @Sendable () -> any AwardsRepository) {
        repositoryProvider = repository
    }

    func startObservingApp() {
        guard observers.isEmpty else { return }
        observers.append(NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                AwardsStore.shared.refreshOwnAwards()
            }
        })
    }

    func awards(for subject: AwardsSubject) -> [UserAward] {
        (awardsByUser[subject.userId] ?? []).visible(to: subject.audience)
    }

    func load(userId: String) async {
        let trimmed = userId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if let running = loadTasks[trimmed] {
            await running.value
            return
        }

        let repository = repository
        let task = Task {
            do {
                let profile = try await repository.profile(userId: trimmed)
                self.apply(profile, for: trimmed)
            } catch {
                guard !error.isCancellation else { return }
                print("[AwardsStore] Не удалось загрузить награды \(trimmed): \(error)")
            }
        }
        loadTasks[trimmed] = task
        await task.value
        loadTasks[trimmed] = nil
    }

    func reloadLoaded() async {
        for userId in awardsByUser.keys {
            await load(userId: userId)
        }
    }

    private func refreshOwnAwards() {
        let client = APIClient.shared
        guard client.hasAuthenticatedSession, let userId = client.authenticatedUserId, !userId.isEmpty else { return }
        if let last = lastForegroundRefresh, Date().timeIntervalSince(last) < Self.foregroundRefreshInterval {
            return
        }
        lastForegroundRefresh = Date()
        Task { await load(userId: userId) }
    }

    func setPinned(_ isPinned: Bool, userAwardId: UserAward.ID, ownerId: String) async throws {
        guard let current = awardsByUser[ownerId]?.first(where: { $0.id == userAwardId }) else {
            throw AwardsError.awardNotFound
        }
        guard current.isPinned != isPinned else { return }
        if isPinned, !canPin(ownerId: ownerId) {
            throw AwardsError.pinLimitReached(pinLimit)
        }

        var optimistic = current
        optimistic.pinnedAt = isPinned ? Date() : nil
        if isPinned { optimistic.isHidden = false }

        try await mutate(ownerId: ownerId, optimistic: optimistic, rollback: current) { repository in
            try await repository.setPinned(isPinned, userAwardId: userAwardId)
        }
    }

    func setHidden(_ isHidden: Bool, userAwardId: UserAward.ID, ownerId: String) async throws {
        guard let current = awardsByUser[ownerId]?.first(where: { $0.id == userAwardId }) else {
            throw AwardsError.awardNotFound
        }
        guard current.isHidden != isHidden else { return }

        var optimistic = current
        optimistic.isHidden = isHidden
        if isHidden {
            optimistic.pinnedAt = nil
            optimistic.cardSticker = nil
        }

        try await mutate(ownerId: ownerId, optimistic: optimistic, rollback: current) { repository in
            try await repository.setHidden(isHidden, userAwardId: userAwardId)
        }
    }

    func cardStickers(for subject: AwardsSubject) -> [UserAward] {
        awards(for: subject).cardStickers()
    }

    func setCardStickers(_ layout: [(userAwardId: UserAward.ID, placement: AwardCardPlacement)], ownerId: String) async throws {
        guard let current = awardsByUser[ownerId] else { throw AwardsError.awardNotFound }
        guard layout.count <= cardStickerLimit else { throw AwardsError.cardStickerLimitReached(cardStickerLimit) }
        var placements: [UserAward.ID: AwardCardPlacement] = [:]
        for (z, item) in layout.enumerated() {
            var placement = item.placement
            placement.z = z
            placements[item.userAwardId] = placement
        }
        let optimistic = current.map { award -> UserAward in
            var award = award
            award.cardSticker = placements[award.id]
            return award
        }
        awardsByUser[ownerId] = optimistic
        do {
            let profile = try await repository.setCardStickers(layout)
            apply(profile, for: ownerId)
        } catch {
            if awardsByUser[ownerId] == optimistic {
                awardsByUser[ownerId] = current
            }
            throw error
        }
    }

    func canPin(ownerId: String) -> Bool {
        let pinnedCount = awardsByUser[ownerId]?.filter(\.isPinned).count ?? 0
        return pinnedCount < pinLimit
    }

    private func mutate(
        ownerId: String,
        optimistic: UserAward,
        rollback: UserAward,
        request: @escaping (any AwardsRepository) async throws -> UserAward
    ) async throws {
        replace(optimistic, ownerId: ownerId)
        do {
            let confirmed = try await request(repository)
            replace(confirmed, ownerId: ownerId)
        } catch {
            replace(rollback, ownerId: ownerId)
            throw error
        }
    }

    private func replace(_ award: UserAward, ownerId: String) {
        guard var list = awardsByUser[ownerId],
              let index = list.firstIndex(where: { $0.id == award.id })
        else { return }
        list[index] = award
        awardsByUser[ownerId] = list.sortedForDisplay()
    }

    private func apply(_ profile: AwardsProfile, for userId: String) {
        let sorted = profile.awards.sortedForDisplay()
        if pinLimit != profile.pinLimit {
            pinLimit = profile.pinLimit
        }
        if cardStickerLimit != profile.cardStickerLimit {
            cardStickerLimit = profile.cardStickerLimit
        }
        AwardStickerLibrary.shared.prefetch(sorted.map(\.award.sticker))
        if awardsByUser[userId] != sorted {
            awardsByUser[userId] = sorted
        }
    }
}

extension View {
    func loadsAwards(userId: String) -> some View {
        task(id: userId) {
            await AwardsStore.shared.load(userId: userId)
        }
    }
}
