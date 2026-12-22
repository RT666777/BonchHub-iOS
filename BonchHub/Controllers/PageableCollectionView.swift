import SwiftUI
import UIKit

private final class PageableHostCell: UICollectionViewCell {
    static let reuseID = "HostCell"

    private var hostingController: UIHostingController<AnyView>?
    private var page = AnyView(EmptyView())
    private var theme: NestedHostingTheme?

    func configure(with view: AnyView, appearance: NestedHostingAppearance?, parentViewController: UIViewController?) {
        page = view
        if let appearance {
            if let theme {
                theme.update(parent: appearance)
            } else {
                let theme = NestedHostingTheme(appearance)
                theme.install(in: contentView)
                theme.onChange = { [weak self] in self?.render() }
                self.theme = theme
            }
        }

        if let host = hostingController {
            if let theme { theme.apply(to: host) }
            host.rootView = root()
            host.view.layoutIfNeeded()
        } else {
            let host = UIHostingController(rootView: root())
            if let theme { theme.apply(to: host) }
            host.view.backgroundColor = .clear
            hostingController = host

            contentView.addSubview(host.view)
            host.view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                host.view.topAnchor.constraint(equalTo: contentView.topAnchor),
                host.view.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
                host.view.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
                host.view.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
            ])

            if let parent = parentViewController {
                parent.addChild(host)
                host.didMove(toParent: parent)
            }
        }
    }

    func update(appearance: NestedHostingAppearance) {
        guard let theme else { return }
        theme.update(parent: appearance)
        render()
    }

    private func render() {
        guard let host = hostingController else { return }
        theme?.apply(to: host)
        host.rootView = root()
    }

    private func root() -> AnyView {
        guard let theme else { return page }
        return AnyView(theme.root(page))
    }

    deinit {
        hostingController?.willMove(toParent: nil)
        hostingController?.view.removeFromSuperview()
        hostingController?.removeFromParent()
    }
}

final class PageableViewController: UICollectionViewController {
    weak var pagingCoordinator: PageableCollectionCoordinator?

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        pagingCoordinator?.onViewDidLayoutSubviews()
    }
}

@MainActor
final class PageableCollectionCoordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegate {
    private enum PassthroughDirection {
        case leading
        case trailing
    }

    var pages: [AnyView]
    var currentPageBinding: Binding<Int>
    var onPassthroughLeading: (() -> Void)?
    var onPassthroughTrailing: (() -> Void)?
    var freezesExternalPageChanges: Bool
    var layoutKey: AnyHashable?
    var appearance: NestedHostingAppearance?

    private weak var collectionView: UICollectionView?
    private weak var parentViewController: UIViewController?

    var pendingInitialScroll = false

    private var visibleIndices: [Int] = []
    private var isAnimatingJump = false
    private var isManualScrolling = false
    private var isPassthroughTriggered = false
    private var pendingPassthroughDirection: PassthroughDirection?

    private var lastPages: [AnyView] = []
    private var lastCurrentPage = 0
    private let passthroughTriggerDistance: CGFloat = 28.0

    private var frozenCurrentPage: AnyView?
    private var frozenIndex: Int?

    private var targetItemIndex: Int?
    private var lastKnownCollectionSize: CGSize = .zero

    private var lastLayoutKey: AnyHashable?
    private var needsLayoutReset = false

    init(
        pages: [AnyView],
        currentPage: Binding<Int>,
        onPassthroughLeading: (() -> Void)?,
        onPassthroughTrailing: (() -> Void)?,
        freezesExternalPageChanges: Bool,
        layoutKey: AnyHashable?
    ) {
        self.pages = pages
        self.currentPageBinding = currentPage
        self.onPassthroughLeading = onPassthroughLeading
        self.onPassthroughTrailing = onPassthroughTrailing
        self.freezesExternalPageChanges = freezesExternalPageChanges
        self.layoutKey = layoutKey
    }

    var currentPage: Int {
        get { currentPageBinding.wrappedValue }
        set { currentPageBinding.wrappedValue = newValue }
    }

    func update(
        pages: [AnyView],
        currentPage: Binding<Int>,
        onPassthroughLeading: (() -> Void)?,
        onPassthroughTrailing: (() -> Void)?,
        freezesExternalPageChanges: Bool,
        layoutKey: AnyHashable?,
        appearance: NestedHostingAppearance,
        uiViewController: UICollectionViewController
    ) {
        let isAppearanceChanged = appearance != self.appearance
        self.appearance = appearance
        if isAppearanceChanged {
            for cell in uiViewController.collectionView.subviews.lazy.compactMap({ $0 as? PageableHostCell }) {
                cell.update(appearance: appearance)
            }
        }
        self.pages = pages
        self.currentPageBinding = currentPage
        self.onPassthroughLeading = onPassthroughLeading
        self.onPassthroughTrailing = onPassthroughTrailing
        self.freezesExternalPageChanges = freezesExternalPageChanges
        self.layoutKey = layoutKey
        self.collectionView = uiViewController.collectionView
        self.parentViewController = uiViewController

        if lastPages.isEmpty {
            lastPages = pages
            lastLayoutKey = layoutKey
            lastCurrentPage = currentPage.wrappedValue
            resetVisibleIndices(centeredOn: currentPage.wrappedValue)
            uiViewController.collectionView.reloadData()
            uiViewController.collectionView.layoutIfNeeded()

            if uiViewController.collectionView.bounds.width > 0 {
                scrollToCurrentInternalIndex(animated: false)
            } else {
                pendingInitialScroll = true
            }
            return
        }

        if layoutKey != lastLayoutKey {
            lastLayoutKey = layoutKey
            if isManualScrolling || isAnimatingJump || isPassthroughTriggered {
                needsLayoutReset = true
            } else {
                relayoutForNewPages(in: uiViewController.collectionView)
                lastPages = pages
                return
            }
        }

        let isPageChanged = currentPage.wrappedValue != lastCurrentPage

        if isPageChanged && freezesExternalPageChanges && !isManualScrolling {
            return
        }

        if isPageChanged && !isManualScrolling {
            handlePageChange(from: lastCurrentPage, to: currentPage.wrappedValue, uiViewController: uiViewController)
        } else {
            lastCurrentPage = currentPage.wrappedValue
            refreshVisibleCells(in: uiViewController.collectionView)
        }

        lastPages = pages
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        isManualScrolling = true
        isAnimatingJump = false
        targetItemIndex = nil
        pendingPassthroughDirection = nil
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if scrollView.isDragging || scrollView.isTracking {
            isManualScrolling = true
        }

        guard isManualScrolling, !isPassthroughTriggered, !needsLayoutReset else { return }

        if let direction = passthroughDirection(for: scrollView, threshold: passthroughTriggerDistance) {
            triggerPassthrough(direction)
            return
        }

        guard let cv = collectionView,
              let visualIndex = getCenterCellIndex(in: cv),
              visibleIndices.indices.contains(visualIndex) else {
            return
        }

        let actualPageIndex = visibleIndices[visualIndex]

        if currentPage != actualPageIndex {
            currentPage = actualPageIndex
            lastCurrentPage = actualPageIndex
        }
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        let threshold: CGFloat = 50.0

        if !isPassthroughTriggered, let direction = passthroughDirection(for: scrollView, threshold: threshold) {
            pendingPassthroughDirection = direction
            isPassthroughTriggered = true
        }

        if !decelerate {
            handleScrollEnd()
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        handleScrollEnd()
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        handleScrollEnd()
    }

    func onViewDidLayoutSubviews() {
        guard let cv = collectionView else { return }

        let currentSize = cv.bounds.size
        guard currentSize.width > 0, currentSize.height > 0 else { return }

        if pendingInitialScroll {
            scrollToCurrentInternalIndex(animated: false)
            pendingInitialScroll = false
        }

        let didCollectionSizeChange = hasCollectionSizeChanged(from: lastKnownCollectionSize, to: currentSize)
        lastKnownCollectionSize = currentSize

        if didCollectionSizeChange {
            handleCollectionSizeChange(in: cv)
        }
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        visibleIndices.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: PageableHostCell.reuseID, for: indexPath) as! PageableHostCell

        guard indexPath.item < visibleIndices.count else { return cell }
        let actualPageIndex = visibleIndices[indexPath.item]

        if let frozen = frozenCurrentPage, let fIndex = frozenIndex, fIndex == actualPageIndex {
            cell.configure(with: frozen, appearance: appearance, parentViewController: parentViewController)
        } else if actualPageIndex >= 0 && actualPageIndex < pages.count {
            cell.configure(with: pages[actualPageIndex], appearance: appearance, parentViewController: parentViewController)
        }

        return cell
    }

    private func passthroughDirection(for scrollView: UIScrollView, threshold: CGFloat) -> PassthroughDirection? {
        let offsetX = scrollView.contentOffset.x
        let maxOffsetX = max(0, scrollView.contentSize.width - scrollView.frame.width)

        if offsetX < -threshold {
            return .leading
        }

        if offsetX > maxOffsetX + threshold {
            return .trailing
        }

        return nil
    }

    private func triggerPassthrough(_ direction: PassthroughDirection) {
        isPassthroughTriggered = true
        pendingPassthroughDirection = nil

        switch direction {
        case .leading:
            DispatchQueue.main.async { [weak self] in
                self?.onPassthroughLeading?()
            }
        case .trailing:
            DispatchQueue.main.async { [weak self] in
                self?.onPassthroughTrailing?()
            }
        }
    }

    private func handleScrollEnd() {
        if isPassthroughTriggered {
            isPassthroughTriggered = false
            isManualScrolling = false
            targetItemIndex = nil

            let direction = pendingPassthroughDirection
            pendingPassthroughDirection = nil

            if needsLayoutReset, let cv = collectionView {
                relayoutForNewPages(in: cv)
            }

            switch direction {
            case .leading:
                DispatchQueue.main.async { [weak self] in
                    self?.onPassthroughLeading?()
                }
            case .trailing:
                DispatchQueue.main.async { [weak self] in
                    self?.onPassthroughTrailing?()
                }
            case .none:
                break
            }
            return
        }

        if needsLayoutReset, let cv = collectionView {
            isManualScrolling = false
            relayoutForNewPages(in: cv)
            return
        }

        guard let cv = collectionView,
              let visualIndex = getCenterCellIndex(in: cv),
              visibleIndices.indices.contains(visualIndex) else {
            isManualScrolling = false
            targetItemIndex = nil
            return
        }

        let actualPageIndex = visibleIndices[visualIndex]

        if currentPage != actualPageIndex {
            currentPage = actualPageIndex
        }

        lastCurrentPage = actualPageIndex

        resetVisibleIndices(centeredOn: actualPageIndex)
        cv.reloadData()
        cv.layoutIfNeeded()

        scrollToCurrentInternalIndex(animated: false)

        isAnimatingJump = false
        isManualScrolling = false
        targetItemIndex = nil
    }

    private func handlePageChange(from oldIndex: Int, to targetIndex: Int, uiViewController: UICollectionViewController) {
        if isAnimatingJump {
            updateTargetWhileAnimating(to: targetIndex, in: uiViewController.collectionView)
            return
        }

        if oldIndex < lastPages.count {
            frozenCurrentPage = lastPages[oldIndex]
            frozenIndex = oldIndex
        }

        performSmartJump(from: oldIndex, to: targetIndex, in: uiViewController.collectionView)
    }

    private func updateTargetWhileAnimating(to targetIndex: Int, in collectionView: UICollectionView) {
        guard let idx = targetItemIndex, visibleIndices.indices.contains(idx) else { return }

        visibleIndices[idx] = targetIndex

        if targetIndex >= 0 && targetIndex < pages.count {
            let indexPath = IndexPath(item: idx, section: 0)
            if let cell = collectionView.cellForItem(at: indexPath) as? PageableHostCell {
                cell.configure(with: pages[targetIndex], appearance: appearance, parentViewController: parentViewController)
            }
        }
    }

    private func performSmartJump(from currentIndex: Int, to targetIndex: Int, in collectionView: UICollectionView) {
        guard let currentVisualIndex = getCenterCellIndex(in: collectionView),
              visibleIndices.indices.contains(currentVisualIndex) else {
            resetVisibleIndices(centeredOn: targetIndex)
            collectionView.reloadData()
            scrollToCurrentInternalIndex(animated: false)
            frozenCurrentPage = nil
            return
        }

        isAnimatingJump = true
        let isForward = targetIndex > currentIndex
        targetItemIndex = isForward ? 1 : 0

        if isForward {
            visibleIndices = [currentIndex, targetIndex]
            collectionView.reloadData()
            collectionView.layoutIfNeeded()

            let itemCount = collectionView.numberOfItems(inSection: 0)
            guard itemCount > 0 else { return }
            collectionView.scrollToItem(at: IndexPath(item: 0, section: 0), at: .centeredHorizontally, animated: false)

            DispatchQueue.main.async { [weak self] in
                guard let self, !self.isManualScrolling else { return }
                let itemCount = collectionView.numberOfItems(inSection: 0)
                guard itemCount > 1 else {
                    self.isAnimatingJump = false
                    return
                }
                collectionView.scrollToItem(at: IndexPath(item: 1, section: 0), at: .centeredHorizontally, animated: true)
            }
        } else {
            visibleIndices = [targetIndex, currentIndex]
            collectionView.reloadData()
            collectionView.layoutIfNeeded()

            let itemCount = collectionView.numberOfItems(inSection: 0)
            guard itemCount > 1 else { return }
            collectionView.scrollToItem(at: IndexPath(item: 1, section: 0), at: .centeredHorizontally, animated: false)

            DispatchQueue.main.async { [weak self] in
                guard let self, !self.isManualScrolling else { return }
                let itemCount = collectionView.numberOfItems(inSection: 0)
                guard itemCount > 0 else {
                    self.isAnimatingJump = false
                    return
                }
                collectionView.scrollToItem(at: IndexPath(item: 0, section: 0), at: .centeredHorizontally, animated: true)
            }
        }
    }

    private func refreshVisibleCells(in collectionView: UICollectionView) {
        for cell in collectionView.visibleCells {
            if let hostCell = cell as? PageableHostCell,
               let indexPath = collectionView.indexPath(for: cell),
               indexPath.item < visibleIndices.count {

                let pageIndex = visibleIndices[indexPath.item]
                if pageIndex >= 0 && pageIndex < pages.count {
                    hostCell.configure(with: pages[pageIndex], appearance: appearance, parentViewController: parentViewController)
                }
            }
        }
    }

    private func relayoutForNewPages(in collectionView: UICollectionView) {
        needsLayoutReset = false
        isAnimatingJump = false
        targetItemIndex = nil
        lastCurrentPage = currentPage
        resetVisibleIndices(centeredOn: currentPage)
        collectionView.reloadData()
        collectionView.layoutIfNeeded()
        scrollToCurrentInternalIndex(animated: false)
    }

    private func resetVisibleIndices(centeredOn index: Int) {
        visibleIndices = Array(0..<pages.count)
        frozenCurrentPage = nil
        frozenIndex = nil
    }

    private func hasCollectionSizeChanged(from oldSize: CGSize, to newSize: CGSize) -> Bool {
        guard oldSize != .zero else { return false }

        return abs(oldSize.width - newSize.width) > 0.5
            || abs(oldSize.height - newSize.height) > 0.5
    }

    private func handleCollectionSizeChange(in collectionView: UICollectionView) {
        let shouldResetPagingState = isAnimatingJump
            || isManualScrolling
            || isPassthroughTriggered
            || targetItemIndex != nil
            || visibleIndices.count != pages.count

        collectionView.collectionViewLayout.invalidateLayout()
        collectionView.layoutIfNeeded()

        if shouldResetPagingState {
            isAnimatingJump = false
            isManualScrolling = false
            isPassthroughTriggered = false
            targetItemIndex = nil
            lastCurrentPage = currentPage
            resetVisibleIndices(centeredOn: currentPage)
            collectionView.reloadData()
            collectionView.layoutIfNeeded()
        }

        scrollToCurrentInternalIndex(animated: false)
    }

    private func scrollToCurrentInternalIndex(animated: Bool) {
        guard let index = visibleIndices.firstIndex(of: currentPage),
              let cv = collectionView else { return }

        if cv.numberOfSections > 0 && cv.numberOfItems(inSection: 0) > index {
            cv.scrollToItem(at: IndexPath(item: index, section: 0), at: .centeredHorizontally, animated: animated)
        }
    }

    private func getCenterCellIndex(in collectionView: UICollectionView) -> Int? {
        let center = CGPoint(
            x: collectionView.contentOffset.x + collectionView.bounds.width / 2,
            y: collectionView.bounds.height / 2
        )
        return collectionView.indexPathForItem(at: center)?.item
    }
}

struct PageableCollectionView<Content: View>: UIViewControllerRepresentable {
    var pages: [Content]
    @Binding var currentPage: Int
    var onPassthroughLeading: (() -> Void)?
    var onPassthroughTrailing: (() -> Void)?
    var freezesExternalPageChanges: Bool = false
    var layoutKey: AnyHashable? = nil

    typealias Coordinator = PageableCollectionCoordinator

    private var erasedPages: [AnyView] {
        pages.map { AnyView($0) }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            pages: [],
            currentPage: $currentPage,
            onPassthroughLeading: onPassthroughLeading,
            onPassthroughTrailing: onPassthroughTrailing,
            freezesExternalPageChanges: freezesExternalPageChanges,
            layoutKey: layoutKey
        )
    }

    func makeUIViewController(context: Context) -> PageableViewController {
        let layout = UICollectionViewCompositionalLayout { _, layoutEnvironment in
            let itemSize = NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1.0),
                heightDimension: .fractionalHeight(1.0)
            )
            let item = NSCollectionLayoutItem(layoutSize: itemSize)

            let groupSize = NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1.0),
                heightDimension: .fractionalHeight(1.0)
            )
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, subitems: [item])

            let section = NSCollectionLayoutSection(group: group)

            section.visibleItemsInvalidationHandler = { visibleItems, point, environment in
                let containerWidth = environment.container.contentSize.width
                let centerX = point.x + containerWidth / 2.0

                visibleItems.forEach { item in
                    let distanceFromCenter = abs(item.frame.midX - centerX)
                    let progress = min(max(distanceFromCenter / containerWidth, 0), 1)

                    let scale = 1.0 - (progress * 0.1)
                    item.transform = CGAffineTransform(scaleX: scale, y: scale)
                    item.alpha = 1.0 - progress
                }
            }

            return section
        }

        let configuration = UICollectionViewCompositionalLayoutConfiguration()
        configuration.scrollDirection = .horizontal
        layout.configuration = configuration

        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.isPagingEnabled = true
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.bounces = true
        collectionView.alwaysBounceHorizontal = true

        let viewController = PageableViewController(collectionViewLayout: layout)
        viewController.collectionView = collectionView
        viewController.pagingCoordinator = context.coordinator

        collectionView.dataSource = context.coordinator
        collectionView.delegate = context.coordinator
        collectionView.register(PageableHostCell.self, forCellWithReuseIdentifier: PageableHostCell.reuseID)

        return viewController
    }

    func updateUIViewController(_ uiViewController: PageableViewController, context: Context) {
        context.coordinator.update(
            pages: erasedPages,
            currentPage: $currentPage,
            onPassthroughLeading: onPassthroughLeading,
            onPassthroughTrailing: onPassthroughTrailing,
            freezesExternalPageChanges: freezesExternalPageChanges,
            layoutKey: layoutKey,
            appearance: NestedHostingAppearance(context.environment),
            uiViewController: uiViewController
        )
    }
}
