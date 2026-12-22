import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class GroupBoardStore {
    static let shared = GroupBoardStore()

    private(set) var overview: GroupOverview?
    private(set) var posts: [Int: GroupPost] = [:]
    private(set) var isLoaded = false
    private(set) var isRefreshing = false
    private(set) var problem: String?
    private(set) var now = Date()
    private(set) var focusRequest: Int?

    @ObservationIgnored private var backend: any GroupBoardBackend = GroupBoardRemoteBackend()
    @ObservationIgnored private var activeOwner: String?
    @ObservationIgnored private var cursor: Int?
    @ObservationIgnored private var cursorGroupID: Int?
    @ObservationIgnored private var pendingReads: Set<Int> = []
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var readTask: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var lifecycleObservers: [NSObjectProtocol] = []
    @ObservationIgnored private let socket = UserMessagingWebSocketClient.shared
    @ObservationIgnored private let subscriberID = UUID()
    @ObservationIgnored private var subscribedTopic: String?

    private init() {}

    var group: GroupOverview.Group? { overview?.group }
    var isAvailable: Bool { overview?.group != nil }
    var isStaff: Bool { overview?.isStaff ?? false }

    var bannerAnnouncements: [GroupPost] {
        GroupBannerQueue.announcements(Array(posts.values), now: now)
    }

    var announcements: [GroupPost] {
        posts.values.filter { $0.isAnnouncement && $0.isPublished }.sorted(by: Self.newestFirst)
    }

    var homework: [GroupPost] {
        posts.values.filter { $0.isHomework && $0.isPublished }.sorted { lhs, rhs in
            (lhs.lesson?.startsAt ?? lhs.createdAt) < (rhs.lesson?.startsAt ?? rhs.createdAt)
        }
    }

    var proposals: [GroupPost] {
        posts.values.filter { $0.status == .proposed }.sorted(by: Self.newestFirst)
    }

    var rejectedProposals: [GroupPost] {
        posts.values.filter { $0.status == .rejected && !isStaff }.sorted(by: Self.newestFirst)
    }

    var menuCount: Int {
        GroupBoardRules.menuCount(Array(posts.values), isStaff: isStaff, now: now)
    }

    func post(_ id: Int) -> GroupPost? { posts[id] }

    private static func newestFirst(_ lhs: GroupPost, _ rhs: GroupPost) -> Bool {
        lhs.createdAt == rhs.createdAt ? lhs.id > rhs.id : lhs.createdAt > rhs.createdAt
    }

    func activate(userID: String) {
        let isDemo = DemoModeStore.isEnabled
        let owner = isDemo ? "demo" : userID
        guard !owner.isEmpty else {
            deactivate()
            return
        }
        guard owner != activeOwner else {
            sync()
            return
        }
        deactivate()
        activeOwner = owner
        backend = GroupBoardBackendFactory.make()
        restore(owner: owner)
        observeLifecycle()
        sync()
    }

    func deactivate() {
        if subscribedTopic != nil {
            socket.removeTopicSubscriber(id: subscriberID)
            subscribedTopic = nil
        }
        for observer in lifecycleObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        lifecycleObservers = []
        [syncTask, readTask, saveTask].forEach { $0?.cancel() }
        syncTask = nil
        readTask = nil
        if activeOwner != nil { persistNow() }
        activeOwner = nil
        overview = nil
        posts = [:]
        cursor = nil
        cursorGroupID = nil
        pendingReads = []
        isLoaded = false
        problem = nil
        focusRequest = nil
    }

    private func observeLifecycle() {
        let center = NotificationCenter.default
        lifecycleObservers.append(center.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                let store = GroupBoardStore.shared
                store.now = Date()
                store.sync()
            }
        })
        lifecycleObservers.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { GroupBoardStore.shared.persistNow() }
        })
    }

    private func subscribeIfNeeded() {
        guard backend.isLive, let groupID = overview?.group?.id else {
            if subscribedTopic != nil {
                socket.removeTopicSubscriber(id: subscriberID)
                subscribedTopic = nil
            }
            return
        }
        let topic = "group:\(groupID)"
        guard topic != subscribedTopic else { return }
        if subscribedTopic == nil {
            socket.registerTopicSubscriber(
                id: subscriberID,
                topics: [topic],
                handler: { _, _ in
                    await GroupBoardStore.shared.sync()
                },
                onResubscribed: {
                    await GroupBoardStore.shared.sync()
                }
            )
        } else {
            socket.updateTopicSubscription(id: subscriberID, topics: [topic])
        }
        subscribedTopic = topic
    }

    func sync() {
        guard activeOwner != nil, syncTask == nil else { return }
        syncTask = Task { [weak self] in
            await self?.performSync()
            self?.syncTask = nil
        }
    }

    func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }
        if let syncTask {
            await syncTask.value
        } else {
            sync()
            await syncTask?.value
        }
    }

    private func performSync() async {
        now = Date()
        do {
            let overview = try await backend.overview()
            if overview != self.overview { self.overview = overview }
            subscribeIfNeeded()
            guard let groupID = overview.group?.id else {
                if !posts.isEmpty { posts = [:] }
                cursor = nil
                cursorGroupID = nil
                isLoaded = true
                problem = nil
                scheduleSave()
                return
            }
            let since = cursorGroupID == groupID ? cursor : nil
            let snapshot = try await backend.posts(since: since, groupID: groupID)
            apply(snapshot)
            problem = nil
            flushReads()
        } catch is CancellationError {
            return
        } catch {
            problem = (error as? LocalizedError)?.errorDescription
            isLoaded = true
        }
    }

    private func apply(_ snapshot: GroupPostsSnapshotDTO) {
        var next = GroupBoardRules.merge(known: posts, snapshot: snapshot.posts, full: snapshot.full)
        let read = Set(snapshot.readIds ?? []).union(pendingReads)
        let hidden = Set(snapshot.hiddenIds ?? [])
        for (id, post) in next {
            var updated = post
            if read.contains(id) { updated.isRead = true }
            updated.isHidden = hidden.contains(id)
            if updated != post { next[id] = updated }
        }
        if next != posts { posts = next }
        cursor = snapshot.cursor
        cursorGroupID = snapshot.groupId
        isLoaded = true
        scheduleSave()
    }

    private func upsert(_ dto: GroupPostDTO) {
        if dto.isDeleted {
            posts.removeValue(forKey: dto.id)
        } else if var post = dto.post {
            if pendingReads.contains(post.id) { post.isRead = true }
            posts[post.id] = post
        }
        scheduleSave()
    }

    func requestFocus(postID: Int) {
        focusRequest = postID
    }

    func takeFocusRequest() -> Int? {
        defer { focusRequest = nil }
        return focusRequest
    }

    func markRead(_ ids: [Int]) {
        var changed = false
        for id in ids {
            guard var post = posts[id], !post.isRead else { continue }
            post.isRead = true
            posts[id] = post
            pendingReads.insert(id)
            changed = true
        }
        guard changed else { return }
        scheduleSave()
        flushReads()
    }

    private func flushReads(attempt: Int = 0) {
        guard readTask == nil, activeOwner != nil, !pendingReads.isEmpty else { return }
        let ids = Array(pendingReads)
        readTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.backend.markRead(ids)
                self.pendingReads.subtract(ids)
                self.readTask = nil
                self.scheduleSave()
                self.flushReads()
            } catch let error as GroupBoardError where error.isPermanent {
                self.pendingReads.subtract(ids)
                self.readTask = nil
            } catch {
                self.readTask = nil
                let delays: [Double] = [2, 5, 15, 30, 60]
                try? await Task.sleep(for: .seconds(delays[min(attempt, delays.count - 1)]))
                guard !Task.isCancelled else { return }
                self.flushReads(attempt: attempt + 1)
            }
        }
    }

    @discardableResult
    func create(_ body: GroupPostBody) async throws -> GroupPost {
        let dto = try await backend.create(body)
        upsert(dto)
        guard let post = dto.post else { throw GroupBoardError.unavailable }
        afterHomeworkChange(post)
        return post
    }

    @discardableResult
    func update(postID: Int, _ body: GroupPostBody) async throws -> GroupPost {
        let dto = try await backend.update(postID: postID, body)
        upsert(dto)
        guard let post = dto.post else { throw GroupBoardError.notFound }
        afterHomeworkChange(post)
        return post
    }

    func delete(postID: Int) async throws {
        let wasHomework = posts[postID]?.isHomework ?? true
        try await backend.delete(postID: postID)
        posts.removeValue(forKey: postID)
        scheduleSave()
        if wasHomework { TasksStore.shared.sync() }
    }

    @discardableResult
    func resolve(postID: Int, approve: Bool, _ body: GroupPostBody = GroupPostBody()) async throws -> GroupPost? {
        var body = body
        body.approve = approve
        let dto = try await backend.resolve(postID: postID, body)
        upsert(dto)
        if let post = dto.post { afterHomeworkChange(post) }
        return dto.post
    }

    func restore(postID: Int) async throws {
        let dto = try await backend.restore(postID: postID)
        upsert(dto)
        if var post = posts[postID] {
            post.isHidden = false
            posts[postID] = post
        }
        TasksStore.shared.sync()
    }

    func noteHidden(postID: Int) {
        guard var post = posts[postID], !post.isHidden else { return }
        post.isHidden = true
        posts[postID] = post
        scheduleSave()
    }

    func lessonHomework(for lesson: TaskLessonLink) async -> [GroupPost] {
        let local = homework.filter { $0.lesson?.key == lesson.key }
        guard backend.isLive else { return local }
        do {
            let remote = try await backend.lessonHomework(day: TaskDates.dayString(lesson.day), pairNumber: lesson.pairNumber)
            return remote.compactMap(\.post)
        } catch {
            return local
        }
    }

    private func afterHomeworkChange(_ post: GroupPost) {
        if post.isHomework && post.isPublished { TasksStore.shared.sync() }
    }

    func setSubgroup(_ value: Int?) async throws {
        overview = try await backend.setSubgroup(value)
        cursor = nil
        sync()
        TasksStore.shared.sync()
    }

    func members() async throws -> [GroupMember] {
        try await backend.members()
    }

    func setAssistant(userID: String, isAssistant: Bool) async throws {
        overview = try await backend.setAssistant(userID: userID, isAssistant: isAssistant)
    }

    func upload(data: Data, fileName: String, mimeType: String,
                progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> TaskSharedAttachment {
        try await backend.upload(data: data, fileName: fileName, mimeType: mimeType, progress: progress)
    }

    nonisolated private struct Persisted: Codable, Sendable {
        var overview: GroupOverview?
        var posts: [GroupPost]
        var cursor: Int?
        var cursorGroupID: Int?
        var pendingReads: [Int]
    }

    private static func fileURL(owner: String) -> URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let directory = support.appendingPathComponent("GroupBoard", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let safe = owner.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" }
        return directory.appendingPathComponent("group-\(String(safe)).json")
    }

    private func restore(owner: String) {
        guard let url = Self.fileURL(owner: owner),
              let data = try? Data(contentsOf: url),
              let persisted = try? JSONDecoder().decode(Persisted.self, from: data) else {
            return
        }
        overview = persisted.overview
        posts = Dictionary(uniqueKeysWithValues: persisted.posts.map { ($0.id, $0) })
        cursor = persisted.cursor
        cursorGroupID = persisted.cursorGroupID
        pendingReads = Set(persisted.pendingReads)
        isLoaded = true
        subscribeIfNeeded()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.persistNow()
        }
    }

    private func persistNow() {
        guard let owner = activeOwner, let url = Self.fileURL(owner: owner) else { return }
        let persisted = Persisted(
            overview: overview,
            posts: Array(posts.values),
            cursor: cursor,
            cursorGroupID: cursorGroupID,
            pendingReads: Array(pendingReads)
        )
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(persisted) {
                try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
        }
    }
}
