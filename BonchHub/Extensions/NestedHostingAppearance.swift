import SwiftUI
import UIKit

struct NestedHostingAppearance: Equatable {
    let colorScheme: ColorScheme

    init(_ environment: EnvironmentValues) {
        colorScheme = environment.colorScheme
    }

    static let tintColor: UIColor = .systemBlue
}

@MainActor
final class NestedHostingTheme {
    private(set) var colorScheme: ColorScheme
    private weak var container: UIView?
    var onChange: (() -> Void)?

    init(_ parent: NestedHostingAppearance) {
        colorScheme = parent.colorScheme
    }

    func install(in container: UIView) {
        guard self.container == nil else { return }
        self.container = container
        container.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (_: UIView, _: UITraitCollection) in
            self?.containerDidChange()
        }
        let anchor = NestedHostingWindowAnchor()
        anchor.onMoveToWindow = { [weak self] in self?.containerDidChange() }
        container.addSubview(anchor)
    }

    func update(parent: NestedHostingAppearance) {
        colorScheme = parent.colorScheme
    }

    func root<Content: View>(_ content: Content) -> some View {
        content.environment(\.colorScheme, colorScheme)
    }

    func apply(to controller: UIViewController) {
        let style: UIUserInterfaceStyle = colorScheme == .dark ? .dark : .light
        if controller.overrideUserInterfaceStyle != style {
            controller.overrideUserInterfaceStyle = style
        }
        let view = controller.view!
        view.tintColor = NestedHostingAppearance.tintColor
        view.tintAdjustmentMode = .normal
    }

    private func containerDidChange() {
        guard let container, container.window != nil else { return }
        let scheme: ColorScheme
        switch container.traitCollection.userInterfaceStyle {
        case .dark: scheme = .dark
        case .light: scheme = .light
        default: return
        }
        guard scheme != colorScheme else { return }
        colorScheme = scheme
        onChange?()
    }
}

private final class NestedHostingWindowAnchor: UIView {
    var onMoveToWindow: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            onMoveToWindow?()
        }
    }
}
