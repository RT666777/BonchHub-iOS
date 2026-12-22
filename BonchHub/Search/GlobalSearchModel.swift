import Foundation
import UIKit

@Observable
@MainActor
final class GlobalSearchModel {
    struct Context {
        var userId: String
        var isSignedIn: Bool
        var isDemoMode: Bool
        var hasUniversityAccount: Bool

        var usesServer: Bool { isSignedIn && !isDemoMode }

        var viewer: LocalSearchCatalog.Viewer {
            LocalSearchCatalog.Viewer(hasUniversityAccount: hasUniversityAccount)
        }
    }

    enum Notice: Equatable {
        case offline
        case unavailable
    }

    private(set) var isActive = false

    var text = "" {
        didSet {
            guard text != oldValue else { return }
            queryDidChange()
        }
    }

    private(set) var response: SearchResponse?
    private(set) var shownQuery = ""
    private(set) var isLoading = false
    private(set) var notice: Notice?
    private(set) var recents: [SearchItem] = []

    @ObservationIgnored weak var resultsScrollView: UIScrollView?
    @ObservationIgnored var contextProvider: () -> Context = {
        Context(userId: "", isSignedIn: false, isDemoMode: false, hasUniversityAccount: false)
    }

    @ObservationIgnored private var wantsFieldFocus = false
    @ObservationIgnored private var requestTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var currentQuery = ""
    @ObservationIgnored private var cache: [String: SearchResponse] = [:]
    @ObservationIgnored private var cacheOrder: [String] = []

    private static let cacheCapacity = 40
    private static let typingPause: Duration = .milliseconds(250)

    var context: Context { contextProvider() }

    func activate() {
        guard !isActive else { return }
        reloadRecents()
        wantsFieldFocus = true
        isActive = true
    }

    func consumeFieldFocusRequest() -> Bool {
        defer { wantsFieldFocus = false }
        return wantsFieldFocus
    }

    func deactivate() {
        isActive = false
        cancelRequest()
        text = ""
        resetResults()
        cache.removeAll()
        cacheOrder.removeAll()
    }

    static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private func queryDidChange() {
        let query = Self.normalized(text)
        guard query != currentQuery else { return }
        currentQuery = query
        cancelRequest()

        guard !query.isEmpty else {
            resetResults()
            return
        }

        let context = self.context
        guard context.usesServer else {
            show(LocalSearchCatalog.shared.search(query, viewer: context.viewer), for: query)
            return
        }

        if let cached = cache[query] {
            show(cached, for: query)
            return
        }

        if response == nil {
            show(LocalSearchCatalog.shared.search(query, viewer: context.viewer), for: query)
        }
        startRequest(query, delay: query.count < 2 ? .zero : Self.typingPause)
    }

    func retry() {
        let query = currentQuery
        guard !query.isEmpty, context.usesServer else { return }
        cancelRequest()
        startRequest(query, delay: .zero)
    }

    private func startRequest(_ query: String, delay: Duration) {
        generation += 1
        let generation = self.generation
        isLoading = true

        requestTask = Task { [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            guard !Task.isCancelled else { return }
            do {
                let response = try await SearchService.search(query)
                guard let self, !Task.isCancelled, generation == self.generation else { return }
                self.remember(response, for: query)
                self.notice = nil
                self.show(response, for: query)
            } catch {
                guard let self, !Task.isCancelled, generation == self.generation else { return }
                self.handle(error, query: query)
            }
        }
    }

    private func handle(_ error: Error, query: String) {
        if error.isCancellation { return }
        isLoading = false
        let local = LocalSearchCatalog.shared.search(query, viewer: context.viewer)

        switch error {
        case APIClientError.rateLimited:
            if response == nil { show(local, for: query) }
        case APIClientError.missingSession, APIClientError.sessionExpired:
            show(local, for: query)
        case let urlError as URLError where Self.isConnectivity(urlError):
            notice = .offline
            show(local, for: query)
        default:
            notice = .unavailable
            show(local, for: query)
        }
    }

    private static func isConnectivity(_ error: URLError) -> Bool {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost,
             .dnsLookupFailed, .internationalRoamingOff, .dataNotAllowed, .secureConnectionFailed:
            return true
        default:
            return false
        }
    }

    private func show(_ response: SearchResponse, for query: String) {
        self.response = response
        shownQuery = query
    }

    private func remember(_ response: SearchResponse, for query: String) {
        isLoading = false
        if cache[query] == nil {
            cacheOrder.append(query)
        }
        cache[query] = response
        if cacheOrder.count > Self.cacheCapacity {
            cache.removeValue(forKey: cacheOrder.removeFirst())
        }
    }

    private func cancelRequest() {
        requestTask?.cancel()
        requestTask = nil
        generation += 1
        isLoading = false
    }

    private func resetResults() {
        response = nil
        shownQuery = ""
        notice = nil
        isLoading = false
        currentQuery = ""
    }

    func reloadRecents() {
        recents = Array(SearchHistoryStore.shared.items(for: context.userId).prefix(6))
    }

    func record(_ item: SearchItem) {
        SearchHistoryStore.shared.record(item, for: context.userId)
        reloadRecents()
    }

    func removeRecent(_ item: SearchItem) {
        SearchHistoryStore.shared.remove(item, for: context.userId)
        reloadRecents()
    }

    func clearRecents() {
        SearchHistoryStore.shared.clear(for: context.userId)
        reloadRecents()
    }
}
