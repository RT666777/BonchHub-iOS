import Foundation

nonisolated enum NavigatorShortcut: Hashable, Sendable {
    case group(PlaceGroup)
    case elevators
    case amenityKind(AmenityKind)

    static let builtInLeading: [NavigatorShortcut] = [.group(.food), .group(.restroom)]
    static let builtInTrailing: [NavigatorShortcut] = [
        .group(.coworking), .group(.library), .group(.deanery), .group(.department),
        .group(.studentOffice), .group(.student), .group(.sport), .elevators
    ]

    var title: String {
        switch self {
        case .group(let group): return group.pluralTitle
        case .elevators: return "Лифты"
        case .amenityKind(let kind): return kind.pluralTitle
        }
    }

    var symbolName: String {
        switch self {
        case .group(let group): return group.symbolName
        case .elevators: return "arrow.up.arrow.down"
        case .amenityKind(let kind): return kind.symbolName
        }
    }

    func matches(_ place: MapPlace) -> Bool {
        switch self {
        case .group(let group):
            return place.group == group
        case .elevators:
            if case .elevator = place.node.kind { return true }
            return false
        case .amenityKind(let kind):
            return place.amenity?.kind.key == kind.key
        }
    }
}

nonisolated enum PlaceListQuery: Hashable, Sendable {
    case shortcut(NavigatorShortcut)
    case floor(Floor)

    var title: String {
        switch self {
        case .shortcut(let shortcut): return shortcut.title
        case .floor(let floor): return "\(floor.title): все помещения"
        }
    }
}

nonisolated enum NavigatorCard: Hashable, Sendable {
    case home
    case placeList(PlaceListQuery)
    case place(MapNodeID)
    case route
    case endpointPicker(NavigatorEndpointRole)
    case pickOnMap(NavigatorEndpointRole)
}

struct NavigatorState: Equatable {
    var cards: [NavigatorCard] = [.home]
    var visibleFloor: Floor = .first

    var origin: NavigatorEndpoint?
    var destination: NavigatorEndpoint?
    var routeOptions = RouteOptions()
    var route: Route?
    var routeFailure: String?
    var minutesByMode: [RouteOptions.Mode: Int] = [:]
    var selectedSegment = 0

    var pickingHint: String?

    var lessonContext = NavigatorLessonContext.empty
    var recentPlaceIDs: [MapNodeID] = []
    var favoritePlaceIDs: [MapNodeID] = []

    var topCard: NavigatorCard { cards.last ?? .home }

    var selectedPlaceID: MapNodeID? {
        if case .place(let id) = topCard { return id }
        return nil
    }

    var pickingRole: NavigatorEndpointRole? {
        if case .pickOnMap(let role) = topCard { return role }
        return nil
    }

    var isPickingOnMap: Bool { pickingRole != nil }

    func endpoint(for role: NavigatorEndpointRole) -> NavigatorEndpoint? {
        role == .origin ? origin : destination
    }
}

@MainActor
final class NavigatorViewModel {
    private(set) var state: NavigatorState {
        didSet {
            guard !isBatching, state != oldValue else { return }
            onStateChange?(state)
        }
    }

    private var isBatching = false

    private func batch(_ body: () -> Void) {
        guard !isBatching else {
            body()
            return
        }
        let before = state
        isBatching = true
        body()
        isBatching = false
        if state != before { onStateChange?(state) }
    }

    var onStateChange: ((NavigatorState) -> Void)?

    let service: CampusMapService
    private let history: NavigatorHistoryStore

    var places: PlaceDirectory { service.places }

    var shortcuts: [NavigatorShortcut] {
        let featured = places.amenityKinds.filter(\.isFeatured).map(NavigatorShortcut.amenityKind)
        return (NavigatorShortcut.builtInLeading + featured + NavigatorShortcut.builtInTrailing)
            .filter { shortcut in places.places.contains(where: shortcut.matches) }
    }
    var searchIndex: MapSearchIndex { service.searchIndex }
    var floors: [Floor] { service.map.floors }
    var campus: Campus { service.map.campus }

    var routeModes: [RouteOptions.Mode] {
        service.map.hasElevators ? RouteOptions.Mode.allCases : []
    }

    var offersOutdoorChoice: Bool { service.map.hasOutdoorPaths }

    deinit { if let preferencesObserver { NotificationCenter.default.removeObserver(preferencesObserver) } }

    private var preferencesObserver: NSObjectProtocol?

    init(service: CampusMapService, history: NavigatorHistoryStore? = nil) {
        let history = history ?? .shared
        self.service = service
        self.history = history
        var initial = NavigatorState()
        initial.routeOptions = history.routeOptions
        if !service.map.hasElevators { initial.routeOptions.mode = .optimal }
        initial.recentPlaceIDs = history.recentPlaceIDs
        initial.favoritePlaceIDs = history.favoritePlaceIDs
        state = initial
        preferencesObserver = NotificationCenter.default.addObserver(forName: Notification.Name("accountPreferencesApplied"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.history.reloadPreferences()
                self.state.favoritePlaceIDs = self.history.favoritePlaceIDs
                self.state.recentPlaceIDs = self.history.recentPlaceIDs
                self.state.routeOptions = self.history.routeOptions
                if !self.service.map.hasElevators { self.state.routeOptions.mode = .optimal }
            }
        }
    }

    func place(_ id: MapNodeID) -> MapPlace? { places.place(id) }

    func title(for endpoint: NavigatorEndpoint) -> String {
        if let place = places.place(endpoint.node.id) { return MapPlaceFormatter.title(for: place) }
        return MapPlaceFormatter.title(for: endpoint.node)
    }

    func detail(for endpoint: NavigatorEndpoint) -> String {
        let location = places.place(endpoint.node.id).map(MapPlaceFormatter.location(for:))
            ?? MapPlaceFormatter.location(for: endpoint.node)
        switch endpoint.source {
        case .defaultEntrance: return "По умолчанию · \(location)"
        case .currentLesson: return "Ваша пара · \(location)"
        case .place, .pickedOnMap: return location
        }
    }

    func updateLessonContext(_ context: NavigatorLessonContext) {
        state.lessonContext = context
    }

    func closeTopCard() {
        batch {
            let closing = state.topCard
            guard state.cards.count > 1 else { return }
            state.cards.removeLast()
            state.pickingHint = nil
            if closing == .route {
                clearRouteState()
            }
        }
    }

    private func push(_ card: NavigatorCard) {
        state.cards.append(card)
    }

    func selectPlace(_ id: MapNodeID) {
        guard let place = places.place(id) else { return }
        batch {
            if case .place = state.topCard { state.cards.removeLast() }
            push(.place(id))
            state.visibleFloor = place.floor
            history.recordVisit(id)
            state.recentPlaceIDs = history.recentPlaceIDs
        }
    }

    func openShortcut(_ shortcut: NavigatorShortcut) {
        let results = places.places.filter(shortcut.matches)
        batch {
            push(.placeList(.shortcut(shortcut)))
            let floors = Dictionary(grouping: results, by: \.floor).mapValues(\.count)
            if floors[state.visibleFloor] == nil,
               let best = floors.max(by: { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value })?.key {
                state.visibleFloor = best
            }
        }
    }

    func openFloorDirectory() {
        push(.placeList(.floor(state.visibleFloor)))
    }

    func places(for query: PlaceListQuery) -> [MapPlace] {
        switch query {
        case .shortcut(let shortcut):
            return places.places.filter(shortcut.matches).sorted {
                if $0.floor != $1.floor { return $0.floor < $1.floor }
                return MapPlaceFormatter.title(for: $0)
                    .localizedStandardCompare(MapPlaceFormatter.title(for: $1)) == .orderedAscending
            }
        case .floor(let floor):
            return places.places(on: floor)
                .filter {
                    switch $0.node.kind {
                    case .room, .poi, .restroom, .entrance, .amenity: return true
                    case .elevator, .stairs, .waypoint: return false
                    }
                }
                .sorted {
                    if ($0.name == nil) != ($1.name == nil) { return $0.name != nil }
                    return MapPlaceFormatter.title(for: $0)
                        .localizedStandardCompare(MapPlaceFormatter.title(for: $1)) == .orderedAscending
                }
        }
    }

    func namedPlaces(on floor: Floor) -> [MapPlace] {
        places.places(on: floor)
            .filter { $0.name != nil }
            .sorted { MapPlaceFormatter.title(for: $0).localizedStandardCompare(MapPlaceFormatter.title(for: $1)) == .orderedAscending }
    }

    func isFavorite(_ id: MapNodeID) -> Bool { state.favoritePlaceIDs.contains(id) }

    func toggleFavorite(_ id: MapNodeID) {
        history.setFavorite(!isFavorite(id), for: id)
        state.favoritePlaceIDs = history.favoritePlaceIDs
    }

    func clearRecents() {
        history.clearRecents()
        state.recentPlaceIDs = []
    }

    func nearby(_ place: MapPlace) -> [NearbyPlace] {
        service.nearby(place)
    }

    func selectFloor(_ floor: Floor) {
        batch {
            state.visibleFloor = floor
            if let index = state.route?.segments.firstIndex(where: { $0.floor == floor }) {
                state.selectedSegment = index
            }
        }
    }

    func handleMapTap(at point: MapPoint, tolerance: CGFloat) {
        let floor = state.visibleFloor
        let hit = places.hitTest(at: point, on: floor, tolerance: tolerance)

        if let role = state.pickingRole {
            if let hit {
                setEndpoint(NavigatorEndpoint(node: hit.node, source: .place), for: role, closingPicker: true)
            } else if let node = service.walkableNode(at: point, on: floor) {
                setEndpoint(NavigatorEndpoint(node: node, source: .pickedOnMap), for: role, closingPicker: true)
            } else {
                state.pickingHint = "Здесь нет прохода. Коснитесь коридора или помещения."
            }
            return
        }

        if let hit {
            selectPlace(hit.id)
        } else if case .place = state.topCard {
            closeTopCard()
        }
    }

    func routeTo(_ id: MapNodeID) {
        guard let place = places.place(id) else { return }
        batch {
            state.destination = NavigatorEndpoint(node: place.node, source: .place)
            if state.origin == nil || state.origin?.node.id == id {
                state.origin = defaultOrigin(excluding: id)
            }
            showRouteCard()
            rebuildRoute()
        }
    }

    func routeFrom(_ id: MapNodeID) {
        guard let place = places.place(id) else { return }
        batch {
            state.origin = NavigatorEndpoint(node: place.node, source: .place)
            if state.destination?.node.id == id { state.destination = nil }
            showRouteCard()
            rebuildRoute()
        }
    }

    func routeToNextLesson() {
        guard let next = state.lessonContext.next else { return }
        routeTo(next.place.id)
    }

    func editEndpoint(_ role: NavigatorEndpointRole) {
        push(.endpointPicker(role))
    }

    func chooseEndpoint(_ id: MapNodeID, for role: NavigatorEndpointRole) {
        guard let place = places.place(id) else { return }
        setEndpoint(NavigatorEndpoint(node: place.node, source: .place), for: role, closingPicker: true)
    }

    func chooseEntrance(for role: NavigatorEndpointRole) {
        guard let entrance = service.map.entrance else { return }
        setEndpoint(NavigatorEndpoint(node: entrance, source: .place), for: role, closingPicker: true)
    }

    func chooseCurrentLesson(for role: NavigatorEndpointRole) {
        guard let current = state.lessonContext.current else { return }
        setEndpoint(NavigatorEndpoint(node: current.place.node, source: .currentLesson), for: role, closingPicker: true)
    }

    func beginPickingOnMap(for role: NavigatorEndpointRole) {
        batch {
            if case .endpointPicker = state.topCard { state.cards.removeLast() }
            state.pickingHint = nil
            push(.pickOnMap(role))
        }
    }

    func swapEndpoints() {
        batch {
            let origin = state.origin
            state.origin = state.destination
            state.destination = origin
            rebuildRoute()
        }
    }

    func setRouteMode(_ mode: RouteOptions.Mode) {
        guard state.routeOptions.mode != mode else { return }
        batch {
            state.routeOptions.mode = mode
            history.routeOptions = state.routeOptions
            rebuildRoute()
        }
    }

    func setAvoidsOutdoor(_ avoidsOutdoor: Bool) {
        guard state.routeOptions.avoidsOutdoor != avoidsOutdoor else { return }
        batch {
            state.routeOptions.avoidsOutdoor = avoidsOutdoor
            history.routeOptions = state.routeOptions
            rebuildRoute()
        }
    }

    func selectSegment(_ index: Int) {
        guard let route = state.route, route.segments.indices.contains(index) else { return }
        batch {
            state.selectedSegment = index
            state.visibleFloor = route.segments[index].floor
        }
    }

    func selectNextSegment() { selectSegment(state.selectedSegment + 1) }
    func selectPreviousSegment() { selectSegment(state.selectedSegment - 1) }

    private func showRouteCard() {
        if let index = state.cards.lastIndex(of: .route) {
            state.cards.removeSubrange((index + 1)...)
        } else {
            push(.route)
        }
    }

    private func defaultOrigin(excluding id: MapNodeID) -> NavigatorEndpoint? {
        if let current = state.lessonContext.current, current.place.id != id {
            return NavigatorEndpoint(node: current.place.node, source: .currentLesson)
        }
        guard let entrance = service.map.entrance, entrance.id != id else { return nil }
        return NavigatorEndpoint(node: entrance, source: .defaultEntrance)
    }

    private func setEndpoint(_ endpoint: NavigatorEndpoint, for role: NavigatorEndpointRole, closingPicker: Bool) {
        batch {
            switch role {
            case .origin: state.origin = endpoint
            case .destination: state.destination = endpoint
            }
            if state.endpoint(for: role.other)?.node.id == endpoint.node.id {
                switch role.other {
                case .origin: state.origin = nil
                case .destination: state.destination = nil
                }
            }
            if closingPicker {
                switch state.topCard {
                case .endpointPicker, .pickOnMap: state.cards.removeLast()
                default: break
                }
                state.pickingHint = nil
            }
            if !state.cards.contains(.route) { push(.route) }
            state.visibleFloor = endpoint.floor
            rebuildRoute()
        }
    }

    private func rebuildRoute() {
        guard let origin = state.origin, let destination = state.destination else {
            state.route = nil
            state.routeFailure = nil
            state.minutesByMode = [:]
            state.selectedSegment = 0
            return
        }

        var minutes: [RouteOptions.Mode: Int] = [:]
        var chosen: RoutePlanningResult?
        for mode in RouteOptions.Mode.allCases {
            var options = state.routeOptions
            options.mode = mode
            let result = service.planner.planRoute(from: origin.node, to: destination.node, options: options)
            if let route = result.route { minutes[mode] = route.minutes }
            if mode == state.routeOptions.mode { chosen = result }
        }

        state.minutesByMode = minutes
        state.selectedSegment = 0
        switch chosen {
        case .route(let route)?:
            state.route = route
            state.routeFailure = nil
            if let first = route.segments.first { state.visibleFloor = first.floor }
        case .unavailable(let reason)?:
            state.route = nil
            state.routeFailure = reason
        case nil:
            state.route = nil
            state.routeFailure = nil
        }
    }

    private func clearRouteState() {
        state.route = nil
        state.routeFailure = nil
        state.minutesByMode = [:]
        state.selectedSegment = 0
        state.origin = nil
        state.destination = nil
    }
}
