import SwiftUI
import UIKit

nonisolated enum MenuHomePage: Hashable, Sendable, CaseIterable {
    case menu
    case feed

    var title: String {
        switch self {
        case .menu: return "Меню"
        case .feed: return "Лента"
        }
    }
}

@Observable
@MainActor
final class MenuHomePagerModel {
    var restingPage: MenuHomePage = .menu
    var headingPage: MenuHomePage = .menu
    var requestedPage: MenuHomePage?
    var isMenuScrolled = false

    @ObservationIgnored var feedActions: FeedPageActions?

    func show(_ page: MenuHomePage) {
        headingPage = page
        requestedPage = page
    }
}

struct FeedPageActions {
    let showMutedAuthors: () -> Void
    let compose: () -> Void
    let addToTabBar: () -> Void
}

struct MenuHomePager<Menu: View, Feed: View>: View {
    let model: MenuHomePagerModel
    @ViewBuilder var menu: Menu
    @ViewBuilder var feed: Feed

    @State private var position = ScrollPosition(idType: MenuHomePage.self)
    @State private var scrollTarget: MenuHomePage = .menu
    @State private var isFeedEdgeCovered = false
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                pageView(.menu) { menu }
                pageView(.feed) { feed }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .scrollPosition($position)
        .onScrollPhaseChange { _, phase, context in
            guard phase == .idle else { return }
            let settled = Self.page(at: context.geometry)
            scrollTarget = settled
            if settled != model.restingPage {
                model.restingPage = settled
            }
            if settled != model.headingPage {
                model.headingPage = settled
            }
        }
        .onChange(of: model.requestedPage) { _, requested in
            scroll(to: requested, animated: true)
        }
        .onAppear {
            scroll(to: model.requestedPage, animated: false)
        }
        .onPreferenceChange(FeedTopEdgeCoveredKey.self) { isCovered in
            isFeedEdgeCovered = isCovered
        }
        .pageTopEdge(isHidden: isTopEdgeHidden)
        .environment(model)
    }

    private var isTopEdgeHidden: Bool {
        switch model.restingPage {
        case .menu: return !model.isMenuScrolled
        case .feed: return isFeedEdgeCovered
        }
    }

    private func pageView(_ page: MenuHomePage, @ViewBuilder content: () -> some View) -> some View {
        content()
            .containerRelativeFrame(.horizontal)
            .accessibilityHidden(isVoiceOverEnabled && model.restingPage != page)
            .id(page)
    }

    private func scroll(to requested: MenuHomePage?, animated: Bool) {
        guard let requested else { return }
        model.requestedPage = nil
        guard requested != scrollTarget else { return }
        scrollTarget = requested
        if animated {
            withAnimation(.smooth) {
                position.scrollTo(id: requested)
            }
        } else {
            position.scrollTo(id: requested)
            model.restingPage = requested
            model.headingPage = requested
        }
    }

    private static func page(at geometry: ScrollGeometry) -> MenuHomePage {
        let width = geometry.containerSize.width
        guard width > 0 else { return .menu }
        let index = Int((geometry.contentOffset.x / width).rounded())
        let pages = MenuHomePage.allCases
        return pages[min(max(index, 0), pages.count - 1)]
    }
}

struct MenuHomeNavigationBar: View {
    let model: MenuHomePagerModel
    let onOpenNotifications: () -> Void

    @ObservedObject private var notifications = NotificationFeedStore.shared
    @EnvironmentObject private var announcements: AnnouncementsStore

    var body: some View {
        MenuHomeNavigationItems(
            page: model.headingPage,
            unreadCount: notifications.unreadCount + announcements.unread.count,
            model: model,
            onOpenNotifications: onOpenNotifications
        )
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
        .navigationTitle(model.headingPage.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct MenuHomeNavigationItems: UIViewControllerRepresentable {
    let page: MenuHomePage
    let unreadCount: Int
    let model: MenuHomePagerModel
    let onOpenNotifications: () -> Void

    func makeUIViewController(context: Context) -> MenuHomeNavigationItemsController {
        MenuHomeNavigationItemsController()
    }

    func updateUIViewController(_ controller: MenuHomeNavigationItemsController, context: Context) {
        controller.model = model
        controller.onOpenNotifications = onOpenNotifications
        controller.update(page: page, unreadCount: unreadCount)
    }

    static func dismantleUIViewController(_ controller: MenuHomeNavigationItemsController, coordinator: ()) {
        controller.removeItems()
    }
}

final class MenuHomeNavigationItemsController: UIViewController {
    var model: MenuHomePagerModel?
    var onOpenNotifications: () -> Void = {}

    private var page: MenuHomePage?
    private var unreadCount = -1
    private var lastAnimatedApply: CFTimeInterval = 0
    private weak var itemHost: UINavigationItem?
    private var isRemoved = false

    private lazy var toFeedItem = pageItem(to: .feed)
    private lazy var toMenuItem = pageItem(to: .menu)
    private lazy var bellItem = UIBarButtonItem(
        image: nil,
        primaryAction: UIAction { [weak self] _ in self?.onOpenNotifications() }
    )
    private lazy var composeItem: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "square.and.pencil"),
            primaryAction: UIAction { [weak self] _ in self?.model?.feedActions?.compose() }
        )
        item.accessibilityLabel = "Новая запись"
        return item
    }()
    private lazy var moreItem: UIBarButtonItem = {
        let muted = UIAction(
            title: "Скрытые авторы",
            image: UIImage(systemName: "person.crop.circle.badge.minus")
        ) { [weak self] _ in
            self?.model?.feedActions?.showMutedAuthors()
        }
        let addToTabBar = UIAction(
            title: "Добавить в таб-бар",
            image: UIImage(systemName: "pin")
        ) { [weak self] _ in
            self?.model?.feedActions?.addToTabBar()
        }
        let item = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: UIMenu(children: [addToTabBar, muted]))
        item.accessibilityLabel = "Ещё"
        return item
    }()

    private var hostItem: UINavigationItem? {
        var controller: UIViewController? = self
        while let current = controller {
            if current.parent is UINavigationController {
                return current.navigationItem
            }
            controller = current.parent
        }
        return nil
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        guard parent != nil, let page else { return }
        apply(page: page, animated: false)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard let page else { return }
        apply(page: page, animated: false)
    }

    func update(page: MenuHomePage, unreadCount: Int) {
        if unreadCount != self.unreadCount {
            let isFirst = self.unreadCount < 0
            self.unreadCount = unreadCount
            updateBell(animated: !isFirst)
        }
        guard page != self.page else { return }
        let isFirst = self.page == nil
        self.page = page
        if !isFirst {
            HapticManager.shared.selection()
        }
        let now = CACurrentMediaTime()
        let animated = !isFirst && now - lastAnimatedApply > 0.4
        if animated {
            lastAnimatedApply = now
        }
        apply(page: page, animated: animated)
    }

    private func apply(page: MenuHomePage, animated: Bool) {
        guard !isRemoved, let hostItem else { return }
        itemHost = hostItem
        hostItem.setLeftBarButtonItems([page == .feed ? toMenuItem : toFeedItem], animated: animated)
        hostItem.setRightBarButtonItems(page == .feed ? [composeItem, moreItem] : [bellItem], animated: animated)
    }

    func removeItems() {
        isRemoved = true
        guard let itemHost else { return }
        let own = [toFeedItem, toMenuItem, bellItem, composeItem, moreItem]
        itemHost.leftBarButtonItems = itemHost.leftBarButtonItems?.filter { !own.contains($0) }
        itemHost.rightBarButtonItems = itemHost.rightBarButtonItems?.filter { !own.contains($0) }
    }

    private func pageItem(to target: MenuHomePage) -> UIBarButtonItem {
        let item = UIBarButtonItem(
            image: UIImage(systemName: target.symbol),
            primaryAction: UIAction { [weak self] _ in self?.model?.show(target) }
        )
        item.accessibilityLabel = target.title
        return item
    }

    private func updateBell(animated: Bool) {
        let hasUnread = unreadCount > 0
        let configuration = hasUnread
            ? UIImage.SymbolConfiguration(paletteColors: [.systemRed, .label])
            : UIImage.SymbolConfiguration(hierarchicalColor: .label)
        let image = UIImage(systemName: hasUnread ? "bell.badge" : "bell", withConfiguration: configuration)
        if animated, let image {
            bellItem.setSymbolImage(image, contentTransition: .replace)
        } else {
            bellItem.image = image
        }
        bellItem.accessibilityLabel = "Уведомления"
        bellItem.accessibilityValue = hasUnread ? "\(unreadCount) непрочитанных" : "Все прочитаны"
    }
}

private extension MenuHomePage {
    var symbol: String {
        switch self {
        case .menu: return "square.grid.2x2"
        case .feed: return "newspaper"
        }
    }
}

private extension View {
    @ViewBuilder
    func pageTopEdge(isHidden: Bool) -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectHidden(isHidden, for: .top)
        } else {
            toolbarBackground(isHidden ? .automatic : .visible, for: .navigationBar)
        }
    }
}
