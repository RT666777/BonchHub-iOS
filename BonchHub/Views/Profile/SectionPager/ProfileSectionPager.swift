import Combine
import SwiftUI
import UIKit

@MainActor
final class ProfileSectionPager: NSObject, ObservableObject {
    var pageCount = 2

    let selection = ProfileSectionPageState()

    let restingPage = ProfileSectionPageState()

    var onPageSelected: (Int) -> Void = { _ in }

    var onPageSettled: (Int) -> Void = { _ in }

    var onPageRevealed: (Int) -> Void = { _ in }

    weak var stage: ProfileCardStage?

    private(set) var selectedPage = 0
    private var pickedPage: Int?

    private weak var pager: UIScrollView?
    private var pagerOffsetObservation: NSKeyValueObservation?
    private var pagerBoundsObservation: NSKeyValueObservation?

    private var pages: [Int: Page] = [:]
    private weak var activeList: UIScrollView?

    private let container = ProfileSectionPagerContainer()
    private let cardHolder = ProfileSectionPagerContainer()
    private let picker = UISegmentedControl()

    private var isFloating = false
    private var floatingSpan: ProfileSectionPaging.Span?
    private var revealedPages: Set<Int> = []
    private var isScrollingToPage = false

    private let blocker = HorizontalMotionOwnerRecognizer()
    private var feedback: UISelectionFeedbackGenerator?

    override init() {
        super.init()
        picker.accessibilityElementsHidden = true
        picker.addTarget(self, action: #selector(pickerChanged), for: .valueChanged)
    }

    func register(page: Int, list: UIScrollView, anchor: UIView) {
        var entry = pages[page] ?? Page()
        if entry.list !== list {
            entry.list = list
            entry.appliedReserve = 0
            entry.offsetObservation = list.observe(\.contentOffset) { [weak self, weak list] _, _ in
                MainActor.assumeIsolated {
                    guard let self, let list else { return }
                    self.listMoved(list)
                }
            }
            entry.lengthObservations = [
                list.observe(\.contentSize) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.updateReserves() }
                },
                list.observe(\.bounds, options: [.old, .new]) { [weak self] _, change in
                    guard change.oldValue?.size != change.newValue?.size else { return }
                    MainActor.assumeIsolated { self?.updateReserves() }
                },
            ]
        }
        entry.anchor = anchor
        let rect = anchor.convert(anchor.bounds, to: list)
        if rect.width > 0, rect.height > 0 { entry.pickerRect = rect }
        pages[page] = entry

        if let outer = Self.enclosingScrollView(of: list), outer !== pager {
            attachPager(outer)
        }
        if activeList == nil, page == selectedPage, !isFloating {
            dock(on: page)
        } else if list === activeList {
            placePicker()
        }
        updateReserves()
    }

    func setSectionTitles(_ titles: [String]) {
        let current = (0..<picker.numberOfSegments).map { picker.titleForSegment(at: $0) ?? "" }
        guard current != titles else { return }
        picker.removeAllSegments()
        for (index, title) in titles.enumerated() {
            picker.insertSegment(withTitle: title, at: index, animated: false)
        }
        picker.selectedSegmentIndex = selection.page
    }

    @objc private func pickerChanged() {
        showPage(picker.selectedSegmentIndex)
    }

    func showPage(_ page: Int) {
        guard let pager, pager.bounds.width > 0, pager.window != nil else {
            selectedPage = page
            publishSelection()
            onPageSelected(page)
            onPageSettled(page)
            return
        }
        guard !pager.isTracking else {
            publishSelection()
            return
        }
        pickedPage = page
        publishSelection()
        isScrollingToPage = true
        scrollPager(to: page, animated: true)
    }

    private func publishSelection() {
        let page = pickedPage ?? selectedPage
        if selection.page != page {
            selection.page = page
        }
        if picker.selectedSegmentIndex != page, page < picker.numberOfSegments {
            if picker.window != nil {
                UIView.animate(withDuration: 0.3, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                    self.picker.selectedSegmentIndex = page
                    self.picker.layoutIfNeeded()
                }
            } else {
                picker.selectedSegmentIndex = page
            }
        }
    }

    private func attachPager(_ outer: UIScrollView) {
        pager?.removeGestureRecognizer(blocker)
        pager = outer
        outer.addGestureRecognizer(blocker)
        outer.panGestureRecognizer.require(toFail: blocker)
        feedback = UISelectionFeedbackGenerator(view: outer)
        outer.alwaysBounceVertical = false

        pagerOffsetObservation = outer.observe(\.contentOffset) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.pagerMoved() }
        }
        pagerBoundsObservation = outer.observe(\.bounds, options: [.old, .new]) { [weak self, weak outer] _, change in
            guard change.oldValue?.size.width != change.newValue?.size.width else { return }
            MainActor.assumeIsolated {
                guard let self, let outer, !outer.isTracking else { return }
                self.scrollPager(to: self.pickedPage ?? self.selectedPage, animated: false)
            }
        }
        placeCardHolder()
        if outer.bounds.width > 0 {
            scrollPager(to: selectedPage, animated: false)
        }
    }

    private func scrollPager(to page: Int, animated: Bool) {
        guard let pager, pager.bounds.width > 0 else { return }
        let x = CGFloat(page) * pager.bounds.width - pager.adjustedContentInset.left
        guard abs(pager.contentOffset.x - x) > 0.01 else {
            pagerMoved()
            return
        }
        pager.setContentOffset(CGPoint(x: x, y: pager.contentOffset.y), animated: animated)
    }

    private func pagerMoved() {
        guard let pager else { return }
        let width = pager.bounds.width
        guard width > 0 else { return }
        let position = ProfileSectionPaging.position(
            offsetX: pager.contentOffset.x + pager.adjustedContentInset.left,
            width: width
        )

        if isScrollingToPage, pager.isTracking {
            isScrollingToPage = false
            pickedPage = nil
        }

        let page = ProfileSectionPaging.selectedPage(position: position, pageCount: pageCount)
        if page != selectedPage {
            selectedPage = page
            feedback?.selectionChanged()
            onPageSelected(page)
        }
        publishSelection()

        if ProfileSectionPaging.isResting(position: position, width: width, pageCount: pageCount) {
            dock(on: page)
        } else {
            float(ProfileSectionPaging.span(position: position, pageCount: pageCount))
        }
    }

    private func float(_ span: ProfileSectionPaging.Span) {
        guard let stage,
              let from = pages[span.from], let fromList = from.list,
              let to = pages[span.to], let toList = to.list
        else { return }

        for page in Set([span.from, span.to]) where !revealedPages.contains(page) {
            revealedPages.insert(page)
            onPageRevealed(page)
        }

        placeContainer()
        placeCardHolder()
        if !isFloating {
            isFloating = true
            activeList = nil
        }
        floatingSpan = span
        placePicker()
        stage.float(from: fromList, to: toList, progress: span.progress)
    }

    private func dock(on page: Int) {
        guard let list = pages[page]?.list else { return }
        if revealedPages.insert(page).inserted {
            onPageRevealed(page)
        }
        revealedPages = []
        activeList = list
        if restingPage.page != page {
            restingPage.page = page
        }
        let wasFloating = isFloating
        let arrived = isScrollingToPage && pickedPage == page
        let wasMoving = wasFloating || arrived
        if isFloating {
            isFloating = false
            floatingSpan = nil
            publishSelection()
        }
        placePicker()
        placeCardHolder()
        stage?.activate(list)
        if wasFloating {
            stage?.dock()
        }
        updateReserves()
        listMoved(list)
        if arrived {
            isScrollingToPage = false
            pickedPage = nil
            publishSelection()
        }
        if wasMoving {
            onPageSettled(page)
        }
    }

    private func placeContainer() {
        guard let pager, let pagesView = pagesView(in: pager) else { return }
        if container.superview !== pager
            || pager.subviews.firstIndex(of: container) != pager.subviews.firstIndex(of: pagesView).map({ $0 + 1 }) {
            pager.insertSubview(container, aboveSubview: pagesView)
        }
        if container.frame != pager.bounds {
            container.frame = pager.bounds
        }
    }

    private func placeCardHolder() {
        guard let pager else { return }
        if cardHolder.superview !== pager {
            cardHolder.layer.zPosition = 1
            pager.addSubview(cardHolder)
        }
        if cardHolder.frame != pager.bounds {
            cardHolder.frame = pager.bounds
        }
        stage?.liftCard(into: cardHolder)
    }

    private func placePicker() {
        let view: UIView = picker
        let frame: CGRect
        if let span = floatingSpan {
            guard let from = pages[span.from], let fromList = from.list, let fromRect = from.pickerRect,
                  let to = pages[span.to], let toList = to.list, let toRect = to.pickerRect
            else { return }
            if view.superview !== container {
                container.insertSubview(view, at: 0)
            }
            let fromTop = fromList.convert(fromRect.origin, to: container).y
            let toTop = toList.convert(toRect.origin, to: container).y
            frame = CGRect(
                x: fromRect.minX,
                y: ProfileSectionPaging.interpolate(fromTop, toTop, progress: span.progress),
                width: fromRect.width,
                height: fromRect.height
            )
        } else {
            guard let list = activeList,
                  let page = pages.values.first(where: { $0.list === list }),
                  let rect = page.pickerRect
            else { return }
            if view.superview !== list {
                if let footer = page.footer {
                    list.insertSubview(view, aboveSubview: footer)
                } else {
                    list.addSubview(view)
                }
            }
            frame = rect
        }
        if view.frame != frame {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            view.frame = frame
            CATransaction.commit()
        }
    }

    private func pagesView(in pager: UIScrollView) -> UIView? {
        let list = pages.values.lazy.compactMap(\.list).first
        return list.flatMap { list in
            sequence(first: list as UIView, next: { $0.superview })
                .first { $0.superview === pager }
        }
    }

    private func listMoved(_ list: UIScrollView) {
        guard !isFloating, list === activeList, let rest = stage?.minimizedRestScrolled else { return }
        let leader = Self.scrolled(list)
        for page in pages.values {
            guard let follower = page.list, follower !== list else { continue }
            guard !follower.isTracking, !follower.isDecelerating else { continue }
            guard let target = ProfileSectionPaging.followerScrolled(
                leader: leader,
                follower: Self.scrolled(follower),
                rest: rest,
                limit: Self.maxScrolled(follower)
            ) else { continue }
            follower.contentOffset.y = target - follower.adjustedContentInset.top
        }
    }

    private func updateReserves() {
        guard let rest = stage?.minimizedRestScrolled else { return }
        for (index, var page) in pages {
            guard let list = page.list, list.bounds.height > 0, list.contentSize.height > 0 else { continue }
            let insets = list.adjustedContentInset
            let natural = list.contentSize.height + insets.top + insets.bottom - page.appliedReserve
                - list.bounds.height
            let reserve = ProfileSectionPaging.bottomReserve(maxScrolled: natural, rest: rest)
            guard abs(reserve - page.appliedReserve) > 0.5 else { continue }
            list.contentInset.bottom += reserve - page.appliedReserve
            page.appliedReserve = reserve
            pages[index] = page
        }
    }

    private static func scrolled(_ list: UIScrollView) -> CGFloat {
        list.contentOffset.y + list.adjustedContentInset.top
    }

    private static func maxScrolled(_ list: UIScrollView) -> CGFloat {
        let insets = list.adjustedContentInset
        return max(0, list.contentSize.height + insets.top + insets.bottom - list.bounds.height)
    }

    private static func enclosingScrollView(of list: UIScrollView) -> UIScrollView? {
        sequence(first: list.superview, next: { $0?.superview })
            .lazy
            .compactMap { $0 as? UIScrollView }
            .first
    }
}

private extension ProfileSectionPager {
    struct Page {
        weak var list: UIScrollView?
        weak var anchor: UIView?
        var pickerRect: CGRect?
        var appliedReserve: CGFloat = 0
        var offsetObservation: NSKeyValueObservation?
        var lengthObservations: [NSKeyValueObservation] = []

        var footer: UIView? {
            guard let anchor, let list else { return nil }
            return sequence(first: anchor as UIView, next: { $0.superview })
                .first { $0.superview === list }
        }
    }
}

private final class HorizontalMotionOwnerRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    convenience init() {
        self.init(target: nil, action: nil)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible else { return }
        let owned = touches.contains { touch in
            touch.view.map { Self.ownsHorizontalMotion($0, below: view) } ?? false
        }
        state = owned ? .ended : .failed
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    private static func ownsHorizontalMotion(_ view: UIView, below pager: UIView?) -> Bool {
        for current in sequence(first: view, next: { $0.superview }) {
            if current === pager { return false }
            if current is UISwitch || current is UISlider { return true }
            if let inner = current as? UIScrollView,
               inner.contentSize.width > inner.bounds.width + 1 {
                return true
            }
            if current.isFirstResponder, current is UITextInput { return true }
            if current is UICollectionViewCell, current.containsSwipeOwnerMarker {
                return true
            }
        }
        return false
    }
}

private final class SwipeOwnerMarkerView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

private struct SwipeOwnerMarker: UIViewRepresentable {
    func makeUIView(context: Context) -> SwipeOwnerMarkerView { SwipeOwnerMarkerView() }
    func updateUIView(_ uiView: SwipeOwnerMarkerView, context: Context) {}
}

private extension UIView {
    var containsSwipeOwnerMarker: Bool {
        var queue: [UIView] = [self]
        while !queue.isEmpty {
            let view = queue.removeFirst()
            if view is SwipeOwnerMarkerView { return true }
            queue.append(contentsOf: view.subviews)
        }
        return false
    }
}

extension View {
    @ViewBuilder
    func ownsHorizontalSwipes(_ owns: Bool = true) -> some View {
        if owns {
            background(SwipeOwnerMarker())
        } else {
            self
        }
    }
}

@MainActor
final class ProfileSectionPageState: ObservableObject {
    @Published fileprivate(set) var page = 0
}

struct ProfileSectionPagerPage<Content: View>: View {
    @ObservedObject var restingPage: ProfileSectionPageState
    let page: Int
    @ViewBuilder let content: Content

    var body: some View {
        content.accessibilityHidden(restingPage.page != page)
    }
}

struct ProfileSectionPagerAnchor: UIViewRepresentable {
    let pager: ProfileSectionPager
    let page: Int

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.pager = pager
        view.page = page
        return view
    }

    func updateUIView(_ uiView: AnchorView, context: Context) {
        uiView.pager = pager
        uiView.page = page
        uiView.report()
    }

    final class AnchorView: UIView {
        weak var pager: ProfileSectionPager?
        var page = 0

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        func report() {
            guard let pager, window != nil else { return }
            guard let list = sequence(first: superview, next: { $0?.superview })
                .lazy
                .compactMap({ $0 as? UIScrollView })
                .first
            else { return }
            pager.register(page: page, list: list, anchor: self)
        }
    }
}

private final class ProfileSectionPagerContainer: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        accessibilityElementsHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
