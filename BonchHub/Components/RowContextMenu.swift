import SwiftUI
import UIKit
import Combine

struct RowContextMenuItem: Identifiable {
    let title: String
    var subtitle: String? = nil
    let systemImage: String
    let action: () -> Void

    var id: String { title }
}

struct RowContextMenuSection {
    var title: String? = nil
    let items: [RowContextMenuItem]
}

extension View {
    func rowContextMenu(
        cornerRadius: CGFloat = 12,
        sections: @escaping () -> [RowContextMenuSection],
        onTap: @escaping () -> Void
    ) -> some View {
        RowContextMenuHost(
            content: self,
            cornerRadius: cornerRadius,
            sections: sections,
            onTap: onTap
        )
    }
}

private struct RowContextMenuHost<Content: View>: UIViewControllerRepresentable {
    let content: Content
    let cornerRadius: CGFloat
    let sections: () -> [RowContextMenuSection]
    let onTap: () -> Void

    func makeCoordinator() -> RowContextMenuCoordinator {
        RowContextMenuCoordinator()
    }

    func makeUIViewController(context: Context) -> RowContextMenuController<Content> {
        let coordinator = context.coordinator
        apply(to: coordinator)
        let theme = NestedHostingTheme(NestedHostingAppearance(context.environment))
        coordinator.theme = theme
        let controller = RowContextMenuController(rootView: row(coordinator, colorScheme: theme.colorScheme))
        theme.install(in: controller.view)
        theme.apply(to: controller.host)
        theme.onChange = { [weak controller, weak theme] in
            guard let controller, let theme else { return }
            theme.apply(to: controller.host)
            controller.host.rootView = controller.host.rootView.with(colorScheme: theme.colorScheme)
        }
        coordinator.attach(to: controller.view)
        return controller
    }

    func updateUIViewController(_ controller: RowContextMenuController<Content>, context: Context) {
        let coordinator = context.coordinator
        apply(to: coordinator)
        let colorScheme: ColorScheme
        if let theme = coordinator.theme {
            theme.update(parent: NestedHostingAppearance(context.environment))
            theme.apply(to: controller.host)
            colorScheme = theme.colorScheme
        } else {
            colorScheme = context.environment.colorScheme
        }
        withTransaction(context.transaction) {
            controller.host.rootView = row(coordinator, colorScheme: colorScheme)
        }
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiViewController controller: RowContextMenuController<Content>,
        context: Context
    ) -> CGSize? {
        controller.host.sizeThatFits(in: CGSize(
            width: proposal.width ?? .infinity,
            height: proposal.height ?? .infinity
        ))
    }

    private func apply(to coordinator: RowContextMenuCoordinator) {
        coordinator.cornerRadius = cornerRadius
        coordinator.sections = sections
        coordinator.onTap = onTap
    }

    private func row(_ coordinator: RowContextMenuCoordinator, colorScheme: ColorScheme) -> RowContextMenuRow<Content> {
        RowContextMenuRow(
            content: content,
            colorScheme: colorScheme,
            cornerRadius: cornerRadius,
            highlight: coordinator.highlight,
            sections: sections,
            onTap: onTap
        )
    }
}

final class RowContextMenuController<Content: View>: UIViewController {
    let host: UIHostingController<RowContextMenuRow<Content>>

    init(rootView: RowContextMenuRow<Content>) {
        host = UIHostingController(rootView: rootView)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }
}

final class RowContextMenuHighlight: ObservableObject {
    @Published fileprivate(set) var color: Color = .clear
    @Published fileprivate(set) var isOn = false
}

struct RowContextMenuRow<Content: View>: View {
    let content: Content
    var colorScheme: ColorScheme
    let cornerRadius: CGFloat
    @ObservedObject var highlight: RowContextMenuHighlight
    let sections: () -> [RowContextMenuSection]
    let onTap: () -> Void

    var body: some View {
        row.environment(\.colorScheme, colorScheme)
    }

    func with(colorScheme: ColorScheme) -> Self {
        var copy = self
        copy.colorScheme = colorScheme
        return copy
    }

    private var row: some View {
        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(highlight.color)
                    .opacity(highlight.isOn ? 1 : 0)
                    .animation(highlight.isOn ? nil : .easeOut(duration: 0.4), value: highlight.isOn)
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onTap() }
            .accessibilityActions {
                ForEach(sections().flatMap(\.items)) { item in
                    Button(item.title, action: item.action)
                }
            }
    }
}

final class RowContextMenuCoordinator: NSObject, UIContextMenuInteractionDelegate {
    var cornerRadius: CGFloat = 12
    var sections: () -> [RowContextMenuSection] = { [] }
    var onTap: () -> Void = {}
    let highlight = RowContextMenuHighlight()
    var theme: NestedHostingTheme?

    private weak var rowView: UIView?

    override init() {
        super.init()
        ContextMenuDismissalTuning.installIfNeeded()
    }

    func attach(to view: UIView) {
        rowView = view
        view.addInteraction(UIContextMenuInteraction(delegate: self))
        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))
    }

    @objc private func handleTap() {
        onTap()
    }

    private func platterColor(for view: UIView) -> UIColor {
        UIColor.systemBackground.resolvedColor(with: view.traitCollection.modifyingTraits {
            $0.userInterfaceLevel = .elevated
        })
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        let sections = sections()
        guard !sections.isEmpty else { return nil }
        let menu = UIMenu(children: sections.map { Self.menu(for: $0) })
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in menu }
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configuration: UIContextMenuConfiguration,
        highlightPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? {
        targetedPreview()
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configuration: UIContextMenuConfiguration,
        dismissalPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? {
        targetedPreview()
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willDisplayMenuFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        ContextMenuDismissalTuning.isRowMenuActive = true
        if let rowView {
            highlight.color = Color(uiColor: platterColor(for: rowView))
        }
        highlight.isOn = true
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration,
        animator: any UIContextMenuInteractionCommitAnimating
    ) {
        animator.preferredCommitStyle = .dismiss
        animator.addCompletion { [weak self] in
            self?.onTap()
        }
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willEndFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        let finish = { [weak self] in
            ContextMenuDismissalTuning.isRowMenuActive = false
            self?.highlight.isOn = false
        }
        if let animator {
            animator.addCompletion(finish)
        } else {
            finish()
        }
    }

    private func targetedPreview() -> UITargetedPreview? {
        guard let rowView, rowView.window != nil,
              rowView.bounds.width > 0, rowView.bounds.height > 0 else { return nil }

        let parameters = UIPreviewParameters()
        parameters.visiblePath = UIBezierPath(roundedRect: rowView.bounds, cornerRadius: cornerRadius)
        parameters.backgroundColor = platterColor(for: rowView)
        return UITargetedPreview(view: rowView, parameters: parameters)
    }

    private static func menu(for section: RowContextMenuSection) -> UIMenu {
        UIMenu(
            title: section.title ?? "",
            options: .displayInline,
            children: section.items.map { item in
                UIAction(
                    title: item.title,
                    subtitle: item.subtitle,
                    image: UIImage(systemName: item.systemImage)
                ) { _ in item.action() }
            }
        )
    }
}
