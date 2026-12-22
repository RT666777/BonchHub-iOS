import SwiftUI
import UIKit

@MainActor
final class SpotlightCenter {
    static let shared = SpotlightCenter()

    var openLink: (DeepLink) -> Void = { _ in }

    private let service = SpotlightService()

    private var pending: [Spotlight] = []
    private var artworks: [Int: SpotlightArtwork] = [:]
    private var artworkTasks: [Int: Task<Void, Never>] = [:]
    private var refreshTask: Task<Void, Never>?
    private var lastRefresh: Date?
    private var loadedUserID: String?

    private var isStarted = false
    private var isShowing = false
    private var didShowThisVisit = false
    private var wasInBackground = false
    private var armed: (trigger: SpotlightTrigger, deadline: Date)?
    private var tabTask: Task<Void, Never>?

    private static let refreshInterval: TimeInterval = 60
    private static let launchPatience: TimeInterval = 4
    private static let tabSettleDelay = Duration.milliseconds(450)
    private static let preparedArtworkLimit = 3
    private static let unsentEventsKey = "spotlight.unsentEvents"

    private init() {}

    func start() {
        guard !isStarted else { return }
        isStarted = true
        refresh()
        fire(.launch)
    }

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .background:
            wasInBackground = true
        case .active:
            guard isStarted, wasInBackground else { return }
            wasInBackground = false
            didShowThisVisit = false
            refresh()
            fire(.launch)
        default:
            break
        }
    }

    func accountDidChange() {
        guard loadedUserID != APIClient.shared.authenticatedUserId else { return }
        forget()
        guard isStarted else { return }
        refresh(force: true)
    }

    func tabDidOpen(_ tab: AppTab) {
        tabTask?.cancel()
        guard isStarted else { return }
        let trigger = SpotlightTrigger.tab(tab.spotlightSlug)
        tabTask = Task { [weak self] in
            try? await Task.sleep(for: Self.tabSettleDelay)
            guard !Task.isCancelled else { return }
            self?.fire(trigger)
        }
    }

    private func fire(_ trigger: SpotlightTrigger) {
        if showCard(for: trigger) { return }
        if trigger == .launch {
            armed = (trigger, Date().addingTimeInterval(Self.launchPatience))
        }
    }

    private func deliverArmed() {
        guard let armed else { return }
        guard Date() < armed.deadline else {
            self.armed = nil
            return
        }
        if showCard(for: armed.trigger) {
            self.armed = nil
        }
    }

    @discardableResult
    private func showCard(for trigger: SpotlightTrigger) -> Bool {
        guard !isShowing, !didShowThisVisit,
              let spotlight = pending.first(where: { $0.trigger == trigger.key })
        else { return false }
        let artwork = artworks[spotlight.id]
        guard spotlight.imageURL == nil || artwork != nil,
              SpotlightPresenter.canPresentUnobtrusively
        else { return false }

        isShowing = true
        let service = service
        let presented = SpotlightPresenter.present(
            spotlight,
            artwork: artwork,
            submit: { answers in try await service.submit(answers, spotlightID: spotlight.id) },
            onShown: { [weak self] in self?.didShow(spotlight) },
            onFinish: { [weak self] outcome in self?.didFinish(spotlight, outcome: outcome) }
        )
        if !presented { isShowing = false }
        return presented
    }

    private func didShow(_ spotlight: Spotlight) {
        didShowThisVisit = true
        pending.removeAll { $0.id == spotlight.id }
        artworks[spotlight.id] = nil
        enqueue(.shown, for: spotlight)
    }

    private func didFinish(_ spotlight: Spotlight, outcome: SpotlightPresenter.Outcome) {
        isShowing = false
        switch outcome {
        case .dismissed:
            enqueue(.dismissed, for: spotlight)
        case .action:
            enqueue(.action, for: spotlight)
            follow(spotlight.linkTarget)
        case .submitted:
            break
        }
    }

    func follow(_ target: Spotlight.LinkTarget?) {
        switch target {
        case let .inApp(link):
            openLink(link)
        case let .external(url):
            UIApplication.shared.open(url)
        case nil:
            break
        }
    }

    private func refresh(force: Bool = false) {
        guard APIClient.shared.hasAuthenticatedSession, !DemoModeStore.isEnabled else {
            forget()
            return
        }
        if !force, let lastRefresh, Date().timeIntervalSince(lastRefresh) < Self.refreshInterval { return }
        guard refreshTask == nil else { return }

        let userID = APIClient.shared.authenticatedUserId
        refreshTask = Task { [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { refreshTask = nil } }
            await flushEvents()
            guard let cards = try? await service.fetchPending(),
                  userID == APIClient.shared.authenticatedUserId
            else { return }

            lastRefresh = Date()
            loadedUserID = userID
            let unsentShown = Set(unsentEvents.filter { $0.event == .shown }.map(\.id))
            pending = cards.filter { !unsentShown.contains($0.id) }
            prepareArtwork()
            deliverArmed()
        }
    }

    private func prepareArtwork() {
        let live = Set(pending.map(\.id))
        for id in artworks.keys where !live.contains(id) { artworks[id] = nil }
        for (id, task) in artworkTasks where !live.contains(id) {
            task.cancel()
            artworkTasks[id] = nil
        }

        let pixelSize = SpotlightPresenter.screenPixelSize
        for spotlight in pending.prefix(Self.preparedArtworkLimit) {
            guard let url = spotlight.imageURL, artworks[spotlight.id] == nil,
                  artworkTasks[spotlight.id] == nil else { continue }
            let id = spotlight.id
            artworkTasks[id] = Task { [weak self] in
                let artwork = await SpotlightArtwork.load(from: url, screenPixelSize: pixelSize)
                guard let self, !Task.isCancelled else { return }
                artworkTasks[id] = nil
                guard let artwork, pending.contains(where: { $0.id == id }) else { return }
                artworks[id] = artwork
                deliverArmed()
            }
        }
    }

    private func forget() {
        refreshTask?.cancel()
        refreshTask = nil
        artworkTasks.values.forEach { $0.cancel() }
        artworkTasks = [:]
        artworks = [:]
        pending = []
        armed = nil
        lastRefresh = nil
        loadedUserID = nil
        unsentEvents = []
    }

    private struct QueuedEvent: Codable, Equatable {
        let id: Int
        let event: SpotlightEvent
    }

    private var unsentEvents: [QueuedEvent] {
        get {
            guard let data = UserDefaults.standard.data(forKey: Self.unsentEventsKey) else { return [] }
            return (try? JSONDecoder().decode([QueuedEvent].self, from: data)) ?? []
        }
        set {
            if newValue.isEmpty {
                UserDefaults.standard.removeObject(forKey: Self.unsentEventsKey)
            } else {
                UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: Self.unsentEventsKey)
            }
        }
    }

    private var isFlushing = false

    private func enqueue(_ event: SpotlightEvent, for spotlight: Spotlight) {
        unsentEvents.append(QueuedEvent(id: spotlight.id, event: event))
        Task { await flushEvents() }
    }

    private func flushEvents() async {
        guard !isFlushing else { return }
        isFlushing = true
        defer { isFlushing = false }

        while let next = unsentEvents.first {
            do {
                try await service.report(next.event, spotlightID: next.id)
            } catch {
                return
            }
            var queue = unsentEvents
            if let index = queue.firstIndex(of: next) {
                queue.remove(at: index)
            }
            unsentEvents = queue
        }
    }

    func preview(_ spotlight: Spotlight) async {
        var artwork: SpotlightArtwork?
        if let url = spotlight.imageURL {
            artwork = await SpotlightArtwork.load(from: url, screenPixelSize: SpotlightPresenter.screenPixelSize)
        }
        SpotlightPresenter.present(spotlight, artwork: artwork, onFinish: { [weak self] outcome in
            if outcome == .action { self?.follow(spotlight.linkTarget) }
        })
    }
}

private extension AppTab {
    var spotlightSlug: String {
        switch self {
        case .menu: "menu"
        case .messages: "messages"
        case .schedule: "schedule"
        case .profile: "profile"
        case .feed: "feed"
        }
    }
}
