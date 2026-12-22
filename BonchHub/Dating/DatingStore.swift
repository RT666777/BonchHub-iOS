import Foundation
import Observation

@MainActor
@Observable
final class DatingStore {
    static let shared = DatingStore()

    enum Phase: Equatable {
        case idle
        case loading
        case signedOut
        case needsProfile
        case ready
        case failed(String)
    }

    enum LoadState: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var own: DatingOwnProfile?

    private(set) var deck: [DatingProfile] = [] {
        didSet { prefetchUpcomingPhotos() }
    }
    private(set) var deckState: LoadState = .loading
    private(set) var deckHasSkipped = false
    private(set) var quota: DatingQuota?
    private(set) var undoCandidate: DatingProfile?
    private var deckCursor: String?
    private var isLoadingMore = false
    private var deckGeneration = 0
    private var locallyRemovedIDs: Set<String> = []
    private var undoExpiry: Task<Void, Never>?
    private(set) var likeTick = 0
    private(set) var skipTick = 0

    private(set) var likes: [DatingIncomingLike] = []
    private(set) var likesState: LoadState = .loading
    private(set) var unseenLikesCount = 0
    private(set) var matches: [DatingMatch] = []
    private(set) var sentLikes: [DatingSentLike] = []

    var presentedMatch: DatingMatch?
    var pendingChatRoute: UserMessagingRoute?
    private(set) var blockedProfiles: [DatingProfile] = []
    private(set) var blockedState: LoadState = .loading
    var toast: ToastMessage?

    var filters: DatingFilters = .default {
        didSet {
            guard filters != oldValue else { return }
            persistFilters()
            Task { await reloadDeck() }
        }
    }

    var wizardDraft = DatingProfileDraft() {
        didSet { persistWizard() }
    }
    var wizardStep = 0 {
        didSet { persistWizard() }
    }

    private var backend: (any DatingBackend)?
    private(set) var userID: String?
    private var viewer: DatingViewerContext?
    private var session = 0
    private var refreshTask: Task<Void, Never>?
    private var lastRefresh: Date?
    private static let freshness: TimeInterval = 60

    func start(userID rawUserID: String, viewer: DatingViewerContext) async {
        let userID = rawUserID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !userID.isEmpty else {
            clearSession()
            phase = .signedOut
            return
        }
        if userID != self.userID || backend == nil {
            clearSession()
            self.userID = userID
            self.viewer = viewer
            backend = DatingBackendFactory.make(userID: userID, viewer: viewer)
            restoreLocalState()
            phase = .loading
        } else if viewer != self.viewer {
            self.viewer = viewer
            (backend as? DatingDemoBackend)?.update(viewer: viewer)
        }
        await refresh()
    }

    private func refresh() async {
        if let refreshTask {
            await refreshTask.value
            return
        }
        if let lastRefresh, Date().timeIntervalSince(lastRefresh) < Self.freshness,
           phase == .ready || phase == .needsProfile {
            return
        }
        let task = Task { await loadMe() }
        refreshTask = task
        await task.value
        if refreshTask == task { refreshTask = nil }
    }

    func retry() async {
        guard let userID, let viewer else { return }
        backend = nil
        await start(userID: userID, viewer: viewer)
    }

    private func loadMe() async {
        guard let backend else { return }
        let session = session
        do {
            let loaded = try await backend.me()
            guard session == self.session else { return }
            own = loaded
            if loaded == nil {
                phase = .needsProfile
            } else {
                async let deckLoad: Void = reloadDeck(keepingCurrent: true)
                async let likesLoad: Void = reloadLikes()
                _ = await (deckLoad, likesLoad)
                guard session == self.session else { return }
                phase = .ready
            }
            lastRefresh = Date()
        } catch {
            guard !error.isCancellation, session == self.session else { return }
            if own == nil { phase = .failed(Self.message(for: error)) }
        }
    }

    func reset() {
        clearSession()
        userID = nil
        viewer = nil
        phase = .idle
        DatingDemoBackend.eraseAll()
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(Self.defaultsPrefix) {
            defaults.removeObject(forKey: key)
        }
    }

    private func clearSession() {
        session += 1
        refreshTask?.cancel()
        refreshTask = nil
        lastRefresh = nil
        backend = nil
        own = nil
        deck = []
        deckState = .loading
        deckCursor = nil
        deckGeneration += 1
        locallyRemovedIDs = []
        deckHasSkipped = false
        quota = nil
        undoCandidate = nil
        undoExpiry?.cancel()
        likes = []
        likesState = .loading
        unseenLikesCount = 0
        matches = []
        sentLikes = []
        presentedMatch = nil
        pendingChatRoute = nil
        blockedProfiles = []
        blockedState = .loading
    }

    func publish(_ draft: DatingProfileDraft) async throws {
        guard let backend else { throw DatingError.signInRequired }
        own = try await backend.save(draft)
        async let deckLoad: Void = reloadDeck()
        async let likesLoad: Void = reloadLikes()
        _ = await (deckLoad, likesLoad)
        await preloadFirstDeckPhoto()
        lastRefresh = Date()
    }

    func showPublished() {
        guard own != nil else { return }
        phase = .ready
    }

    func clearWizardDraft() {
        wizardDraft = DatingProfileDraft()
        wizardStep = 0
    }

    private func preloadFirstDeckPhoto() async {
        guard let url = deck.first?.mainPhoto?.url, url.scheme != DatingDemoArt.scheme,
              ImageCacheService.shared.memoryImage(for: url) == nil else { return }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { _ = await ImageCacheService.shared.image(for: url) }
            group.addTask { try? await Task.sleep(for: .seconds(1.5)) }
            await group.next()
            group.cancelAll()
        }
    }

    func update(_ draft: DatingProfileDraft) async throws {
        guard let backend else { throw DatingError.signInRequired }
        let modesChanged = draft.modes != own?.content.modes
            || draft.gender != own?.content.gender
            || draft.audience != own?.content.audience
            || draft.hidesFromClassmates != own?.content.hidesFromClassmates
        own = try await backend.save(draft)
        if let mode = filters.mode, !draft.modes.contains(mode) {
            filters.mode = nil
        } else if modesChanged {
            Task { await reloadDeck() }
        }
        Task { await reloadLikes() }
    }

    func uploadPhoto(_ photo: PreparedPhoto) async throws -> DatingPhoto {
        guard let backend else { throw DatingError.signInRequired }
        return try await backend.uploadPhoto(photo)
    }

    func setPaused(_ paused: Bool) async {
        guard let backend else { return }
        do {
            own = try await backend.setPaused(paused)
        } catch {
            show(error)
        }
    }

    func deleteProfile() async {
        guard let backend else { return }
        do {
            try await backend.deleteProfile()
            own = nil
            deckGeneration += 1
            deck = []
            deckState = .loading
            likes = []
            likesState = .loading
            matches = []
            sentLikes = []
            undoCandidate = nil
            unseenLikesCount = 0
            filters = .default
            phase = .needsProfile
        } catch {
            show(error)
        }
    }

    var ownPreview: DatingProfile? {
        own.map { Self.preview(of: $0.content, own: $0, firstName: $0.firstName) }
    }

    func preview(of draft: DatingProfileDraft) -> DatingProfile {
        Self.preview(of: draft, own: own, firstName: viewer?.firstName ?? own?.firstName ?? "")
    }

    private static func preview(of draft: DatingProfileDraft, own: DatingOwnProfile?, firstName: String) -> DatingProfile {
        let viewerAcademic = DatingStore.shared.viewer?.academic ?? own?.academic
        return DatingProfile(
            id: own?.userID ?? DatingStore.shared.userID ?? "me",
            firstName: firstName.isEmpty ? "Вы" : firstName,
            age: draft.birthDate.map { DatingRules.age(birth: $0, now: Date()) } ?? 0,
            modes: DatingMode.allCases.filter(draft.modes.contains),
            photos: draft.photos,
            about: draft.about.trimmingCharacters(in: .whitespacesAndNewlines),
            answers: draft.answers.filter { !$0.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty },
            interestIDs: draft.interestIDs,
            academic: draft.showsAcademic ? viewerAcademic : nil,
            isVerifiedStudent: DatingStore.shared.viewer?.isVerifiedStudent ?? own?.isVerifiedStudent ?? false
        )
    }

    var availableModes: [DatingMode] { own?.content.modes ?? [] }

    func reloadDeck(keepingCurrent: Bool = false) async {
        guard let backend, own != nil else { return }
        deckGeneration += 1
        let generation = deckGeneration
        if deckState != .loaded { deckState = .loading }
        do {
            let page = try await backend.deck(mode: filters.mode, filters: filters, cursor: nil)
            guard generation == deckGeneration else { return }
            var profiles = page.profiles.filter { !locallyRemovedIDs.contains($0.id) }
            if keepingCurrent, let current = deck.first {
                profiles.removeAll { $0.id == current.id }
                profiles.insert(current, at: 0)
            }
            if profiles != deck { deck = profiles }
            deckCursor = page.nextCursor
            deckHasSkipped = page.hasSkipped
            quota = page.quota
            deckState = .loaded
        } catch {
            guard !error.isCancellation, generation == deckGeneration else { return }
            if deckState != .loaded { deckState = .failed(Self.message(for: error)) }
        }
    }

    private func loadMoreIfNeeded() async {
        guard let backend, deck.count < 3, let cursor = deckCursor, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let generation = deckGeneration
        do {
            let page = try await backend.deck(mode: filters.mode, filters: filters, cursor: cursor)
            guard generation == deckGeneration else { return }
            let known = Set(deck.map(\.id)).union(locallyRemovedIDs)
            deck.append(contentsOf: page.profiles.filter { !known.contains($0.id) })
            deckCursor = page.nextCursor
            deckHasSkipped = page.hasSkipped
            quota = page.quota
        } catch {
        }
    }

    func like(_ profile: DatingProfile, target: DatingLikeTarget, comment: String?) async throws {
        guard let backend else { throw DatingError.signInRequired }
        do {
            let result = try await backend.like(
                userID: profile.id,
                target: target,
                comment: comment,
                mode: filters.mode
            )
            quota = result.quota
            likeTick += 1
            if case let .matched(match, _) = result {
                pendingMatch = match
            }
            Task { await reloadConnections() }
        } catch let DatingError.quotaExhausted(resetsAt) {
            if let quota { self.quota = DatingQuota(limit: quota.limit, remaining: 0, resetsAt: resetsAt) }
            throw DatingError.quotaExhausted(resetsAt: resetsAt)
        }
    }

    private var pendingMatch: DatingMatch?

    func completeLike(_ profileID: String) {
        deck.removeAll { $0.id == profileID }
        if let pendingMatch {
            presentedMatch = pendingMatch
            self.pendingMatch = nil
        }
        Task { await loadMoreIfNeeded() }
    }

    func skip(_ profile: DatingProfile) {
        guard let backend else { return }
        deck.removeAll { $0.id == profile.id }
        skipTick += 1
        undoCandidate = profile
        deckHasSkipped = true
        undoExpiry?.cancel()
        undoExpiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(DatingRules.undoWindow))
            guard !Task.isCancelled else { return }
            self?.undoCandidate = nil
        }
        locallyRemovedIDs.insert(profile.id)
        Task {
            try? await backend.skip(userID: profile.id)
            locallyRemovedIDs.remove(profile.id)
            await loadMoreIfNeeded()
        }
    }

    func undoSkip() {
        guard let backend, let profile = undoCandidate else { return }
        undoExpiry?.cancel()
        undoCandidate = nil
        locallyRemovedIDs.remove(profile.id)
        deck.removeAll { $0.id == profile.id }
        deck.insert(profile, at: 0)
        Task { try? await backend.undoSkip(userID: profile.id) }
    }

    func showSkippedAgain() async {
        guard let backend else { return }
        do {
            try await backend.resetSkipped()
            undoCandidate = nil
            await reloadDeck()
        } catch {
            show(error)
        }
    }

    func reloadLikes() async {
        guard let backend, own != nil else { return }
        if likesState != .loaded { likesState = .loading }
        let session = session
        do {
            async let incoming = backend.incomingLikes(cursor: nil)
            async let connections: Void = reloadConnections()
            let page = try await incoming
            _ = await connections
            guard session == self.session else { return }
            likes = page.likes
            unseenLikesCount = page.likes.filter(\.isNew).count
            likesState = .loaded
        } catch {
            guard !error.isCancellation, session == self.session else { return }
            if likesState != .loaded { likesState = .failed(Self.message(for: error)) }
        }
    }

    func reloadConnections() async {
        guard let backend, own != nil else { return }
        let session = session
        async let matchesLoad = backend.matches()
        async let sentLoad = backend.sentLikes()
        let (loadedMatches, loadedSent) = await (try? matchesLoad, try? sentLoad)
        guard session == self.session else { return }
        if let loadedMatches, loadedMatches != matches { matches = loadedMatches }
        if let loadedSent, loadedSent != sentLikes { sentLikes = loadedSent }
    }

    func withdraw(_ like: DatingSentLike) async {
        guard let backend else { return }
        let before = sentLikes
        sentLikes.removeAll { $0.id == like.id }
        do {
            try await backend.withdrawLike(userID: like.id)
        } catch {
            sentLikes = before
            show(error)
        }
    }

    func chatRoute(to peerUserID: String, messaging: UserMessagingStore, currentUserID: String) async -> UserMessagingRoute? {
        do {
            await messaging.start(userId: currentUserID)
            return try await messaging.openOrCreateDirectChat(peerUserId: peerUserID)
        } catch {
            toast = ToastMessage("Не удалось открыть чат", systemImage: "exclamationmark.triangle.fill")
            return nil
        }
    }

    func markLikesSeen() {
        guard let backend, unseenLikesCount > 0 else { return }
        let ids = likes.filter(\.isNew).map(\.id)
        unseenLikesCount = 0
        Task { try? await backend.markLikesSeen(ids) }
    }

    @discardableResult
    func respond(to like: DatingIncomingLike) async -> Bool {
        guard let backend else { return false }
        let target: DatingLikeTarget = like.profile.mainPhoto.map { .photo(id: $0.id) } ?? like.target
        do {
            let result = try await backend.like(userID: like.profile.id, target: target, comment: nil, mode: like.mode)
            quota = result.quota
            likes.removeAll { $0.id == like.id }
            if case let .matched(match, _) = result {
                presentedMatch = match
            }
            Task { await reloadConnections() }
            return true
        } catch {
            show(error)
            return false
        }
    }

    func dismiss(_ like: DatingIncomingLike) async {
        guard let backend else { return }
        likes.removeAll { $0.id == like.id }
        try? await backend.dismissLike(id: like.id)
    }

    func block(_ profile: DatingProfile) async {
        guard let backend else { return }
        do {
            try await backend.block(userID: profile.id)
            deck.removeAll { $0.id == profile.id }
            likes.removeAll { $0.profile.id == profile.id }
            matches.removeAll { $0.peerUserID == profile.id }
            sentLikes.removeAll { $0.id == profile.id }
            if undoCandidate?.id == profile.id { undoCandidate = nil }
            toast = ToastMessage("Анкета заблокирована", systemImage: "hand.raised.fill")
            await loadMoreIfNeeded()
        } catch {
            show(error)
        }
    }

    func unblock(_ profile: DatingProfile) async {
        guard let backend else { return }
        do {
            try await backend.unblock(userID: profile.id)
            blockedProfiles.removeAll { $0.id == profile.id }
            async let deckLoad: Void = reloadDeck(keepingCurrent: true)
            async let likesLoad: Void = reloadLikes()
            _ = await (deckLoad, likesLoad)
        } catch {
            show(error)
        }
    }

    func loadBlocked() async {
        guard let backend else { return }
        if blockedState != .loaded { blockedState = .loading }
        do {
            blockedProfiles = try await backend.blocked()
            blockedState = .loaded
        } catch {
            if blockedState != .loaded { blockedState = .failed(Self.message(for: error)) }
        }
    }

    func reported(_ profile: DatingProfile) {
        guard let backend else { return }
        deck.removeAll { $0.id == profile.id }
        locallyRemovedIDs.insert(profile.id)
        Task {
            try? await backend.skip(userID: profile.id)
            locallyRemovedIDs.remove(profile.id)
            await loadMoreIfNeeded()
        }
    }

    private func prefetchUpcomingPhotos() {
        let urls = deck.prefix(3).flatMap(\.photos).map(\.url)
            .filter { $0.scheme != DatingDemoArt.scheme && ImageCacheService.shared.memoryImage(for: $0) == nil }
        guard !urls.isEmpty else { return }
        Task(priority: .utility) {
            for url in urls {
                _ = await ImageCacheService.shared.image(for: url)
            }
        }
    }

    private func show(_ error: Error) {
        guard !error.isCancellation else { return }
        toast = ToastMessage(Self.message(for: error), systemImage: "exclamationmark.triangle.fill")
    }

    static func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "Что-то пошло не так. Попробуйте ещё раз."
    }

    private static let defaultsPrefix = "dating."

    private func key(_ name: String) -> String? {
        userID.map { "\(Self.defaultsPrefix)\(name).\($0)" }
    }

    private var isRestoring = false

    private func restoreLocalState() {
        isRestoring = true
        defer { isRestoring = false }
        let defaults = UserDefaults.standard
        let decoder = JSONDecoder()
        if let key = key("filters"), let data = defaults.data(forKey: key),
           let stored = try? decoder.decode(DatingFilters.self, from: data) {
            var restored = stored
            let range = DatingRules.ageRange
            restored.ageMin = min(max(restored.ageMin, range.lowerBound), range.upperBound)
            restored.ageMax = min(max(restored.ageMax, restored.ageMin), range.upperBound)
            filters = restored
        } else {
            filters = .default
        }
        if let key = key("wizard"), let data = defaults.data(forKey: key),
           let stored = try? decoder.decode(DatingProfileDraft.self, from: data) {
            var draft = stored
            if backend is DatingDemoBackend {
                if let userID { draft.photos = draft.photos.map { DatingDemoBackend.relocated($0, userID: userID) } }
            } else {
                draft.photos.removeAll { $0.url.isFileURL || $0.url.scheme == DatingDemoArt.scheme }
            }
            wizardDraft = draft
        } else {
            wizardDraft = DatingProfileDraft()
        }
        if let key = key("wizardStep") {
            wizardStep = defaults.integer(forKey: key)
        }
    }

    private func persistFilters() {
        guard !isRestoring, let key = key("filters"), let data = try? JSONEncoder().encode(filters) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    private func persistWizard() {
        guard !isRestoring, let draftKey = key("wizard"), let stepKey = key("wizardStep"),
              let data = try? JSONEncoder().encode(wizardDraft) else { return }
        UserDefaults.standard.set(data, forKey: draftKey)
        UserDefaults.standard.set(wizardStep, forKey: stepKey)
    }
}
