import Foundation

@MainActor
final class CampusMapProvider {
    static let shared = CampusMapProvider()

    private var loadedMaps: [Campus: BuildingMap] = [:]
    private var loadedContents: [Campus: CampusContent] = [:]

    var loadedMap: BuildingMap? { loadedMaps[.bolshevikov] }

    func loadedContent(for campus: Campus) -> CampusContent? {
        loadedContents[campus]
    }

    nonisolated static let minimumRefreshInterval: TimeInterval = 15 * 60
    nonisolated static let firstLoadDeadline: TimeInterval = 1.5

    private var mapLoadings: [Campus: Task<BuildingMap, Error>] = [:]
    private var contentLoadings: [Campus: Task<CampusContent, Error>] = [:]
    private var cachedRoomLocator: ScheduleRoomLocator?

    private var basePlaces: [Campus: PlaceDirectory] = [:]

    private var overlay: NavigatorOverlay = .empty
    private var overlayETag: String?
    private var hasReadStoredOverlay = false
    private var lastOverlayCheck: Date?
    private var overlayRefresh: Task<Bool, Never>?

    private init() {}

    var overlayRevision: Int { overlay.revision }

    func map(for campus: Campus = .bolshevikov) async throws -> BuildingMap {
        if let loaded = loadedMaps[campus] { return loaded }
        if let loading = mapLoadings[campus] { return try await loading.value }

        let task = Task.detached(priority: Task.currentPriority) { try BuildingMapLoader.load(campus) }
        mapLoadings[campus] = task
        defer { mapLoadings[campus] = nil }

        let map = try await task.value
        loadedMaps[campus] = map
        return map
    }

    func content(for campus: Campus) async throws -> CampusContent {
        if let loaded = loadedContents[campus] { return loaded }
        if let loading = contentLoadings[campus] { return try await loading.value }

        let task = Task { try await self.buildContent(for: campus) }
        contentLoadings[campus] = task
        defer { contentLoadings[campus] = nil }

        let content = try await task.value
        loadedContents[campus] = content
        return content
    }

    private func buildContent(for campus: Campus) async throws -> CampusContent {
        let map = try await self.map(for: campus)
        let places = try await assetPlaces(on: map)

        guard campus.hasServerOverlay else {
            return await Task.detached(priority: Task.currentPriority) {
                CampusContentComposer.compose(map: map, places: places, overlay: .empty)
            }.value
        }

        readStoredOverlayIfNeeded()
        if overlay.isEmpty, overlayETag == nil, !isOverlayOverridden {
            await waitForFirstOverlay()
        }

        let overlay = effectiveOverlay
        return await Task.detached(priority: Task.currentPriority) {
            CampusContentComposer.compose(map: map, places: places, overlay: overlay)
        }.value
    }

    private func assetPlaces(on map: BuildingMap) async throws -> PlaceDirectory {
        if let loaded = basePlaces[map.campus] { return loaded }
        let places = try await Task.detached(priority: Task.currentPriority) {
            try PlaceDirectoryLoader.load(map: map)
        }.value
        if let loaded = basePlaces[map.campus] { return loaded }
        basePlaces[map.campus] = places
        return places
    }

    func assetContent() async throws -> (map: BuildingMap, places: PlaceDirectory) {
        let map = try await self.map()
        return (map, try await assetPlaces(on: map))
    }

    private var effectiveOverlay: NavigatorOverlay {
        return overlay
    }

    private var isOverlayOverridden: Bool {
        return false
    }

    func preload() {
        let campus = NavigatorHistoryStore.shared.campus
        if loadedContents[campus] == nil, contentLoadings[campus] == nil {
            Task(priority: .utility) {
                _ = try? await self.content(for: campus)
            }
        }
        refreshOverlayIfNeeded()
    }

    private func readStoredOverlayIfNeeded() {
        guard !hasReadStoredOverlay else { return }
        hasReadStoredOverlay = true
        guard let stored = NavigatorOverlayStore.load(),
              let decoded = try? NavigatorOverlayWire.overlay(from: stored.document) else { return }
        overlay = decoded
        overlayETag = stored.etag
    }

    func refreshOverlayIfNeeded(minimumInterval: TimeInterval = CampusMapProvider.minimumRefreshInterval) {
        guard shouldCheckOverlay(minimumInterval: minimumInterval) else { return }
        Task(priority: .utility) { _ = await self.refreshOverlay() }
    }

    private func shouldCheckOverlay(minimumInterval: TimeInterval) -> Bool {
        guard overlayRefresh == nil else { return false }
        guard let lastOverlayCheck else { return true }
        return Date().timeIntervalSince(lastOverlayCheck) >= minimumInterval
    }

    @discardableResult
    func refreshOverlay() async -> Bool {
        if let overlayRefresh { return await overlayRefresh.value }

        readStoredOverlayIfNeeded()
        let etag = overlayETag
        let task = Task { [weak self] () -> Bool in
            guard let outcome = try? await NavigatorOverlayClient.fetch(etag: etag) else { return false }
            guard let self else { return false }
            return await self.apply(outcome)
        }
        overlayRefresh = task
        let changed = await task.value
        if overlayRefresh == task { overlayRefresh = nil }
        lastOverlayCheck = Date()
        return changed
    }

    func refreshOverlayAfterEdit() async {
        if let stale = overlayRefresh {
            _ = await stale.value
            if overlayRefresh == stale { overlayRefresh = nil }
        }
        await refreshOverlay()
    }

    private func apply(_ outcome: NavigatorOverlayClient.Outcome) async -> Bool {
        guard case .updated(let stored) = outcome,
              let decoded = try? NavigatorOverlayWire.overlay(from: stored.document) else { return false }

        Task.detached(priority: .utility) { NavigatorOverlayStore.save(stored) }

        let wasRevision = overlay.revision
        overlay = decoded
        overlayETag = stored.etag
        guard decoded.revision != wasRevision else { return false }

        let campus = Campus.bolshevikov
        if let map = loadedMaps[campus], let places = basePlaces[campus], loadedContents[campus] != nil,
           !isOverlayOverridden {
            loadedContents[campus] = await Task.detached(priority: .utility) {
                CampusContentComposer.compose(map: map, places: places, overlay: decoded)
            }.value
        }
        return true
    }

    private func waitForFirstOverlay() async {
        _ = Task { await self.refreshOverlay() }

        let step: TimeInterval = 0.05
        var waited: TimeInterval = 0
        while lastOverlayCheck == nil, waited < Self.firstLoadDeadline {
            try? await Task.sleep(nanoseconds: UInt64(step * 1_000_000_000))
            waited += step
        }
    }

    func node(forScheduleRoom room: String) async -> MapNode? {
        guard let map = try? await map() else { return nil }
        return node(forScheduleRoom: room, on: map)
    }

    func loadedNode(forScheduleRoom room: String) -> MapNode? {
        guard let loadedMap else { return nil }
        return node(forScheduleRoom: room, on: loadedMap)
    }

    private func node(forScheduleRoom room: String, on map: BuildingMap) -> MapNode? {
        try? roomLocator(for: map).locate(scheduleRoom: room).get()
    }

    private func roomLocator(for map: BuildingMap) -> ScheduleRoomLocator {
        if let cachedRoomLocator { return cachedRoomLocator }
        let locator = ScheduleRoomLocator(map: map)
        cachedRoomLocator = locator
        return locator
    }
}
