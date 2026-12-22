import UIKit

enum NavigatorSheetDetent: Int, Comparable, CaseIterable {
    case collapsed
    case medium
    case expanded

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    var identifier: UISheetPresentationController.Detent.Identifier {
        switch self {
        case .collapsed: return Self.collapsedIdentifier
        case .medium: return Self.mediumIdentifier
        case .expanded: return .large
        }
    }

    init?(identifier: UISheetPresentationController.Detent.Identifier?) {
        guard let detent = Self.allCases.first(where: { $0.identifier == identifier }) else { return nil }
        self = detent
    }

    private static let collapsedIdentifier = UISheetPresentationController.Detent.Identifier("navigator.collapsed")
    private static let mediumIdentifier = UISheetPresentationController.Detent.Identifier("navigator.medium")
}

@MainActor
protocol NavigatorSheetContent: UIViewController {
    func collapsedContentHeight(width: CGFloat) -> CGFloat
    var trackingScrollView: UIScrollView? { get }
    var supportedDetents: Set<NavigatorSheetDetent> { get }
    func updateAccessibility(isCollapsed: Bool)
}

extension NavigatorSheetContent {
    var supportedDetents: Set<NavigatorSheetDetent> { Set(NavigatorSheetDetent.allCases) }
}

@MainActor
final class NavigatorPanelViewController: UIViewController {
    enum Placement {
        case sheet
        case sidebar
    }

    var onRestingHeightChange: (() -> Void)?
    var onFrameChange: (() -> Void)?

    var placement: Placement = .sheet {
        didSet {
            guard placement != oldValue else { return }
            collapsedWidth = nil
            updateLegacySheetBackground()
            updateContentVisibility()
        }
    }

    private(set) var detent: NavigatorSheetDetent = .collapsed

    private weak var content: NavigatorSheetContent?

    private var legacySheetBackground: UIVisualEffectView?

    private var maximumDetentValue: CGFloat?
    private var collapsedWidth: CGFloat?
    private var collapsedWidthContainer: CGSize = .zero

    init() {
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .pageSheet
        isModalInPresentation = true
        preferredContentSize = CGSize(width: 420, height: 0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        if #unavailable(iOS 26.0) {
            let background = UIVisualEffectView(effect: GlassStyling.surfaceEffect())
            background.frame = view.bounds
            background.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.insertSubview(background, at: 0)
            legacySheetBackground = background
            updateLegacySheetBackground()
        }
    }

    private func updateLegacySheetBackground() {
        legacySheetBackground?.isHidden = placement != .sheet
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if updateCollapsedWidth(), let sheet = activeSheet {
            onRestingHeightChange?()
            sheet.invalidateDetents()
        }
        onFrameChange?()
    }

    private func updateCollapsedWidth() -> Bool {
        let width = view.bounds.width
        guard width > 0 else { return false }
        let container = view.window?.bounds.size ?? .zero
        if container != collapsedWidthContainer {
            collapsedWidthContainer = container
            collapsedWidth = nil
        }
        guard collapsedWidth == nil || detent == .collapsed || placement == .sidebar else { return false }
        let narrowest = min(collapsedWidth ?? width, width)
        guard narrowest != collapsedWidth else { return false }
        collapsedWidth = narrowest
        return true
    }

    func adopt(_ controller: UIViewController) {
        if controller.parent !== self { addChild(controller) }
    }

    func setContent(_ newContent: NavigatorSheetContent, detent newDetent: NavigatorSheetDetent, animated: Bool) {
        loadViewIfNeeded()
        let oldController = content
        let oldView = oldController?.view
        content = newContent

        adopt(newContent)
        let view = newContent.view!
        view.frame = self.view.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.view.addSubview(view)
        newContent.didMove(toParent: self)
        setContentScrollView(newContent.trackingScrollView, for: .top)
        UIView.performWithoutAnimation { view.layoutIfNeeded() }

        let resolved = newContent.supportedDetents.contains(newDetent) ? newDetent : nearestSupported(to: newDetent)
        let detentChanged = resolved != detent
        detent = resolved
        if detentChanged { onRestingHeightChange?() }
        applyDetents(animated: animated)
        updateContentVisibility()
        revealTopOfContent(animated: false)

        let detach = { [weak self, weak oldController] in
            guard let oldController, oldController !== self?.content else { return }
            oldController.willMove(toParent: nil)
            oldController.view.removeFromSuperview()
            oldController.removeFromParent()
        }

        guard animated, let oldView, oldView !== view, !UIAccessibility.isReduceMotionEnabled else {
            if oldView !== view { detach() }
            return
        }
        view.alpha = 0
        UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
            view.alpha = 1
            oldView.alpha = 0
        } completion: { _ in
            oldView.alpha = 1
            detach()
        }
    }

    func contentDidChangeCollapsedHeight() {
        guard let sheet = activeSheet else { return }
        onRestingHeightChange?()
        sheet.animateChanges { sheet.invalidateDetents() }
    }

    func setDetent(_ newDetent: NavigatorSheetDetent, animated: Bool) {
        let resolved = content.map { $0.supportedDetents.contains(newDetent) ? newDetent : nearestSupported(to: newDetent) } ?? newDetent
        let changed = resolved != detent
        detent = resolved
        if changed { onRestingHeightChange?() }
        applyDetents(animated: animated)
        updateContentVisibility()
    }

    func height(for detent: NavigatorSheetDetent, maximumHeight: CGFloat) -> CGFloat {
        let maximum = maximumDetentValue ?? maximumHeight
        switch detent {
        case .collapsed: return min(collapsedHeight, maximum)
        case .medium: return mediumHeight(maximum: maximum) ?? min(collapsedHeight, maximum)
        case .expanded: return maximum
        }
    }

    private var activeSheet: UISheetPresentationController? {
        guard placement == .sheet, parent == nil, presentingViewController != nil else { return nil }
        return sheetPresentationController
    }

    func prepareSheetPresentation() {
        guard let sheet = sheetPresentationController else { return }
        sheet.delegate = self
        sheet.prefersGrabberVisible = true
        sheet.prefersScrollingExpandsWhenScrolledToEdge = true
        sheet.prefersEdgeAttachedInCompactHeight = true
        sheet.widthFollowsPreferredContentSizeWhenEdgeAttached = true
        configure(sheet)
    }

    private func applyDetents(animated: Bool) {
        guard let sheet = activeSheet else { return }
        if animated {
            sheet.animateChanges { configure(sheet) }
        } else {
            configure(sheet)
        }
    }

    private func configure(_ sheet: UISheetPresentationController) {
        let supported = supportedDetents
        sheet.detents = supported.map(makeDetent)
        sheet.largestUndimmedDetentIdentifier = supported.last?.identifier
        sheet.selectedDetentIdentifier = detent.identifier
    }

    private var supportedDetents: [NavigatorSheetDetent] {
        let supported = content?.supportedDetents ?? Set(NavigatorSheetDetent.allCases)
        return NavigatorSheetDetent.allCases.filter(supported.contains)
    }

    private func nearestSupported(to detent: NavigatorSheetDetent) -> NavigatorSheetDetent {
        supportedDetents.min { abs($0.rawValue - detent.rawValue) < abs($1.rawValue - detent.rawValue) } ?? .medium
    }

    private func makeDetent(_ detent: NavigatorSheetDetent) -> UISheetPresentationController.Detent {
        switch detent {
        case .collapsed:
            return .custom(identifier: detent.identifier) { [weak self] context in
                guard let self else { return nil }
                self.maximumDetentValue = context.maximumDetentValue
                return min(self.collapsedHeight, context.maximumDetentValue)
            }
        case .medium:
            return .custom(identifier: detent.identifier) { [weak self] context in
                guard let self else { return nil }
                self.maximumDetentValue = context.maximumDetentValue
                return self.mediumHeight(maximum: context.maximumDetentValue)
            }
        case .expanded:
            return .large()
        }
    }

    private var collapsedHeight: CGFloat {
        content?.collapsedContentHeight(width: collapsedWidth ?? view.bounds.width) ?? 120
    }

    private func mediumHeight(maximum: CGFloat) -> CGFloat? {
        let proposed = (maximum * 0.5).rounded()
        return proposed >= collapsedHeight + 120 ? proposed : nil
    }

    private func updateContentVisibility() {
        let isCollapsed = placement == .sheet && detent == .collapsed
        content?.updateAccessibility(isCollapsed: isCollapsed)
        if placement == .sheet, detent < .expanded { revealTopOfContent(animated: true) }
    }

    private func revealTopOfContent(animated: Bool) {
        guard let scrollView = content?.trackingScrollView else { return }
        let top = -scrollView.adjustedContentInset.top
        guard scrollView.contentOffset.y > top + 0.5 else { return }
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: top), animated: animated)
    }
}

extension NavigatorPanelViewController: UISheetPresentationControllerDelegate {
    func sheetPresentationControllerDidChangeSelectedDetentIdentifier(_ sheet: UISheetPresentationController) {
        guard let selected = NavigatorSheetDetent(identifier: sheet.selectedDetentIdentifier),
              selected != detent else { return }
        detent = selected
        updateContentVisibility()
        onRestingHeightChange?()
    }

    func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool {
        false
    }
}

final class NavigatorSidebarView: UIView {
    let contentView = UIView()
    private let backgroundView = UIVisualEffectView(effect: GlassStyling.surfaceEffect())

    private static let cornerRadius: CGFloat = {
        if #available(iOS 26.0, *) { return 26 }
        return 16
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        GlassStyling.applyLegacyShadow(to: self, radius: 20, opacity: 0.18, offsetY: 2)

        backgroundView.frame = bounds
        backgroundView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if #available(iOS 26.0, *) {
            backgroundView.cornerConfiguration = .corners(radius: .fixed(Self.cornerRadius))
        } else {
            backgroundView.layer.cornerRadius = Self.cornerRadius
            backgroundView.layer.cornerCurve = .continuous
            backgroundView.clipsToBounds = true
        }
        addSubview(backgroundView)

        contentView.frame = backgroundView.contentView.bounds
        contentView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.layer.cornerRadius = Self.cornerRadius
        contentView.layer.cornerCurve = .continuous
        contentView.clipsToBounds = true
        backgroundView.contentView.addSubview(contentView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if GlassStyling.needsManualShadow {
            layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: Self.cornerRadius).cgPath
        }
    }
}
