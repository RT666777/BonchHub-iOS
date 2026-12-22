import Foundation

@MainActor
final class NavigatorHistoryStore {
    static let shared = NavigatorHistoryStore()

    private enum Keys {
        static let recents = "navigator.recentPlaces"
        static let favorites = "navigator.favoritePlaces"
        static let routeOptions = "navigator.routeOptions"
        static let campus = "navigator.campus"
    }

    private static let recentLimit = 12

    private let defaults: UserDefaults

    private(set) var recentPlaceIDs: [MapNodeID]
    private(set) var favoritePlaceIDs: [MapNodeID]

    var routeOptions: RouteOptions {
        didSet {
            guard routeOptions != oldValue, let data = try? JSONEncoder().encode(routeOptions) else { return }
            defaults.set(data, forKey: Keys.routeOptions)
        }
    }

    var campus: Campus {
        didSet {
            guard campus != oldValue else { return }
            defaults.set(campus.rawValue, forKey: Keys.campus)
        }
    }

    private var preferencesObserver: NSObjectProtocol?
    deinit { if let preferencesObserver { NotificationCenter.default.removeObserver(preferencesObserver) } }

    func reloadPreferences() {
        recentPlaceIDs = (defaults.stringArray(forKey: Keys.recents) ?? []).map(MapNodeID.init)
        favoritePlaceIDs = (defaults.stringArray(forKey: Keys.favorites) ?? []).map(MapNodeID.init)
        routeOptions = defaults.data(forKey: Keys.routeOptions)
            .flatMap { try? JSONDecoder().decode(RouteOptions.self, from: $0) } ?? RouteOptions()
        campus = defaults.string(forKey: Keys.campus).flatMap(Campus.init(rawValue:)) ?? .bolshevikov
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        recentPlaceIDs = (defaults.stringArray(forKey: Keys.recents) ?? []).map(MapNodeID.init)
        favoritePlaceIDs = (defaults.stringArray(forKey: Keys.favorites) ?? []).map(MapNodeID.init)
        routeOptions = defaults.data(forKey: Keys.routeOptions)
            .flatMap { try? JSONDecoder().decode(RouteOptions.self, from: $0) } ?? RouteOptions()
        campus = defaults.string(forKey: Keys.campus).flatMap(Campus.init(rawValue:)) ?? .bolshevikov
        preferencesObserver = NotificationCenter.default.addObserver(forName: Notification.Name("accountPreferencesApplied"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadPreferences() }
        }
    }

    func recordVisit(_ id: MapNodeID) {
        recentPlaceIDs.removeAll { $0 == id }
        recentPlaceIDs.insert(id, at: 0)
        if recentPlaceIDs.count > Self.recentLimit {
            recentPlaceIDs.removeLast(recentPlaceIDs.count - Self.recentLimit)
        }
        defaults.set(recentPlaceIDs.map(\.rawValue), forKey: Keys.recents)
    }

    func clearRecents() {
        recentPlaceIDs = []
        defaults.removeObject(forKey: Keys.recents)
    }

    func isFavorite(_ id: MapNodeID) -> Bool {
        favoritePlaceIDs.contains(id)
    }

    func setFavorite(_ isFavorite: Bool, for id: MapNodeID) {
        favoritePlaceIDs.removeAll { $0 == id }
        if isFavorite { favoritePlaceIDs.insert(id, at: 0) }
        defaults.set(favoritePlaceIDs.map(\.rawValue), forKey: Keys.favorites)
    }
}
