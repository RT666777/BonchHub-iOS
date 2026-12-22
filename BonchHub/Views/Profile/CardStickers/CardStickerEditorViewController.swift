import Combine
import UIKit

final class CardStickerEditorViewController: UIViewController {
    private struct Sticker {
        let award: UserAward
        var placement: AwardCardPlacement
        var id: UserAward.ID { award.id }
    }

    private struct Lift {
        let id: UserAward.ID
        var center: CGPoint
        var side: CGFloat
        var rotation: CGFloat
        let container = UIView()
        let imageView = UIImageView()
    }

    private let ownerId: String
    private let card: CardStickerEditorContext.OwnCard
    private let available: [UserAward]
    private let limit: Int
    private var stickers: [Sticker]
    private let initialLayout: [(UserAward.ID, AwardCardPlacement)]
    private var selectedId: UserAward.ID?
    private var lift: Lift?
    private var settlingId: UserAward.ID?
    private var activeGestures = Set<ObjectIdentifier>()
    private var isSaving = false
    private var pendingAddId: UserAward.ID?

    private let artwork = CardStickerArtwork.shared
    private var artworkObserver: AnyCancellable?

    private let cardView: CardStickerEditorCardView
    private let overlay = UIView()
    private let canvas = UIView()
    private let selectionFrame = UIView()
    private let selectionBorder = CAShapeLayer()
    private let resizeHandle = UIImageView()
    private let deleteButton = UIButton(type: .system)
    private let verticalGuide = CALayer()
    private let horizontalGuide = CALayer()
    private let hintLabel = UILabel()
    private let trayContainer = UIView()
    private let trayTitle = UILabel()
    private let counterLabel = UILabel()
    private let trayEmptyLabel = UILabel()
    private lazy var tray = UICollectionView(frame: .zero, collectionViewLayout: Self.trayLayout())

    private let panRecognizer = UIPanGestureRecognizer()
    private let pinchRecognizer = UIPinchGestureRecognizer()
    private let rotationRecognizer = UIRotationGestureRecognizer()
    private let tapRecognizer = UITapGestureRecognizer()
    private let handleRecognizer = UIPanGestureRecognizer()
    private let trayDragRecognizer = UIPanGestureRecognizer()
    private var handleStart: (vector: CGVector, side: CGFloat, rotation: CGFloat)?
    private var snappedX = false
    private var snappedY = false
    private var snappedRotation = false
    private var isOverTray = false

    private static let liftScale: CGFloat = 1.06
    private static let snapDistance: CGFloat = 6
    private static let rotationSnap: CGFloat = 4 * .pi / 180
    private static let newStickerSize = 0.24

    init(card: CardStickerEditorContext.OwnCard, awards: [UserAward], limit: Int, adding userAwardId: UserAward.ID?) {
        self.card = card
        self.ownerId = card.userId
        self.limit = limit
        available = awards.filter { !$0.isHidden }
        let placed = available.cardStickers()
        stickers = placed.compactMap { award in award.cardSticker.map { Sticker(award: award, placement: $0) } }
        initialLayout = stickers.map { ($0.id, $0.placement) }
        cardView = CardStickerEditorCardView(card: card)
        pendingAddId = userAwardId
        super.init(nibName: nil, bundle: nil)
        artwork.request(available.map(\.award.sticker))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        title = "Стикеры на карточке"
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            systemItem: .cancel,
            primaryAction: UIAction { [weak self] _ in self?.cancelTapped() }
        )
        navigationItem.rightBarButtonItem = doneItem()

        canvas.backgroundColor = .clear
        view.addSubview(canvas)
        cardView.attach(to: self)
        canvas.addSubview(cardView)
        overlay.clipsToBounds = false
        canvas.addSubview(overlay)
        setUpGuides()
        setUpSelection()

        hintLabel.text = "Тяните стикер пальцем, щипком меняйте размер, двумя пальцами поворачивайте"
        hintLabel.font = .preferredFont(forTextStyle: .footnote)
        hintLabel.textColor = .secondaryLabel
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 0
        hintLabel.adjustsFontForContentSizeCategory = true
        view.addSubview(hintLabel)

        setUpTray()
        setUpGestures()

        artworkObserver = artwork.$images
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.artworkDidChange() }
        updateCard(renderMetalNow: false)
        updateCounter()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.safeAreaLayoutGuide.layoutFrame
        let trayHeight: CGFloat = 150 + view.safeAreaInsets.bottom
        trayContainer.frame = CGRect(x: 0, y: view.bounds.height - trayHeight, width: view.bounds.width, height: trayHeight)
        layoutTray()

        let width = min(safe.width - 32, UniversityCardView.maxWidth)
        let height = (width / UniversityCardView.aspectRatio).rounded()
        let hintHeight = hintLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let available = trayContainer.frame.minY - safe.minY
        let cardTop = safe.minY + max(16, (available - height - hintHeight - 20) / 2)
        canvas.frame = CGRect(x: 0, y: safe.minY, width: view.bounds.width, height: trayContainer.frame.minY - safe.minY)
        let cardFrame = CGRect(x: ((view.bounds.width - width) / 2).rounded(), y: cardTop - safe.minY, width: width, height: height)
        if cardView.frame != cardFrame {
            cardView.frame = cardFrame
            overlay.frame = cardFrame
            layoutGuides()
            updateSelection()
        }
        hintLabel.frame = CGRect(x: cardFrame.minX, y: cardTop + height + 20, width: width, height: hintHeight)
        if let id = pendingAddId, cardSize.width > 0 {
            pendingAddId = nil
            addOrSelect(id)
        }
    }

    private var cardSize: CGSize { cardView.bounds.size }

    private func doneItem() -> UIBarButtonItem {
        let item = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.doneTapped() })
        if #available(iOS 26.0, *) {
            item.style = .prominent
        } else {
            item.style = .done
        }
        return item
    }

    private func cardStickers(excluding id: UserAward.ID?) -> [UniversityCardSticker] {
        stickers.compactMap { sticker in
            guard sticker.id != id else { return nil }
            return UniversityCardSticker(
                id: sticker.id,
                placement: sticker.placement,
                image: artwork.image(for: sticker.award.award.sticker),
                material: CardStickerMaterial(tier: sticker.award.award.tier),
                isSettling: sticker.id == settlingId
            )
        }
    }

    private func updateCard(renderMetalNow: Bool) {
        cardView.setStickers(cardStickers(excluding: lift?.id), renderMetalNow: renderMetalNow)
    }

    private func artworkDidChange() {
        updateCard(renderMetalNow: false)
        if let lift, let image = image(for: lift.id) {
            lift.imageView.image = image
        }
        tray.reloadData()
    }

    private func image(for id: UserAward.ID) -> UIImage? {
        guard let award = available.first(where: { $0.id == id }),
              let image = artwork.image(for: award.award.sticker)
        else { return nil }
        return UIImage(cgImage: image)
    }

    private func index(of id: UserAward.ID) -> Int? {
        stickers.firstIndex { $0.id == id }
    }

    private var hasChanges: Bool {
        let current = stickers.map { ($0.id, $0.placement) }
        guard current.count == initialLayout.count else { return true }
        return zip(current, initialLayout).contains { lhs, rhs in
            lhs.0 != rhs.0 || !lhs.1.isSameSpot(as: rhs.1)
        }
    }

    private func center(of placement: AwardCardPlacement) -> CGPoint {
        CGPoint(x: placement.x * cardSize.width, y: placement.y * cardSize.height)
    }

    private func side(of placement: AwardCardPlacement) -> CGFloat {
        placement.size * cardSize.width
    }

    private var sideRange: ClosedRange<CGFloat> {
        let range = AwardCardPlacement.sizeRange
        return CGFloat(range.lowerBound) * cardSize.width...CGFloat(range.upperBound) * cardSize.width
    }

    private func shape(for id: UserAward.ID) -> CardStickerShape {
        guard let award = available.first(where: { $0.id == id }) else { return .square }
        return artwork.shape(for: award.award.sticker)
    }

    private func allowedCenters(id: UserAward.ID, side: CGFloat, rotation: CGFloat) -> CGRect {
        let extent = shape(for: id).extent(rotation: Double(rotation))
        let inset: CGFloat = 3
        let ex = min(CGFloat(extent.x) * side + inset, cardSize.width / 2)
        let ey = min(CGFloat(extent.y) * side + inset, cardSize.height / 2)
        return CGRect(x: ex, y: ey, width: max(0, cardSize.width - ex * 2), height: max(0, cardSize.height - ey * 2))
    }

    private static func rubberBand(_ value: CGFloat, in range: ClosedRange<CGFloat>) -> CGFloat {
        if value < range.lowerBound {
            let overshoot = range.lowerBound - value
            return range.lowerBound - overshoot * 0.3 / (1 + overshoot / 120)
        }
        if value > range.upperBound {
            let overshoot = value - range.upperBound
            return range.upperBound + overshoot * 0.3 / (1 + overshoot / 120)
        }
        return value
    }

    private func displayed(_ lift: Lift, final: Bool) -> (center: CGPoint, side: CGFloat, rotation: CGFloat) {
        var rotation = lift.rotation
        let quarter = CGFloat.pi / 2
        let nearest = (rotation / quarter).rounded() * quarter
        let rotationSnaps = abs(rotation - nearest) < Self.rotationSnap
        if rotationSnaps { rotation = nearest }

        let side = min(sideRange.upperBound, max(sideRange.lowerBound, lift.side))
        let allowed = allowedCenters(id: lift.id, side: side, rotation: rotation)
        var center = lift.center
        let snapsX = abs(center.x - cardSize.width / 2) < Self.snapDistance
        let snapsY = abs(center.y - cardSize.height / 2) < Self.snapDistance
        if snapsX { center.x = cardSize.width / 2 }
        if snapsY { center.y = cardSize.height / 2 }
        if final {
            center.x = min(allowed.maxX, max(allowed.minX, center.x))
            center.y = min(allowed.maxY, max(allowed.minY, center.y))
        } else {
            center.x = Self.rubberBand(center.x, in: allowed.minX...allowed.maxX)
            center.y = Self.rubberBand(center.y, in: allowed.minY...allowed.maxY)
        }
        if !final {
            snap(x: snapsX && allowed.minX <= cardSize.width / 2, y: snapsY, rotation: rotationSnaps)
        }
        return (center, side, rotation)
    }

    private func snap(x: Bool, y: Bool, rotation: Bool) {
        if (x && !snappedX) || (y && !snappedY) || (rotation && !snappedRotation) {
            HapticManager.shared.selection()
        }
        snappedX = x
        snappedY = y
        snappedRotation = rotation
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        verticalGuide.opacity = x ? 1 : 0
        horizontalGuide.opacity = y ? 1 : 0
        CATransaction.commit()
    }

    private func placement(for lift: Lift) -> AwardCardPlacement {
        let shown = displayed(lift, final: true)
        var rotation = Double(shown.rotation).truncatingRemainder(dividingBy: 2 * .pi)
        if rotation > .pi { rotation -= 2 * .pi }
        if rotation < -.pi { rotation += 2 * .pi }
        return AwardCardPlacement(
            x: Double(shown.center.x / cardSize.width),
            y: Double(shown.center.y / cardSize.height),
            size: Double(shown.side / cardSize.width),
            rotation: rotation,
            z: 0
        )
    }

    private func sticker(at point: CGPoint) -> UserAward.ID? {
        if let lift, contains(point, center: lift.center, side: lift.side, rotation: lift.rotation) {
            return lift.id
        }
        if let selectedId, let index = index(of: selectedId) {
            let placement = stickers[index].placement
            if contains(point, center: center(of: placement), side: side(of: placement) + 16, rotation: placement.rotation) {
                return selectedId
            }
        }
        for sticker in stickers.reversed() {
            let placement = sticker.placement
            if contains(point, center: center(of: placement), side: side(of: placement) * 0.86, rotation: placement.rotation) {
                return sticker.id
            }
        }
        return nil
    }

    private func contains(_ point: CGPoint, center: CGPoint, side: CGFloat, rotation: CGFloat) -> Bool {
        let dx = point.x - center.x, dy = point.y - center.y
        let c = cos(-rotation), s = sin(-rotation)
        let x = dx * c - dy * s, y = dx * s + dy * c
        let half = max(side / 2, 22)
        return abs(x) <= half && abs(y) <= half
    }

    private func beginLift(_ id: UserAward.ID, at point: CGPoint? = nil) {
        if lift?.id == id { return }
        if lift != nil { endLift(animated: false) }
        guard let index = index(of: id) else { return }
        let sticker = stickers.remove(at: index)
        stickers.append(sticker)
        selectedId = id

        let lift = Lift(
            id: id,
            center: point ?? center(of: sticker.placement),
            side: side(of: sticker.placement),
            rotation: CGFloat(sticker.placement.rotation)
        )
        lift.imageView.image = image(for: id)
        lift.imageView.contentMode = .scaleToFill
        lift.container.isUserInteractionEnabled = false
        lift.container.layer.shadowColor = UIColor.black.cgColor
        lift.container.layer.shadowOpacity = 0
        lift.container.layer.shadowRadius = 2
        lift.container.layer.shadowOffset = .zero
        lift.container.addSubview(lift.imageView)
        overlay.insertSubview(lift.container, belowSubview: selectionFrame)
        self.lift = lift
        let start = point.map { ($0, lift.side, lift.rotation) } ?? displayed(lift, final: true)
        apply(lift, displayed: start, scale: point == nil ? 1 : 0.6)
        updateCard(renderMetalNow: true)

        HapticManager.shared.impact(.light)
        let animator = UIViewPropertyAnimator(duration: 0.22, dampingRatio: 0.8) { [weak self] in
            guard let self, let current = self.lift else { return }
            let target = point == nil ? self.displayed(current, final: false) : (current.center, current.side, current.rotation)
            self.apply(current, displayed: target, scale: Self.liftScale)
        }
        animator.startAnimation()
        animateShadow(of: lift.container, lifted: true)
        updateSelection()
    }

    private func endLift(animated: Bool) {
        guard let lift else { return }
        snap(x: false, y: false, rotation: false)
        guard let index = index(of: lift.id) else {
            removeLiftView(lift)
            return
        }
        let placement = placement(for: lift)
        stickers[index].placement = placement
        let finalState = displayed(lift, final: true)

        let finish = { [weak self] in
            guard let self else { return }
            self.lift = nil
            self.settlingId = lift.id
            self.updateCard(renderMetalNow: true)
            self.removeLiftView(lift)
            self.updateSelection()
        }
        guard animated, !UIAccessibility.isReduceMotionEnabled else {
            apply(lift, displayed: finalState, scale: 1)
            finish()
            return
        }
        animateShadow(of: lift.container, lifted: false)
        let animator = UIViewPropertyAnimator(duration: 0.26, dampingRatio: 0.72) { [weak self] in
            self?.apply(lift, displayed: finalState, scale: 1)
        }
        animator.addCompletion { _ in
            HapticManager.shared.impact(.medium)
            finish()
        }
        animator.startAnimation()
    }

    private func removeLiftView(_ lift: Lift) {
        lift.container.removeFromSuperview()
    }

    private func apply(_ lift: Lift, displayed: (center: CGPoint, side: CGFloat, rotation: CGFloat), scale: CGFloat) {
        let side = displayed.side
        lift.container.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        lift.container.center = displayed.center
        lift.imageView.bounds = lift.container.bounds
        lift.imageView.center = CGPoint(x: side / 2, y: side / 2)
        lift.imageView.transform = CGAffineTransform(rotationAngle: displayed.rotation).scaledBy(x: scale, y: scale)
    }

    private func animateShadow(of view: UIView, lifted: Bool) {
        let layer = view.layer
        let values: [(String, Any)] = [
            ("shadowOpacity", Float(lifted ? 0.28 : 0)),
            ("shadowRadius", CGFloat(lifted ? 12 : 2)),
            ("shadowOffset", CGSize(width: 0, height: lifted ? 10 : 0)),
        ]
        for (key, value) in values {
            let animation = CABasicAnimation(keyPath: key)
            animation.fromValue = layer.presentation()?.value(forKeyPath: key) ?? layer.value(forKeyPath: key)
            animation.toValue = value
            animation.duration = lifted ? 0.22 : 0.2
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.setValue(value, forKeyPath: key)
            layer.add(animation, forKey: key)
        }
    }

    private func addOrSelect(_ id: UserAward.ID) {
        if index(of: id) != nil {
            if lift != nil { endLift(animated: true) }
            select(id)
            return
        }
        guard stickers.count < limit else {
            limitReached()
            return
        }
        guard let award = available.first(where: { $0.id == id }) else { return }
        let placement = freePlacement()
        stickers.append(Sticker(award: award, placement: placement))
        selectedId = id
        updateCard(renderMetalNow: true)
        HapticManager.shared.impact(.medium)
        updateSelection()
        updateCounter()
        tray.reloadData()
        UIAccessibility.post(notification: .announcement, argument: "\(award.award.title) на карточке")
    }

    private func freePlacement() -> AwardCardPlacement {
        let candidates: [(Double, Double)] = [(0.5, 0.5), (0.72, 0.5), (0.28, 0.55), (0.6, 0.3), (0.4, 0.72), (0.82, 0.74)]
        for (x, y) in candidates {
            let busy = stickers.contains { abs($0.placement.x - x) < 0.12 && abs($0.placement.y - y) < 0.18 }
            if !busy {
                return AwardCardPlacement(x: x, y: y, size: Self.newStickerSize, rotation: 0, z: 0)
            }
        }
        return AwardCardPlacement(x: 0.5, y: 0.5, size: Self.newStickerSize, rotation: 0, z: 0)
    }

    private func select(_ id: UserAward.ID?) {
        guard selectedId != id else { return }
        selectedId = id
        if id != nil { HapticManager.shared.selection() }
        updateSelection()
    }

    private func remove(_ id: UserAward.ID) {
        let liftView = lift?.id == id ? lift : nil
        if liftView != nil { lift = nil }
        stickers.removeAll { $0.id == id }
        if selectedId == id { selectedId = nil }
        snap(x: false, y: false, rotation: false)

        if let liftView {
            UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseIn]) {
                liftView.container.alpha = 0
                liftView.imageView.transform = liftView.imageView.transform.scaledBy(x: 0.4, y: 0.4)
            } completion: { _ in
                liftView.container.removeFromSuperview()
            }
        }
        updateCard(renderMetalNow: true)
        HapticManager.shared.impact(.light)
        updateSelection()
        updateCounter()
        tray.reloadData()
    }

    private func limitReached() {
        HapticManager.shared.notification(.warning)
        let animation = CAKeyframeAnimation(keyPath: "transform.translation.x")
        animation.values = [0, -6, 6, -4, 4, 0]
        animation.duration = 0.35
        counterLabel.layer.add(animation, forKey: "shake")
        UIAccessibility.post(notification: .announcement, argument: "На карточке помещается не больше \(limit) стикеров")
    }

    private func setUpSelection() {
        selectionFrame.isUserInteractionEnabled = false
        selectionBorder.fillColor = nil
        selectionBorder.strokeColor = UIColor.white.cgColor
        selectionBorder.lineWidth = 1.5
        selectionBorder.lineDashPattern = [5, 4]
        selectionBorder.shadowColor = UIColor.black.cgColor
        selectionBorder.shadowOpacity = 0.35
        selectionBorder.shadowRadius = 1.5
        selectionBorder.shadowOffset = .zero
        selectionFrame.layer.addSublayer(selectionBorder)
        overlay.addSubview(selectionFrame)

        let symbol = UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)
        resizeHandle.image = UIImage(systemName: "arrow.up.left.and.arrow.down.right", withConfiguration: symbol)
        resizeHandle.tintColor = .label
        resizeHandle.contentMode = .center
        resizeHandle.backgroundColor = .systemBackground
        resizeHandle.bounds = CGRect(x: 0, y: 0, width: 30, height: 30)
        resizeHandle.layer.cornerRadius = 15
        resizeHandle.layer.shadowColor = UIColor.black.cgColor
        resizeHandle.layer.shadowOpacity = 0.25
        resizeHandle.layer.shadowRadius = 4
        resizeHandle.layer.shadowOffset = CGSize(width: 0, height: 1)
        resizeHandle.isUserInteractionEnabled = true
        resizeHandle.isAccessibilityElement = false
        overlay.addSubview(resizeHandle)

        var configuration = UIButton.Configuration.filled()
        configuration.image = UIImage(systemName: "xmark", withConfiguration: symbol)
        configuration.baseBackgroundColor = .systemBackground
        configuration.baseForegroundColor = .label
        configuration.cornerStyle = .capsule
        configuration.contentInsets = .zero
        deleteButton.configuration = configuration
        deleteButton.bounds = CGRect(x: 0, y: 0, width: 30, height: 30)
        deleteButton.layer.shadowColor = UIColor.black.cgColor
        deleteButton.layer.shadowOpacity = 0.25
        deleteButton.layer.shadowRadius = 4
        deleteButton.layer.shadowOffset = CGSize(width: 0, height: 1)
        deleteButton.accessibilityLabel = "Отклеить стикер"
        deleteButton.addAction(UIAction { [weak self] _ in
            guard let self, let id = self.selectedId else { return }
            self.remove(id)
        }, for: .primaryActionTriggered)
        overlay.addSubview(deleteButton)
        updateSelection()
    }

    private func updateSelection() {
        guard let selectedId, cardSize.width > 0 else {
            setSelectionVisible(false)
            return
        }
        let geometry: (center: CGPoint, side: CGFloat, rotation: CGFloat, scale: CGFloat)
        if let lift, lift.id == selectedId {
            let shown = displayed(lift, final: false)
            geometry = (shown.center, shown.side, shown.rotation, Self.liftScale)
        } else if let index = index(of: selectedId) {
            let placement = stickers[index].placement
            geometry = (center(of: placement), side(of: placement), CGFloat(placement.rotation), 1)
        } else {
            setSelectionVisible(false)
            return
        }
        let side = geometry.side * geometry.scale + 10
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        selectionFrame.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        selectionFrame.center = geometry.center
        selectionFrame.transform = CGAffineTransform(rotationAngle: geometry.rotation)
        selectionBorder.frame = selectionFrame.bounds
        selectionBorder.path = UIBezierPath(roundedRect: selectionFrame.bounds, cornerRadius: 8).cgPath
        CATransaction.commit()

        let half = side / 2
        func corner(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let c = cos(geometry.rotation), s = sin(geometry.rotation)
            return CGPoint(x: geometry.center.x + x * c - y * s, y: geometry.center.y + x * s + y * c)
        }
        resizeHandle.center = corner(half, half)
        deleteButton.center = corner(-half, -half)
        setSelectionVisible(true)
    }

    private func setSelectionVisible(_ visible: Bool) {
        let alpha: CGFloat = visible ? 1 : 0
        guard selectionFrame.alpha != alpha else { return }
        UIView.animate(withDuration: 0.15) {
            self.selectionFrame.alpha = alpha
            self.resizeHandle.alpha = alpha
            self.deleteButton.alpha = alpha
        }
        resizeHandle.isUserInteractionEnabled = visible
        deleteButton.isEnabled = visible
    }

    private func setUpGuides() {
        for guide in [verticalGuide, horizontalGuide] {
            guide.backgroundColor = UIColor.systemOrange.cgColor
            guide.opacity = 0
            overlay.layer.addSublayer(guide)
        }
    }

    private func layoutGuides() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        verticalGuide.frame = CGRect(x: cardSize.width / 2 - 0.5, y: -8, width: 1, height: cardSize.height + 16)
        horizontalGuide.frame = CGRect(x: -8, y: cardSize.height / 2 - 0.5, width: cardSize.width + 16, height: 1)
        CATransaction.commit()
    }

    private func setUpGestures() {
        panRecognizer.maximumNumberOfTouches = 1
        for recognizer in [panRecognizer, pinchRecognizer, rotationRecognizer] as [UIGestureRecognizer] {
            recognizer.addTarget(self, action: #selector(handleManipulation(_:)))
            recognizer.delegate = self
            canvas.addGestureRecognizer(recognizer)
        }
        tapRecognizer.addTarget(self, action: #selector(handleTap(_:)))
        tapRecognizer.delegate = self
        canvas.addGestureRecognizer(tapRecognizer)

        handleRecognizer.maximumNumberOfTouches = 1
        handleRecognizer.addTarget(self, action: #selector(handleResize(_:)))
        resizeHandle.addGestureRecognizer(handleRecognizer)

        trayDragRecognizer.maximumNumberOfTouches = 1
        trayDragRecognizer.addTarget(self, action: #selector(handleTrayDrag(_:)))
        trayDragRecognizer.delegate = self
        tray.addGestureRecognizer(trayDragRecognizer)
        tray.panGestureRecognizer.require(toFail: trayDragRecognizer)
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        let point = recognizer.location(in: overlay)
        select(sticker(at: point))
    }

    @objc private func handleManipulation(_ recognizer: UIGestureRecognizer) {
        let key = ObjectIdentifier(recognizer)
        switch recognizer.state {
        case .began:
            let point = recognizer.location(in: overlay)
            let target: UserAward.ID?
            if let lift {
                target = lift.id
            } else if recognizer === panRecognizer {
                target = sticker(at: point)
            } else {
                target = selectedId ?? sticker(at: point)
            }
            guard let target else { return }
            activeGestures.insert(key)
            beginLift(target)
        case .changed:
            guard activeGestures.contains(key), var lift else { return }
            if let pan = recognizer as? UIPanGestureRecognizer {
                let translation = pan.translation(in: overlay)
                lift.center.x += translation.x
                lift.center.y += translation.y
                pan.setTranslation(.zero, in: overlay)
                updateTrayHover(for: pan.location(in: view))
            } else if let pinch = recognizer as? UIPinchGestureRecognizer {
                lift.side *= pinch.scale
                lift.side = min(sideRange.upperBound * 1.15, max(sideRange.lowerBound * 0.85, lift.side))
                pinch.scale = 1
            } else if let rotation = recognizer as? UIRotationGestureRecognizer {
                lift.rotation += rotation.rotation
                rotation.rotation = 0
            }
            self.lift = lift
            apply(lift, displayed: displayed(lift, final: false), scale: Self.liftScale)
            updateSelection()
        case .ended, .cancelled, .failed:
            guard activeGestures.remove(key) != nil else { return }
            finishManipulationIfIdle(at: recognizer.location(in: view))
        default:
            break
        }
    }

    private func finishManipulationIfIdle(at point: CGPoint) {
        guard activeGestures.isEmpty, let lift else { return }
        if isOverTray {
            setTrayHover(false)
            remove(lift.id)
            return
        }
        endLift(animated: true)
    }

    @objc private func handleResize(_ recognizer: UIPanGestureRecognizer) {
        let key = ObjectIdentifier(recognizer)
        switch recognizer.state {
        case .began:
            guard let selectedId else { return }
            activeGestures.insert(key)
            beginLift(selectedId)
            guard let lift else { return }
            let point = recognizer.location(in: overlay)
            handleStart = (CGVector(dx: point.x - lift.center.x, dy: point.y - lift.center.y), lift.side, lift.rotation)
        case .changed:
            guard var lift, let start = handleStart else { return }
            let point = recognizer.location(in: overlay)
            let vector = CGVector(dx: point.x - lift.center.x, dy: point.y - lift.center.y)
            let startLength = max(1, hypot(start.vector.dx, start.vector.dy))
            lift.side = start.side * hypot(vector.dx, vector.dy) / startLength
            lift.side = min(sideRange.upperBound * 1.15, max(sideRange.lowerBound * 0.85, lift.side))
            lift.rotation = start.rotation + atan2(vector.dy, vector.dx) - atan2(start.vector.dy, start.vector.dx)
            self.lift = lift
            apply(lift, displayed: displayed(lift, final: false), scale: Self.liftScale)
            updateSelection()
        case .ended, .cancelled, .failed:
            handleStart = nil
            guard activeGestures.remove(key) != nil else { return }
            finishManipulationIfIdle(at: recognizer.location(in: view))
        default:
            break
        }
    }

    @objc private func handleTrayDrag(_ recognizer: UIPanGestureRecognizer) {
        let key = ObjectIdentifier(recognizer)
        switch recognizer.state {
        case .began:
            guard let indexPath = tray.indexPathForItem(at: recognizer.location(in: tray)),
                  available.indices.contains(indexPath.item)
            else { return }
            let award = available[indexPath.item]
            guard index(of: award.id) == nil else { return }
            guard stickers.count < limit else {
                limitReached()
                return
            }
            if lift != nil { endLift(animated: false) }
            let point = recognizer.location(in: overlay)
            let size = Self.newStickerSize
            stickers.append(Sticker(
                award: award,
                placement: AwardCardPlacement(
                    x: Double(point.x / cardSize.width),
                    y: Double(point.y / cardSize.height),
                    size: size,
                    rotation: 0,
                    z: 0
                )
            ))
            activeGestures.insert(key)
            beginLift(award.id, at: point)
            updateCounter()
            tray.reloadData()
        case .changed:
            guard activeGestures.contains(key), var lift else { return }
            lift.center = recognizer.location(in: overlay)
            self.lift = lift
            let overCard = overlay.bounds.insetBy(dx: -24, dy: -24).contains(lift.center)
            apply(lift, displayed: overCard ? displayed(lift, final: false) : (lift.center, lift.side, lift.rotation), scale: Self.liftScale)
            updateTrayHover(for: recognizer.location(in: view))
            updateSelection()
        case .ended, .cancelled, .failed:
            guard activeGestures.remove(key) != nil else { return }
            finishManipulationIfIdle(at: recognizer.location(in: view))
        default:
            break
        }
    }

    private func updateTrayHover(for point: CGPoint) {
        setTrayHover(trayContainer.frame.contains(point))
    }

    private func setTrayHover(_ hovering: Bool) {
        guard hovering != isOverTray else { return }
        isOverTray = hovering
        if hovering { HapticManager.shared.selection() }
        UIView.animate(withDuration: 0.15) {
            self.trayContainer.backgroundColor = hovering
                ? UIColor.systemRed.withAlphaComponent(0.12)
                : .secondarySystemGroupedBackground
            self.trayTitle.text = hovering ? "Отпустите, чтобы отклеить" : "Ваши награды"
            self.trayTitle.textColor = hovering ? .systemRed : .label
        }
    }

    private func setUpTray() {
        trayContainer.backgroundColor = .secondarySystemGroupedBackground
        trayContainer.layer.cornerRadius = 28
        trayContainer.layer.cornerCurve = .continuous
        trayContainer.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        view.addSubview(trayContainer)

        trayTitle.text = "Ваши награды"
        trayTitle.font = .preferredFont(forTextStyle: .headline)
        trayTitle.adjustsFontForContentSizeCategory = true
        trayContainer.addSubview(trayTitle)

        counterLabel.font = .monospacedDigitSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .subheadline).pointSize, weight: .medium)
        counterLabel.textColor = .secondaryLabel
        counterLabel.textAlignment = .right
        trayContainer.addSubview(counterLabel)

        trayEmptyLabel.text = "Здесь появятся ваши награды — их можно будет наклеить на карточку."
        trayEmptyLabel.font = .preferredFont(forTextStyle: .subheadline)
        trayEmptyLabel.textColor = .secondaryLabel
        trayEmptyLabel.numberOfLines = 0
        trayEmptyLabel.textAlignment = .center
        trayEmptyLabel.isHidden = !available.isEmpty
        trayContainer.addSubview(trayEmptyLabel)

        tray.backgroundColor = .clear
        tray.showsHorizontalScrollIndicator = false
        tray.alwaysBounceHorizontal = true
        tray.dataSource = self
        tray.delegate = self
        tray.register(CardStickerTrayCell.self, forCellWithReuseIdentifier: CardStickerTrayCell.reuseIdentifier)
        trayContainer.addSubview(tray)
    }

    private func layoutTray() {
        let width = trayContainer.bounds.width
        trayTitle.frame = CGRect(x: 20, y: 18, width: width - 140, height: 24)
        counterLabel.frame = CGRect(x: width - 120, y: 18, width: 100, height: 24)
        tray.frame = CGRect(x: 0, y: 50, width: width, height: 88)
        trayEmptyLabel.frame = tray.frame.insetBy(dx: 24, dy: 0)
    }

    private static func trayLayout() -> UICollectionViewLayout {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = CGSize(width: 76, height: 76)
        layout.minimumLineSpacing = 10
        layout.sectionInset = UIEdgeInsets(top: 6, left: 16, bottom: 6, right: 16)
        return layout
    }

    private func updateCounter() {
        counterLabel.text = "\(stickers.count) из \(limit)"
        counterLabel.accessibilityLabel = "Наклеено \(stickers.count) из \(limit)"
    }

    private func doneTapped() {
        guard !isSaving else { return }
        if lift != nil { endLift(animated: false) }
        guard hasChanges else {
            dismiss(animated: true)
            return
        }
        isSaving = true
        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.startAnimating()
        navigationItem.rightBarButtonItem = UIBarButtonItem(customView: spinner)
        view.isUserInteractionEnabled = false
        let layout = stickers.map { (userAwardId: $0.id, placement: $0.placement) }
        let ownerId = ownerId
        Task { [weak self] in
            do {
                try await AwardsStore.shared.setCardStickers(layout, ownerId: ownerId)
                HapticManager.shared.notification(.success)
                self?.dismiss(animated: true)
            } catch {
                guard let self else { return }
                self.isSaving = false
                self.view.isUserInteractionEnabled = true
                self.navigationItem.rightBarButtonItem = self.doneItem()
                guard !error.isCancellation, !error.isShownAsRateLimitAlert else { return }
                let alert = UIAlertController(title: "Не удалось сохранить", message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                self.present(alert, animated: true)
            }
        }
    }

    private func cancelTapped() {
        guard !isSaving else { return }
        guard hasChanges else {
            dismiss(animated: true)
            return
        }
        let sheet = UIAlertController(title: nil, message: "Изменения на карточке не сохранятся.", preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Не сохранять", style: .destructive) { [weak self] _ in
            self?.dismiss(animated: true)
        })
        sheet.addAction(UIAlertAction(title: "Продолжить", style: .cancel))
        sheet.popoverPresentationController?.barButtonItem = navigationItem.leftBarButtonItem
        present(sheet, animated: true)
    }
}

extension CardStickerEditorViewController: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer.view === canvas,
           let view = touch.view, view === resizeHandle || view.isDescendant(of: deleteButton) {
            return false
        }
        return true
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === trayDragRecognizer {
            let velocity = trayDragRecognizer.velocity(in: tray)
            return velocity.y < 0 && abs(velocity.y) > abs(velocity.x) * 1.2
        }
        if gestureRecognizer === panRecognizer {
            return lift != nil || sticker(at: panRecognizer.location(in: overlay)) != nil
        }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        let manipulation: [UIGestureRecognizer] = [panRecognizer, pinchRecognizer, rotationRecognizer]
        return manipulation.contains(gestureRecognizer) && manipulation.contains(otherGestureRecognizer)
    }
}

extension CardStickerEditorViewController: UICollectionViewDataSource, UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        available.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: CardStickerTrayCell.reuseIdentifier, for: indexPath)
        if let cell = cell as? CardStickerTrayCell {
            let award = available[indexPath.item]
            cell.configure(
                award: award,
                paper: artwork.image(for: award.award.sticker),
                isPlaced: index(of: award.id) != nil
            )
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard available.indices.contains(indexPath.item) else { return }
        addOrSelect(available[indexPath.item].id)
    }
}

private final class CardStickerTrayCell: UICollectionViewCell {
    static let reuseIdentifier = "CardStickerTrayCell"

    private let paperView = UIImageView()
    private let medalView = AwardStickerView()
    private let checkView = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = .tertiarySystemGroupedBackground
        contentView.layer.cornerRadius = 18
        contentView.layer.cornerCurve = .continuous
        paperView.contentMode = .scaleAspectFit
        contentView.addSubview(medalView)
        contentView.addSubview(paperView)
        checkView.image = UIImage(systemName: "checkmark.circle.fill")
        checkView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
            .applying(UIImage.SymbolConfiguration(paletteColors: [.white, .systemOrange]))
        contentView.addSubview(checkView)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let inset = contentView.bounds.insetBy(dx: 8, dy: 8)
        paperView.frame = inset
        medalView.frame = inset
        checkView.frame = CGRect(x: contentView.bounds.maxX - 24, y: 4, width: 20, height: 20)
    }

    func configure(award: UserAward, paper: CGImage?, isPlaced: Bool) {
        paperView.image = paper.map { UIImage(cgImage: $0) }
        medalView.isHidden = paper != nil
        if paper == nil { medalView.setSticker(award.award.sticker) }
        checkView.isHidden = !isPlaced
        contentView.alpha = isPlaced ? 0.55 : 1
        accessibilityLabel = award.award.title
        accessibilityValue = isPlaced ? "На карточке" : nil
        accessibilityHint = isPlaced ? "Выбрать на карточке" : "Наклеить на карточку"
    }
}

private extension AwardCardPlacement {
    func isSameSpot(as other: AwardCardPlacement) -> Bool {
        abs(x - other.x) < 1e-4 && abs(y - other.y) < 1e-4
            && abs(size - other.size) < 1e-4 && abs(rotation - other.rotation) < 1e-4
    }
}

@MainActor
enum CardStickerEditorPresenter {
    static func present(adding userAwardId: UserAward.ID? = nil, from sourceView: UIView?) {
        guard let presenter = AwardsPresenter.presentingController(for: sourceView) else { return }
        guard let card = CardStickerEditorContext.shared.ownCard else {
            let alert = UIAlertController(
                title: nil,
                message: "Откройте свой профиль, чтобы наклеить награды на карточку.",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            presenter.present(alert, animated: true)
            return
        }
        let store = AwardsStore.shared
        let awards = store.awards(for: AwardsSubject(userId: card.userId, audience: .owner))
        let editor = CardStickerEditorViewController(
            card: card,
            awards: awards,
            limit: store.cardStickerLimit,
            adding: userAwardId
        )
        let navigation = UINavigationController(rootViewController: editor)
        navigation.modalPresentationStyle = .fullScreen
        presenter.present(navigation, animated: true)
    }
}
