import Combine
import SwiftUI
import UIKit

@MainActor
enum PhotoViewerHost {
    static func makeController<Root: View>(rootView: Root) -> (container: UIViewController, update: (Root) -> Void) {
        let controller = PhotoViewerController()
        let hosting = UIHostingController(rootView: PhotoViewerRoot(content: rootView, bars: controller.bars))
        hosting.view.backgroundColor = .clear
        controller.setViewControllers([PhotoViewerScreen(hosting: hosting)], animated: false)

        controller.modalPresentationStyle = .overFullScreen
        controller.overrideUserInterfaceStyle = .dark
        controller.modalPresentationCapturesStatusBarAppearance = true
        let bars = controller.bars
        return (controller, { [weak hosting] root in
            hosting?.rootView = PhotoViewerRoot(content: root, bars: bars)
        })
    }

    static func present(_ controller: UIViewController, from presenter: UIViewController) {
        var top = presenter
        while let presented = top.presentedViewController {
            top = presented
        }
        top.present(controller, animated: false)
    }
}

private struct PhotoViewerRoot<Content: View>: View {
    let content: Content
    let bars: PhotoViewerBars

    var body: some View {
        content.environment(\.photoViewerBars, bars)
    }
}

struct PhotoViewerBarsConfiguration {
    var title: String?
    var subtitle: String?
    var isVisible: Bool
    var isYieldingToMotion: Bool
    var isStatusBarHidden: Bool
    var actions: [GalleryAction]
    var currentPhoto: GalleryPhoto?
    var onClose: PhotoViewerClose
}

struct PhotoViewerBars {
    let apply: (PhotoViewerBarsConfiguration) -> Void
    let insets: PhotoViewerBarInsets
}

@MainActor
final class PhotoViewerBarInsets: ObservableObject {
    @Published fileprivate(set) var top: CGFloat = 0
    @Published fileprivate(set) var bottom: CGFloat = 0
}

private struct PhotoViewerBarsKey: EnvironmentKey {
    static let defaultValue: PhotoViewerBars? = nil
}

extension EnvironmentValues {
    var photoViewerBars: PhotoViewerBars? {
        get { self[PhotoViewerBarsKey.self] }
        set { self[PhotoViewerBarsKey.self] = newValue }
    }
}

private final class PhotoViewerController: UINavigationController {
    private let barInsets = PhotoViewerBarInsets()
    private(set) lazy var bars = PhotoViewerBars(
        apply: { [weak self] configuration in self?.apply(configuration) },
        insets: barInsets
    )

    private var configuration: PhotoViewerBarsConfiguration?
    private var actionItems: [String: UIBarButtonItem] = [:]
    private var runningActionIDs: Set<String> = []
    private var checkmarkTasks: [String: Task<Void, Never>] = [:]
    private var isStatusBarHiddenByViewer = false
    private var barsTransition = 0
    private let successFeedback = UINotificationFeedbackGenerator()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        let navigationAppearance = UINavigationBarAppearance()
        navigationAppearance.configureWithTransparentBackground()
        navigationBar.standardAppearance = navigationAppearance
        navigationBar.scrollEdgeAppearance = navigationAppearance
        navigationBar.compactAppearance = navigationAppearance
        navigationBar.compactScrollEdgeAppearance = navigationAppearance

        let toolbarAppearance = UIToolbarAppearance()
        toolbarAppearance.configureWithTransparentBackground()
        toolbar.standardAppearance = toolbarAppearance
        toolbar.scrollEdgeAppearance = toolbarAppearance
        toolbar.compactAppearance = toolbarAppearance
        toolbar.compactScrollEdgeAppearance = toolbarAppearance

        setNavigationBarHidden(true, animated: false)
        setToolbarHidden(true, animated: false)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = view.bounds.width
        let top = view.safeAreaInsets.top + navigationBar.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let toolbarHeight = toolbar.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let bottom = view.safeAreaInsets.bottom + (hasToolbar ? toolbarHeight : 0)
        if barInsets.top != top { barInsets.top = top }
        if barInsets.bottom != bottom { barInsets.bottom = bottom }
    }

    private var hasToolbar: Bool {
        !(configuration?.actions.isEmpty ?? true)
    }

    override var childForStatusBarHidden: UIViewController? { nil }
    override var childForStatusBarStyle: UIViewController? { nil }
    override var prefersStatusBarHidden: Bool { isStatusBarHiddenByViewer }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { .fade }

    private func apply(_ new: PhotoViewerBarsConfiguration) {
        loadViewIfNeeded()
        let old = configuration
        configuration = new
        guard let item = topViewController?.navigationItem else { return }

        if old == nil {
            item.rightBarButtonItem = .dismissItem(.close) { [weak self] in
                self?.configuration?.onClose(nil)
            }
        }
        if old?.title != new.title || old?.subtitle != new.subtitle {
            applyTitle(new.title, subtitle: new.subtitle, to: item)
        }
        if old.map({ $0.actions.map(\.id) }) != new.actions.map(\.id) {
            rebuildToolbar(for: new.actions)
        }
        updateActionAvailability()

        if old?.isVisible != new.isVisible || old?.isStatusBarHidden != new.isStatusBarHidden {
            let yields = new.isYieldingToMotion && !new.isVisible
            setBars(visible: new.isVisible, statusBarHidden: new.isStatusBarHidden, animated: old != nil && !yields)
        }
    }

    private func applyTitle(_ title: String?, subtitle: String?, to item: UINavigationItem) {
        if #available(iOS 26.0, *) {
            item.title = title
            item.subtitle = subtitle
        } else {
            item.titleView = PhotoViewerTitleView(title: title, subtitle: subtitle)
        }
    }

    private func setBars(visible: Bool, statusBarHidden: Bool, animated: Bool) {
        barsTransition += 1
        let transition = barsTransition
        let showsToolbar = visible && hasToolbar
        isStatusBarHiddenByViewer = statusBarHidden

        guard animated else {
            navigationBar.alpha = 1
            toolbar.alpha = 1
            setNavigationBarHidden(!visible, animated: false)
            setToolbarHidden(!showsToolbar, animated: false)
            setNeedsStatusBarAppearanceUpdate()
            return
        }

        UIView.animate(PhotoViewerChromeState.animation) {
            self.setNeedsStatusBarAppearanceUpdate()
        }

        if visible, isNavigationBarHidden {
            setNavigationBarHidden(false, animated: false)
            navigationBar.alpha = 0
        }
        if showsToolbar, isToolbarHidden {
            setToolbarHidden(false, animated: false)
            toolbar.alpha = 0
        }
        view.layoutIfNeeded()

        UIView.animate(
            PhotoViewerChromeState.animation,
            changes: {
                self.navigationBar.alpha = visible ? 1 : 0
                self.toolbar.alpha = showsToolbar ? 1 : 0
            },
            completion: { [weak self] in
                guard let self, self.barsTransition == transition else { return }
                if !visible {
                    self.setNavigationBarHidden(true, animated: false)
                }
                if !showsToolbar {
                    self.setToolbarHidden(true, animated: false)
                }
                self.navigationBar.alpha = 1
                self.toolbar.alpha = 1
            }
        )
    }

    private func rebuildToolbar(for actions: [GalleryAction]) {
        checkmarkTasks.values.forEach { $0.cancel() }
        checkmarkTasks = [:]
        actionItems = [:]

        func items(_ placement: GalleryAction.Placement) -> [UIBarButtonItem] {
            actions.filter { $0.placement == placement }.map { action in
                let item = UIBarButtonItem()
                item.primaryAction = UIAction(
                    title: action.title,
                    image: UIImage(systemName: action.systemImage)
                ) { [weak self, weak item] _ in
                    guard let self, let item else { return }
                    self.trigger(actionID: action.id, from: item)
                }
                item.accessibilityLabel = action.title
                actionItems[action.id] = item
                return item
            }
        }

        let toolbarItems = items(.leading)
            + [.flexibleSpace()]
            + items(.center)
            + [.flexibleSpace()]
            + items(.trailing)
        topViewController?.setToolbarItems(actions.isEmpty ? nil : toolbarItems, animated: false)
        setToolbarHidden(actions.isEmpty || isNavigationBarHidden, animated: false)
        view.setNeedsLayout()
    }

    private func updateActionAvailability() {
        let hasPhoto = configuration?.currentPhoto != nil
        for (id, item) in actionItems {
            item.isEnabled = hasPhoto && !runningActionIDs.contains(id)
        }
    }

    private func trigger(actionID: String, from item: UIBarButtonItem) {
        guard let action = configuration?.actions.first(where: { $0.id == actionID }),
              let photo = configuration?.currentPhoto else { return }
        guard let confirmation = action.confirmation else {
            run(action, photo: photo)
            return
        }
        let sheet = UIAlertController(title: confirmation.message, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(
            title: confirmation.actionTitle,
            style: action.isDestructive ? .destructive : .default
        ) { [weak self] _ in
            self?.run(action, photo: photo)
        })
        sheet.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        sheet.popoverPresentationController?.sourceItem = item
        present(sheet, animated: true)
    }

    private func run(_ action: GalleryAction, photo: GalleryPhoto) {
        if action.closesViewer {
            configuration?.onClose {
                Task { @MainActor in _ = await action.perform(photo) }
            }
            return
        }
        runningActionIDs.insert(action.id)
        updateActionAvailability()
        Task { @MainActor [weak self] in
            let outcome = await action.perform(photo)
            guard let self else { return }
            runningActionIDs.remove(action.id)
            updateActionAvailability()
            switch outcome {
            case .none:
                break
            case let .done(announcement):
                UIAccessibility.post(notification: .announcement, argument: announcement)
                successFeedback.notificationOccurred(.success)
                showCheckmark(on: action)
            case let .failure(text):
                let alert = UIAlertController(title: "Не получилось", message: text, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .cancel))
                present(alert, animated: true)
            }
        }
    }

    private func showCheckmark(on action: GalleryAction) {
        guard let item = actionItems[action.id],
              let checkmark = UIImage(systemName: "checkmark"),
              let original = UIImage(systemName: action.systemImage) else { return }
        item.setSymbolImage(checkmark, contentTransition: .replace)
        checkmarkTasks[action.id]?.cancel()
        checkmarkTasks[action.id] = Task { @MainActor [weak item] in
            do {
                try await Task.sleep(for: .seconds(1.5))
            } catch {
                return
            }
            item?.setSymbolImage(original, contentTransition: .replace)
        }
    }
}

private final class PhotoViewerScreen: UIViewController {
    private let hosting: UIViewController

    init(hosting: UIViewController) {
        self.hosting = hosting
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        addChild(hosting)
        hosting.view.frame = view.bounds
        hosting.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(hosting.view)
        hosting.didMove(toParent: self)
    }
}

private final class PhotoViewerTitleView: UIStackView {
    init(title: String?, subtitle: String?) {
        super.init(frame: .zero)
        axis = .vertical
        alignment = .center
        spacing = 1
        if let title {
            let label = UILabel()
            label.text = title
            label.font = .preferredFont(forTextStyle: .headline)
            label.adjustsFontForContentSizeCategory = true
            label.textColor = .label
            addArrangedSubview(label)
        }
        if let subtitle {
            let label = UILabel()
            label.text = subtitle
            label.font = .preferredFont(forTextStyle: .caption1)
            label.adjustsFontForContentSizeCategory = true
            label.textColor = .secondaryLabel
            addArrangedSubview(label)
        }
        isAccessibilityElement = true
        accessibilityLabel = [title, subtitle].compactMap { $0 }.joined(separator: ", ")
        accessibilityTraits = .header
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
