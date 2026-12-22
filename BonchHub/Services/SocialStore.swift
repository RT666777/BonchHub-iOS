import Combine
import Foundation
import SwiftUI

@MainActor
final class SocialStore: ObservableObject {
    static let shared = SocialStore()

    @Published private(set) var me: SocialMe?
    @Published private(set) var requestPreview: [SocialPerson] = []

    let changes = PassthroughSubject<String?, Never>()

    private let socket = UserMessagingWebSocketClient.shared
    private let subscriberID = UUID()
    private var isSubscribed = false
    private var activeOwner: String?
    private var refreshTask: Task<Void, Never>?
    private var foregroundObserver: (any NSObjectProtocol)?

    static let previewLimit = 3

    var unseenRequests: Int { me?.unseenRequests ?? 0 }
    var incomingRequests: Int { me?.incomingRequests ?? 0 }

    private init() {}

    func activate(userID: String) {
        let isDemo = DemoModeStore.isEnabled
        let owner = isDemo ? "demo" : userID
        guard !owner.isEmpty else {
            deactivate()
            return
        }
        guard owner != activeOwner else {
            refresh()
            return
        }
        deactivate()
        activeOwner = owner
        if !isDemo {
            subscribe(userID: userID)
        }
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { SocialStore.shared.refresh() }
        }
        refresh()
    }

    func deactivate() {
        if isSubscribed {
            socket.removeTopicSubscriber(id: subscriberID)
            isSubscribed = false
        }
        if let foregroundObserver {
            NotificationCenter.default.removeObserver(foregroundObserver)
        }
        foregroundObserver = nil
        refreshTask?.cancel()
        refreshTask = nil
        activeOwner = nil
        me = nil
        requestPreview = []
    }

    private func subscribe(userID: String) {
        isSubscribed = true
        socket.registerTopicSubscriber(
            id: subscriberID,
            topics: ["social:\(userID)"],
            handler: { [weak self] _, data in
                await self?.applyFrame(data)
            },
            onResubscribed: { [weak self] in
                await self?.refresh(announce: true)
            }
        )
    }

    private nonisolated struct Frame: Decodable {
        let type: String
        let peerUserId: String?
        let counts: SocialMe?
    }

    private func applyFrame(_ data: Data) {
        guard let frame = try? JSONDecoder().decode(Frame.self, from: data), frame.type == "social_changed" else {
            return
        }
        if let counts = frame.counts {
            apply(counts)
        }
        refresh()
        changes.send(frame.peerUserId)
    }

    func refresh(announce: Bool = false) {
        guard activeOwner != nil else { return }
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            do {
                let me = try await SocialService.shared.me()
                guard let self, !Task.isCancelled else { return }
                self.apply(me)
                await self.loadPreview(expected: me.incomingRequests)
                if announce { self.changes.send(nil) }
            } catch where !error.isCancellation {
                print("[SocialStore] Failed to load social counts: \(error)")
            } catch {}
        }
    }

    private func loadPreview(expected: Int) async {
        guard expected > 0 else {
            if !requestPreview.isEmpty { requestPreview = [] }
            return
        }
        do {
            let page = try await SocialService.shared.requests(.incoming, offset: 0, limit: Self.previewLimit)
            guard !Task.isCancelled else { return }
            if page.users != requestPreview { requestPreview = page.users }
        } catch where !error.isCancellation {
            print("[SocialStore] Failed to load request preview: \(error)")
        } catch {}
    }

    private func apply(_ new: SocialMe) {
        guard new != me else { return }
        withAnimation(.smooth(duration: 0.35)) {
            me = new
            if new.incomingRequests == 0 { requestPreview = [] }
        }
    }

    func markRequestsSeen() {
        guard activeOwner != nil else { return }
        if var current = me, current.unseenRequests > 0 {
            current.unseenRequests = 0
            apply(current)
        }
        Task {
            do {
                apply(try await SocialService.shared.markRequestsSeen())
            } catch where !error.isCancellation {
                print("[SocialStore] Failed to mark requests seen: \(error)")
            } catch {}
        }
    }

    @discardableResult
    func perform(_ action: SocialAction, userId: String) async throws -> SocialRelation {
        let relation = try await SocialService.shared.perform(action, userId: userId)
        refresh()
        changes.send(userId)
        return relation
    }
}
