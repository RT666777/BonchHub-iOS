import UIKit

@MainActor
final class NavigatorViewController: UIViewController {
    private var viewModel: NavigatorViewModel

    private let canvasView = CampusCanvasView()
    private let routeRenderer = RouteRenderer()
    private let highlightRenderer = PlaceHighlightRenderer()
    private let amenityRenderer = AmenityRenderer()
    private let panel = NavigatorPanelViewController()
    private let sidebarView = NavigatorSidebarView()

    private var isOnScreen = false
    private var isClosing = false

    private let overviewButton = UIButton(type: .system)
    private let locateButton = UIButton(type: .system)
    private let compassButton = MapCompassButton(type: .system)
    private var controlsColumn: UIStackView?
    private var controlsBottomConstraint: NSLayoutConstraint?
    private var panelArrival: FrameLoop?
    private var arrivingPanelTop: CGFloat?
    private lazy var floorSwitcher = makeFloorSwitcher()

    private var loadedFloor: Floor?

    private struct ShownSegment: Equatable {
        let index: Int
        let floor: Floor
    }
    private var shownSegment: ShownSegment?
    private var shownPlaceID: MapNodeID?
    private var shownList: PlaceListQuery?

    private var cardControllers: [NavigatorCard: NavigatorCardViewController] = [:]
    private var displayedCard: NavigatorCard?
    private var savedDetents: [NavigatorCard: NavigatorSheetDetent] = [:]

    private var hasAppeared = false

    init(viewModel: NavigatorViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = FloorPlanPalette.background

        setUpCanvas()
        setUpControls()
        setUpPanel()

        viewModel.onStateChange = { [weak self] state in
            self?.render(state: state)
        }
        render(state: viewModel.state)

        registerForTraitChanges([UITraitHorizontalSizeClass.self, UITraitVerticalSizeClass.self]) {
            (controller: NavigatorViewController, _) in
            controller.updateControlsAxis()
            controller.updatePanelPlacement()
        }
        updatePanelPlacement()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        viewModel.updateLessonContext(
            NavigatorLessonSource.context(map: viewModel.service.map, places: viewModel.places)
        )
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        isOnScreen = true
        guard let coordinator = transitionCoordinator, coordinator.isAnimated,
              coordinator.presentationStyle == .none else { return }
        coordinator.animate(alongsideTransition: { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                self?.updatePanelPlacement()
            }
        })
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        updatePanelPlacement()

        guard !hasAppeared else { return }
        hasAppeared = true
        focusCameraIfNeeded(for: viewModel.state)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isOnScreen = false
        if let coordinator = transitionCoordinator, carryPanelSheetAway(alongside: coordinator) { return }
        dismissPanelSheet(animated: animated)
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        updateControlsBottomInset()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateCanvasInsets(animated: false)
        updateControlsVisibility()
    }

    var campus: Campus { viewModel.campus }

    func switchCampus(to content: CampusContent) {
        guard content.map.campus != viewModel.campus, isViewLoaded else { return }

        let snapshot = canvasView.snapshotView(afterScreenUpdates: false)
        if let snapshot {
            snapshot.frame = canvasView.frame
            snapshot.isUserInteractionEnabled = false
            view.insertSubview(snapshot, aboveSubview: canvasView)
        }

        viewModel.onStateChange = nil
        let viewModel = NavigatorViewModel(service: CampusMapService(content: content))
        self.viewModel = viewModel
        viewModel.updateLessonContext(
            NavigatorLessonSource.context(map: viewModel.service.map, places: viewModel.places)
        )

        for controller in cardControllers.values
        where controller !== displayedController && controller.parent === panel {
            controller.willMove(toParent: nil)
            controller.viewIfLoaded?.removeFromSuperview()
            controller.removeFromParent()
        }
        cardControllers = [:]
        savedDetents = [:]
        displayedCard = nil
        shownSegment = nil
        shownPlaceID = nil
        shownList = nil

        routeRenderer.route = nil
        highlightRenderer.selectedPlace = nil
        highlightRenderer.markers = []
        amenityRenderer.markers = viewModel.places.places
            .filter { $0.amenity != nil }
            .map(AmenityRenderer.Marker.init)
        replaceFloorSwitcher()

        loadedFloor = nil
        canvasView.resetCamera(toFit: content.map.contentBounds)
        viewModel.onStateChange = { [weak self] state in
            self?.render(state: state)
        }
        renderFloor(viewModel.state.visibleFloor) { [weak snapshot] in
            UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseInOut]) {
                snapshot?.alpha = 0
            } completion: { _ in
                snapshot?.removeFromSuperview()
            }
        }
        render(state: viewModel.state)
        UIAccessibility.post(notification: .screenChanged, argument: viewModel.service.map.title)
    }

    private func replaceFloorSwitcher() {
        guard let column = controlsColumn,
              let index = column.arrangedSubviews.firstIndex(of: floorSwitcher) else { return }
        let old = floorSwitcher
        let others = column.arrangedSubviews.filter { $0 !== old }
        let before = others.map { $0.convert($0.bounds, to: view).origin }

        let new = makeFloorSwitcher()
        column.removeArrangedSubview(old)
        old.removeFromSuperview()
        column.insertArrangedSubview(new, at: index)
        floorSwitcher = new

        UIView.performWithoutAnimation {
            view.layoutIfNeeded()
            updateControlsVisibility()
        }
        for (part, origin) in zip(others, before) {
            let now = part.convert(part.bounds, to: view).origin
            part.transform = CGAffineTransform(translationX: origin.x - now.x, y: origin.y - now.y)
        }
        new.alpha = 0
        UIView.animate(springDuration: 0.35, bounce: 0) {
            others.forEach { $0.transform = .identity }
            new.alpha = 1
        }
    }

    func close(then close: @escaping () -> Void) {
        isClosing = true
        dismissPanelSheet(animated: true, completion: close)
    }

    private func setUpCanvas() {
        canvasView.delegate = self
        amenityRenderer.markers = viewModel.places.places
            .filter { $0.amenity != nil }
            .map(AmenityRenderer.Marker.init)
        canvasView.renderers = [amenityRenderer, highlightRenderer, routeRenderer]
        canvasView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(canvasView)
        NSLayoutConstraint.activate([
            canvasView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            canvasView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            canvasView.topAnchor.constraint(equalTo: view.topAnchor),
            canvasView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func setUpControls() {
        configureFloatingButton(compassButton, symbolName: nil, label: "Ориентация карты")
        compassButton.addAction(UIAction { [weak self] _ in self?.toggleMapOrientation() }, for: .touchUpInside)

        configureFloatingButton(locateButton, symbolName: "location", label: "Отметить, где вы")
        locateButton.addAction(UIAction { [weak self] _ in self?.locate() }, for: .touchUpInside)

        configureFloatingButton(overviewButton, symbolName: "arrow.up.left.and.arrow.down.right", label: "Показать весь этаж")
        overviewButton.addAction(UIAction { [weak self] _ in self?.showOverview() }, for: .touchUpInside)

        let spacing: CGFloat = 10
        let stack = UIStackView(arrangedSubviews: [locateButton, overviewButton])
        stack.axis = .vertical
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false

        let host: UIView
        if let containerEffect = GlassStyling.containerEffect(spacing: spacing) {
            let container = UIVisualEffectView(effect: containerEffect)
            container.translatesAutoresizingMaskIntoConstraints = false
            container.contentView.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: container.contentView.leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: container.contentView.trailingAnchor),
                stack.topAnchor.constraint(equalTo: container.contentView.topAnchor),
                stack.bottomAnchor.constraint(equalTo: container.contentView.bottomAnchor)
            ])
            host = container
        } else {
            host = stack
        }

        let column = UIStackView(arrangedSubviews: [compassButton, host, floorSwitcher])
        column.spacing = 12
        column.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(column)
        controlsColumn = column

        let bottom = column.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        controlsBottomConstraint = bottom
        NSLayoutConstraint.activate([
            column.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -Self.controlsMargin),
            bottom
        ])
        updateControlsBottomInset()
        updateControlsAxis()
    }

    private func makeFloorSwitcher() -> FloorSwitcherView {
        let switcher = FloorSwitcherView(floors: viewModel.floors)
        switcher.onSelectFloor = { [weak self] floor in
            UISelectionFeedbackGenerator().selectionChanged()
            self?.viewModel.selectFloor(floor)
        }
        switcher.translatesAutoresizingMaskIntoConstraints = false
        return switcher
    }

    private static let controlsMargin: CGFloat = 12

    private func updateControlsBottomInset() {
        guard let constraint = controlsBottomConstraint else { return }
        var inset = view.safeAreaInsets.bottom
        if let window = view.window {
            let overhang = window.bounds.maxY - view.convert(view.bounds, to: window).maxY
            inset = max(0, window.safeAreaInsets.bottom - overhang)
        }
        let constant = -(inset + Self.controlsMargin)
        if constraint.constant != constant { constraint.constant = constant }
    }

    private func updateControlsAxis() {
        guard let column = controlsColumn else { return }
        let isCompactHeight = traitCollection.verticalSizeClass == .compact
        column.axis = isCompactHeight ? .horizontal : .vertical
        column.alignment = isCompactHeight ? .bottom : .center
    }

    private func configureFloatingButton(_ button: UIButton, symbolName: String?, label: String) {
        var configuration = GlassStyling.floatingButtonConfiguration()
        configuration.image = symbolName.flatMap {
            UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        }
        configuration.cornerStyle = .capsule
        button.configuration = configuration
        button.accessibilityLabel = label
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 44),
            button.heightAnchor.constraint(equalToConstant: 44)
        ])

        guard GlassStyling.needsManualShadow else { return }
        let background = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
        background.isUserInteractionEnabled = false
        background.translatesAutoresizingMaskIntoConstraints = false
        background.layer.cornerRadius = 22
        background.clipsToBounds = true
        button.insertSubview(background, at: 0)
        GlassStyling.applyLegacyShadow(to: button, radius: 10, opacity: 0.16, offsetY: 4)
        NSLayoutConstraint.activate([
            background.leadingAnchor.constraint(equalTo: button.leadingAnchor),
            background.trailingAnchor.constraint(equalTo: button.trailingAnchor),
            background.topAnchor.constraint(equalTo: button.topAnchor),
            background.bottomAnchor.constraint(equalTo: button.bottomAnchor)
        ])
    }

    private func setUpPanel() {
        panel.onRestingHeightChange = { [weak self] in
            self?.updateCanvasInsets(animated: true)
        }
        panel.onFrameChange = { [weak self] in
            self?.updateControlsVisibility()
        }

        sidebarView.translatesAutoresizingMaskIntoConstraints = false
        sidebarView.isHidden = true
        view.addSubview(sidebarView)
        let guide = view.safeAreaLayoutGuide
        let proportionalWidth = sidebarView.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.45)
        proportionalWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            sidebarView.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            sidebarView.topAnchor.constraint(equalTo: guide.topAnchor, constant: 8),
            sidebarView.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -12),
            sidebarView.widthAnchor.constraint(lessThanOrEqualToConstant: Self.sidebarMaximumWidth),
            proportionalWidth
        ])
    }

    private static let sidebarMaximumWidth: CGFloat = 400

    private var desiredPlacement: NavigatorPanelViewController.Placement {
        traitCollection.horizontalSizeClass == .regular && traitCollection.verticalSizeClass == .regular
            ? .sidebar
            : .sheet
    }

    private func updatePanelPlacement() {
        guard isViewLoaded else { return }
        switch desiredPlacement {
        case .sidebar:
            guard panel.parent !== self else { break }
            dismissPanelSheet(animated: false) { [weak self] in
                self?.embedPanelInSidebar()
            }
        case .sheet:
            if panel.parent === self { removePanelFromSidebar() }
            presentPanelSheetIfNeeded()
        }
        updateCanvasInsets(animated: false)
        updateControlsVisibility()
    }

    private func presentPanelSheetIfNeeded() {
        guard isOnScreen, !isClosing, desiredPlacement == .sheet,
              panel.parent == nil, panel.presentingViewController == nil else { return }
        panel.placement = .sheet
        panel.prepareSheetPresentation()
        followPanelArrival()
        present(panel, animated: true)
    }

    private func followPanelArrival() {
        panelArrival?.stop()
        arrivingPanelTop = view.bounds.maxY
        panelArrival = FrameLoop { [weak self] in self?.stepPanelArrival() }
    }

    private func stepPanelArrival() {
        guard panel.isBeingPresented, let panelView = panel.viewIfLoaded,
              let origin = OnScreen.origin(of: panelView) else {
            panelArrival?.stop()
            panelArrival = nil
            arrivingPanelTop = nil
            updateControlsVisibility()
            return
        }
        arrivingPanelTop = view.convert(origin, from: nil).y
        updateControlsVisibility()
    }

    private func carryPanelSheetAway(alongside coordinator: UIViewControllerTransitionCoordinator) -> Bool {
        guard coordinator.isAnimated, coordinator.presentationStyle == .none,
              panel.parent == nil, panel.presentingViewController != nil,
              !panel.isBeingPresented, !panel.isBeingDismissed,
              let container = panel.presentationController?.containerView,
              isLeavingWithinNavigation(in: coordinator)
        else { return false }

        let follower: HorizontalMotionFollower?
        if #available(iOS 26, *) {
            follower = nil
        } else {
            guard let legacyFollower = HorizontalMotionFollower(follower: container, leader: view) else { return false }
            follower = legacyFollower
        }

        let panel = panel
        let isQueued = coordinator.animate(alongsideTransition: nil, completion: { [weak self] context in
            follower?.stop()
            guard !context.isCancelled else {
                container.transform = .identity
                return
            }
            panel.dismiss(animated: false) {
                container.transform = .identity
                self?.updatePanelPlacement()
            }
        })
        if !isQueued { follower?.stop() }
        return isQueued
    }

    private func isLeavingWithinNavigation(in coordinator: UIViewControllerTransitionCoordinator) -> Bool {
        guard let navigationController,
              let from = coordinator.viewController(forKey: .from),
              let to = coordinator.viewController(forKey: .to),
              from.parent === navigationController,
              to.parent === navigationController
        else { return false }
        var ancestor: UIViewController? = self
        while let current = ancestor, current !== from { ancestor = current.parent }
        return ancestor === from
    }

    private func dismissPanelSheet(animated: Bool, completion: (() -> Void)? = nil) {
        guard panel.parent == nil, panel.presentingViewController != nil else {
            completion?()
            return
        }
        if panel.isBeingPresented || panel.isBeingDismissed, let coordinator = panel.transitionCoordinator {
            coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                self?.dismissPanelSheet(animated: animated, completion: completion)
            }
            return
        }
        panel.dismiss(animated: animated) { [weak self] in
            completion?()
            self?.updatePanelPlacement()
        }
    }

    private func embedPanelInSidebar() {
        guard desiredPlacement == .sidebar, panel.parent == nil, panel.presentingViewController == nil else { return }
        panel.placement = .sidebar
        addChild(panel)
        panel.view.frame = sidebarView.contentView.bounds
        panel.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sidebarView.contentView.addSubview(panel.view)
        panel.didMove(toParent: self)
        sidebarView.isHidden = false
        updateCanvasInsets(animated: false)
        updateControlsVisibility()
    }

    private func removePanelFromSidebar() {
        panel.willMove(toParent: nil)
        panel.view.removeFromSuperview()
        panel.removeFromParent()
        sidebarView.isHidden = true
    }

    private func render(state: NavigatorState) {
        renderFloor(state.visibleFloor)
        syncCards(with: state)
        renderDecorations(state)
        renderPins(state)
        renderControls(state)
        renderRoute(state)
        focusCameraIfNeeded(for: state)
    }

    private func renderFloor(_ floor: Floor, completion: (() -> Void)? = nil) {
        guard loadedFloor != floor else {
            completion?()
            return
        }
        do {
            canvasView.setPlan(try viewModel.service.plan(for: floor), animated: loadedFloor != nil, completion: completion)
            loadedFloor = floor
        } catch {
            completion?()
            presentError(error.localizedDescription)
        }
    }

    private func renderDecorations(_ state: NavigatorState) {
        highlightRenderer.visibleFloor = state.visibleFloor
        highlightRenderer.selectedPlace = state.selectedPlaceID.flatMap(viewModel.place)
        let listPlaces = displayedListController(for: state)?.places ?? []
        if listPlaces.map(\.id) != highlightRenderer.markers.map(\.place.id) {
            highlightRenderer.markers = listPlaces.map {
                PlaceHighlightRenderer.Marker(place: $0, tint: PlaceStyle.tint(for: $0), symbolName: PlaceStyle.symbolName(for: $0))
            }
        }
        routeRenderer.visibleFloor = state.visibleFloor

        amenityRenderer.visibleFloor = state.visibleFloor
        var suppressed = Set(listPlaces.lazy.filter { $0.amenity != nil }.map(\.id))
        if let selected = state.selectedPlaceID { suppressed.insert(selected) }
        if amenityRenderer.suppressedIDs != suppressed { amenityRenderer.suppressedIDs = suppressed }

        canvasView.setNeedsDisplay()
    }

    private func displayedListController(for state: NavigatorState) -> PlaceListCardViewController? {
        guard case .placeList = state.topCard else { return nil }
        return cardControllers[state.topCard] as? PlaceListCardViewController
    }

    private func renderRoute(_ state: NavigatorState) {
        let isNewRoute = routeRenderer.route != state.route
        routeRenderer.route = state.route

        guard let route = state.route else {
            shownSegment = nil
            canvasView.setNeedsDisplay()
            return
        }

        let segment = ShownSegment(index: state.selectedSegment, floor: state.visibleFloor)
        let didChangeSegment = shownSegment != segment
        if didChangeSegment, hasAppeared {
            shownSegment = segment
            focusOnSegment(route: route, index: state.selectedSegment)
        }

        if isNewRoute || didChangeSegment {
            routeRenderer.animateReveal { [weak self] in
                self?.canvasView.setNeedsDisplay()
            }
        }
        canvasView.setNeedsDisplay()
    }

    private func focusOnSegment(route: Route, index: Int) {
        guard route.segments.indices.contains(index) else { return }
        let segment = route.segments[index]
        guard segment.floor == viewModel.state.visibleFloor else { return }
        canvasView.fit(mapPoints: segment.points, animated: true)
    }

    private func focusCameraIfNeeded(for state: NavigatorState) {
        guard hasAppeared else { return }

        if let id = state.selectedPlaceID {
            guard id != shownPlaceID, let place = viewModel.place(id) else { return }
            shownPlaceID = id
            canvasView.fit(mapRect: place.bounds.insetBy(dx: -30, dy: -30), animated: true)
            UIAccessibility.post(notification: .announcement, argument: MapPlaceFormatter.title(for: place))
            return
        }
        shownPlaceID = nil

        if case .placeList(let query) = state.topCard {
            guard query != shownList, let controller = displayedListController(for: state) else { return }
            shownList = query
            let points = controller.places.filter { $0.floor == state.visibleFloor }.map(\.center)
            if points.count > 1 {
                canvasView.fit(mapPoints: points, padding: 60, animated: true)
            } else if let point = points.first {
                canvasView.focus(onMapPoint: point, animated: true)
            }
            return
        }
        shownList = nil
    }

    private func renderPins(_ state: NavigatorState) {
        let showsRoute = state.cards.contains(.route)
        let floor = state.visibleFloor

        if showsRoute, let origin = state.origin, origin.floor == floor {
            canvasView.setPin(.origin, style: .origin, at: origin.mapPoint)
        } else {
            canvasView.removePin(.origin)
        }

        if showsRoute, let destination = state.destination, destination.floor == floor {
            canvasView.setPin(.destination, style: .destination, at: destination.mapPoint)
        } else {
            canvasView.removePin(.destination)
        }

        if let id = state.selectedPlaceID, let place = viewModel.place(id), place.floor == floor,
           !(showsRoute && state.destination?.node.id == id) {
            let style = MapPinView.Style(tint: PlaceStyle.tint(for: place), symbolName: PlaceStyle.symbolName(for: place))
            canvasView.setPin(.selection, style: style, at: place.center)
        } else {
            canvasView.removePin(.selection)
        }
    }

    private func renderControls(_ state: NavigatorState) {
        let marked: Set<Floor>
        let description: String?
        if let route = state.route {
            marked = Set(route.floors)
            description = "Здесь проходит маршрут"
        } else if let controller = displayedListController(for: state) {
            marked = Set(controller.places.map(\.floor))
            description = "Здесь есть места из списка"
        } else {
            marked = []
            description = nil
        }
        floorSwitcher.apply(selectedFloor: state.visibleFloor, markedFloors: marked, markDescription: description)

        let isLocated = state.origin != nil && state.cards.contains(.route)
        locateButton.configuration?.image = UIImage(
            systemName: isLocated ? "location.fill" : "location",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        )
        locateButton.accessibilityLabel = isLocated ? "Показать начало маршрута" : "Отметить, где вы"
        overviewButton.accessibilityLabel = state.route == nil ? "Показать весь этаж" : "Показать участок маршрута"
    }

    private func syncCards(with state: NavigatorState) {
        for card in Array(cardControllers.keys) where !state.cards.contains(card) {
            let controller = cardControllers.removeValue(forKey: card)
            savedDetents[card] = nil
            if let controller, controller !== displayedController, controller.parent === panel {
                controller.willMove(toParent: nil)
                controller.viewIfLoaded?.removeFromSuperview()
                controller.removeFromParent()
            }
        }

        let top = state.topCard
        let incoming = cardControllers[top] ?? makeController(for: top)
        cardControllers[top] = incoming

        guard incoming !== displayedController else {
            incoming.apply(state: state)
            return
        }

        let previousCard = displayedCard
        if let previousCard, state.cards.contains(previousCard) {
            savedDetents[previousCard] = panel.detent
        }

        let outgoing = displayedController
        panel.adopt(incoming)
        incoming.apply(state: state)
        displayedController = incoming
        displayedCard = top
        panel.viewIfLoaded?.endEditing(false)

        let detent = savedDetents.removeValue(forKey: top) ?? preferredDetent(for: top, from: previousCard)
        panel.setContent(incoming, detent: detent, animated: outgoing != nil)
        if case .endpointPicker = top, let picker = incoming as? HomeCardViewController {
            picker.focusSearch()
        }
        UIAccessibility.post(notification: .screenChanged, argument: incoming.view)
    }

    private var displayedController: NavigatorCardViewController?

    private func preferredDetent(for card: NavigatorCard, from previous: NavigatorCard?) -> NavigatorSheetDetent {
        switch card {
        case .home:
            return .collapsed
        case .endpointPicker:
            return .expanded
        case .pickOnMap:
            return .collapsed
        case .place:
            if case .place = previous {
                return panel.detent == .expanded ? .medium : panel.detent
            }
            return .medium
        case .placeList, .route:
            return .medium
        }
    }

    private func makeController(for card: NavigatorCard) -> NavigatorCardViewController {
        let controller: NavigatorCardViewController
        switch card {
        case .home:
            let home = HomeCardViewController(viewModel: viewModel, mode: .browse)
            home.onBeginSearch = { [weak self] in self?.panel.setDetent(.expanded, animated: true) }
            home.onEndSearch = { [weak self] in self?.panel.setDetent(.medium, animated: true) }
            controller = home
        case .endpointPicker(let role):
            let picker = HomeCardViewController(viewModel: viewModel, mode: .pickEndpoint(role))
            picker.onBeginSearch = { [weak self] in self?.panel.setDetent(.expanded, animated: true) }
            controller = picker
        case .placeList(let query):
            controller = PlaceListCardViewController(viewModel: viewModel, query: query)
        case .place(let id):
            if let place = viewModel.place(id) {
                controller = PlaceCardViewController(viewModel: viewModel, place: place)
            } else {
                controller = HomeCardViewController(viewModel: viewModel, mode: .browse)
            }
        case .route:
            controller = RouteCardViewController(viewModel: viewModel)
        case .pickOnMap(let role):
            controller = PickOnMapCardViewController(viewModel: viewModel, role: role)
        }
        controller.onCollapsedHeightChange = { [weak self] in self?.panel.contentDidChangeCollapsedHeight() }
        if card != .home {
            controller.onEscape = { [weak self] in self?.viewModel.closeTopCard() }
        }
        return controller
    }

    private func showOverview() {
        let state = viewModel.state
        if let route = state.route,
           let segment = route.segments.first(where: { $0.floor == state.visibleFloor }) {
            canvasView.fit(mapPoints: segment.points, animated: true)
            return
        }
        if let id = state.selectedPlaceID, let place = viewModel.place(id), place.floor == state.visibleFloor {
            canvasView.fit(mapRect: place.bounds.insetBy(dx: -30, dy: -30), animated: true)
            return
        }
        canvasView.showEntirePlan(animated: true)
    }

    private func toggleMapOrientation() {
        let rotation = canvasView.restingRotation
        let target = MapCamera.isUpright(rotation)
            ? rotation + .pi
            : MapCamera.uprightRotation(nearest: rotation)
        canvasView.setRotation(target, animated: true)
    }

    private func locate() {
        let state = viewModel.state
        if state.cards.contains(.route), let origin = state.origin {
            viewModel.selectFloor(origin.floor)
            canvasView.focus(onMapPoint: origin.mapPoint, animated: true)
            return
        }
        viewModel.beginPickingOnMap(for: .origin)
    }

    private func updateControlsVisibility() {
        guard let column = controlsColumn, column.bounds.height > 0 else { return }
        let resting = column.frame.offsetBy(dx: -column.transform.tx, dy: -column.transform.ty)
        var lift: CGFloat = 0
        if let panelView = panel.viewIfLoaded, panelView.window != nil, panel.parent == nil {
            let panelFrame = panelView.convert(panelView.bounds, to: view)
            let horizontal = panel.presentationController?.frameOfPresentedViewInContainerView ?? panelFrame
            let overlapsColumn = horizontal.maxX > resting.minX && horizontal.minX < resting.maxX
            if overlapsColumn {
                let panelTop = arrivingPanelTop ?? panelFrame.minY
                lift = max(0, resting.maxY - (panelTop - Self.controlsMargin))
            }
        }

        let transform = CGAffineTransform(translationX: 0, y: -lift)
        if column.transform != transform { column.transform = transform }

        let topLimit = view.safeAreaInsets.top + 8
        for part in column.arrangedSubviews {
            let isVisible = resting.minY + part.frame.minY - lift >= topLimit
            part.isUserInteractionEnabled = isVisible
            part.accessibilityElementsHidden = !isVisible
            let alpha: CGFloat = isVisible ? 1 : 0
            guard part.alpha != alpha else { continue }
            UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                part.alpha = alpha
            }
        }
    }

    private func updateCanvasInsets(animated: Bool) {
        let safeArea = view.safeAreaInsets
        let controlsWidth = controlsColumn.map { $0.bounds.width } ?? 44
        var insets = UIEdgeInsets(
            top: safeArea.top + 12,
            left: safeArea.left + 12,
            bottom: safeArea.bottom + 12,
            right: safeArea.right + controlsWidth + Self.controlsMargin * 2
        )
        switch desiredPlacement {
        case .sidebar:
            let width = min(Self.sidebarMaximumWidth, view.bounds.width * 0.45)
            insets.left = safeArea.left + 16 + width + 12
        case .sheet:
            let maximum = view.bounds.height - safeArea.top - safeArea.bottom
            let covered = min(
                panel.height(for: panel.detent, maximumHeight: maximum),
                panel.height(for: .medium, maximumHeight: maximum)
            )
            insets.bottom = covered + safeArea.bottom + 12
        }
        canvasView.setViewportInsets(insets, animated: animated)
    }

    func presentError(_ message: String) {
        let alert = UIAlertController(title: "Схема недоступна", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Понятно", style: .default))
        let presenter: UIViewController = panel.parent == nil && panel.presentingViewController != nil ? panel : self
        presenter.present(alert, animated: true)
    }
}

extension NavigatorViewController: CampusCanvasViewDelegate {
    func campusCanvasView(_ view: CampusCanvasView, didTapAt mapPoint: MapPoint) {
        let tolerance = 24 / max(view.camera.scale, 0.01)
        if viewModel.state.isPickingOnMap { UISelectionFeedbackGenerator().selectionChanged() }
        viewModel.handleMapTap(at: mapPoint, tolerance: tolerance)
    }

    func campusCanvasViewDidChangeCamera(_ view: CampusCanvasView) {
        compassButton.mapRotation = view.camera.rotation
    }
}

@MainActor
private final class HorizontalMotionFollower {
    private let follower: UIView
    private weak var leader: UIView?
    private let restingX: CGFloat
    private var frames: FrameLoop?

    init?(follower: UIView, leader: UIView) {
        guard let x = OnScreen.origin(of: leader)?.x else { return nil }
        self.follower = follower
        self.leader = leader
        restingX = x
        frames = FrameLoop { [weak self] in self?.step() }
    }

    func stop() {
        frames?.stop()
        frames = nil
    }

    private func step() {
        guard let leader, let x = OnScreen.origin(of: leader)?.x else { return stop() }
        follower.transform = CGAffineTransform(translationX: x - restingX, y: 0)
    }
}

@MainActor
private enum OnScreen {
    static func origin(of view: UIView) -> CGPoint? {
        guard let window = view.window else { return nil }
        let windowLayer = window.layer.presentation() ?? window.layer
        let layer = view.layer.presentation() ?? view.layer
        return windowLayer.convert(CGPoint.zero, from: layer)
    }
}

@MainActor
private final class FrameLoop {
    private var displayLink: CADisplayLink?

    init(_ step: @escaping @MainActor () -> Void) {
        let link = CADisplayLink(target: DisplayLinkTarget(step), selector: #selector(DisplayLinkTarget.step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
    }
}

@MainActor
private final class DisplayLinkTarget: NSObject {
    private let action: @MainActor () -> Void

    init(_ action: @escaping @MainActor () -> Void) {
        self.action = action
    }

    @objc func step() {
        action()
    }
}
