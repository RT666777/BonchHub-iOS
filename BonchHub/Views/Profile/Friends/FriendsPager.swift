import SwiftUI
import UIKit

@MainActor
@Observable
final class FriendsPager<Section: Hashable> {
    let pages: [Section]
    fileprivate(set) var heading: Section
    fileprivate(set) var resting: Section

    @ObservationIgnored fileprivate weak var controller: FriendsPagerController?

    init(pages: [Section], initial: Section) {
        self.pages = pages
        heading = initial
        resting = initial
    }

    func select(_ section: Section) {
        guard let index = pages.firstIndex(of: section) else { return }
        heading = section
        controller?.scroll(to: index, animated: true)
    }
}

@MainActor
fileprivate protocol FriendsPagerState: AnyObject {
    var pageCount: Int { get }
    var restingIndex: Int { get }
    func setHeading(_ index: Int)
    func setResting(_ index: Int)
}

extension FriendsPager: FriendsPagerState {
    fileprivate var pageCount: Int { pages.count }
    fileprivate var restingIndex: Int { pages.firstIndex(of: resting) ?? 0 }
    fileprivate func setHeading(_ index: Int) {
        if heading != pages[index] { heading = pages[index] }
    }
    fileprivate func setResting(_ index: Int) {
        if heading != pages[index] { heading = pages[index] }
        if resting != pages[index] { resting = pages[index] }
    }
}

struct FriendsPagerView<Section: Hashable, Page: View>: UIViewControllerRepresentable {
    let pager: FriendsPager<Section>
    @ViewBuilder let page: (Section) -> Page

    func makeUIViewController(context: Context) -> FriendsPagerController {
        let controller = FriendsPagerController(pager: pager)
        pager.controller = controller
        update(controller, context: context)
        return controller
    }

    func updateUIViewController(_ controller: FriendsPagerController, context: Context) {
        pager.controller = controller
        update(controller, context: context)
    }

    private func update(_ controller: FriendsPagerController, context: Context) {
        let environment = context.environment
        controller.setPages(pager.pages.map { section in
            AnyView(page(section).environment(\.self, environment))
        })
    }
}

final class FriendsPagerController: UIViewController, UIScrollViewDelegate {
    private let pager: any FriendsPagerState
    private let scrollView = FriendsPagerScrollView()
    private var hosts: [UIHostingController<AnyView>] = []
    private var restingIndex: Int
    private var didPlaceInitialPage = false

    fileprivate init(pager: any FriendsPagerState) {
        self.pager = pager
        restingIndex = pager.restingIndex
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        scrollView.isPagingEnabled = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceVertical = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.delegate = self
        if #available(iOS 26.0, *) {
            scrollView.topEdgeEffect.isHidden = true
            scrollView.bottomEdgeEffect.isHidden = true
        }
        view.addSubview(scrollView)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        scrollView.attachBackGesture()
    }

    func setPages(_ views: [AnyView]) {
        if hosts.count != views.count {
            hosts.forEach { host in
                host.willMove(toParent: nil)
                host.view.removeFromSuperview()
                host.removeFromParent()
            }
            hosts = views.map { view in
                let host = UIHostingController(rootView: view)
                host.safeAreaRegions = .container
                host.view.backgroundColor = .clear
                return host
            }
            for host in hosts {
                addChild(host)
                scrollView.addSubview(host.view)
                host.didMove(toParent: self)
            }
            view.setNeedsLayout()
        } else {
            for (host, view) in zip(hosts, views) {
                host.rootView = view
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = view.bounds.size
        guard size.width > 0 else { return }
        if scrollView.frame != view.bounds {
            scrollView.frame = view.bounds
        }
        for (index, host) in hosts.enumerated() {
            let frame = CGRect(x: CGFloat(index) * size.width, y: 0, width: size.width, height: size.height)
            if host.view.frame != frame { host.view.frame = frame }
        }
        let contentSize = CGSize(width: size.width * CGFloat(hosts.count), height: size.height)
        if scrollView.contentSize != contentSize {
            scrollView.contentSize = contentSize
            place(at: restingIndex)
        }
        if !didPlaceInitialPage {
            didPlaceInitialPage = true
            place(at: restingIndex)
        }
    }

    private func place(at index: Int) {
        let x = CGFloat(index) * scrollView.bounds.width
        if scrollView.contentOffset.x != x {
            scrollView.contentOffset = CGPoint(x: x, y: 0)
        }
    }

    func scroll(to index: Int, animated: Bool) {
        let x = CGFloat(index) * scrollView.bounds.width
        guard scrollView.contentOffset.x != x else {
            settle()
            return
        }
        scrollView.setContentOffset(CGPoint(x: x, y: 0), animated: animated)
        if !animated { settle() }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let width = scrollView.bounds.width
        guard width > 0, scrollView.isTracking || scrollView.isDecelerating else { return }
        let index = min(max(Int((scrollView.contentOffset.x / width).rounded()), 0), pager.pageCount - 1)
        pager.setHeading(index)
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        settle()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { settle() }
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        settle()
    }

    private func settle() {
        let width = scrollView.bounds.width
        guard width > 0 else { return }
        let index = min(max(Int((scrollView.contentOffset.x / width).rounded()), 0), pager.pageCount - 1)
        restingIndex = index
        pager.setResting(index)
    }
}

private final class FriendsPagerScrollView: UIScrollView {
    private var didAttachBackGesture = false

    func attachBackGesture() {
        guard !didAttachBackGesture, let navigation = navigationController else { return }
        didAttachBackGesture = true
        if let edgePop = navigation.interactivePopGestureRecognizer {
            panGestureRecognizer.require(toFail: edgePop)
        }
    }

    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        if recognizer === panGestureRecognizer {
            let velocity = panGestureRecognizer.velocity(in: self)
            let translation = panGestureRecognizer.translation(in: self)
            let dx = abs(translation.x) + abs(translation.y) > 1 ? translation.x : velocity.x
            if contentOffset.x <= 0.5, dx > 0 { return false }
        }
        return super.gestureRecognizerShouldBegin(recognizer)
    }

    private var navigationController: UINavigationController? {
        var responder: UIResponder? = self
        while let current = responder {
            if let navigation = current as? UINavigationController { return navigation }
            responder = current.next
        }
        return nil
    }
}
