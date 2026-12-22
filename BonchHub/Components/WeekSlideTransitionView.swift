import SwiftUI
import UIKit

struct WeekSlideTransitionView<Content: View>: UIViewControllerRepresentable {
    let transitionID: UUID
    let direction: Edge
    let isAnimationEnabled: Bool
    let clipsToBounds: Bool
    let content: Content

    init(
        transitionID: UUID,
        direction: Edge,
        isAnimationEnabled: Bool,
        clipsToBounds: Bool = true,
        @ViewBuilder content: () -> Content
    ) {
        self.transitionID = transitionID
        self.direction = direction
        self.isAnimationEnabled = isAnimationEnabled
        self.clipsToBounds = clipsToBounds
        self.content = content()
    }

    func makeCoordinator() -> WeekSlideTransitionCoordinator {
        WeekSlideTransitionCoordinator(
            transitionID: transitionID,
            direction: direction
        )
    }

    func makeUIViewController(context: Context) -> ContainerViewController {
        let controller = ContainerViewController()
        controller.setClippingEnabled(clipsToBounds)
        let coordinator = context.coordinator
        let theme = NestedHostingTheme(NestedHostingAppearance(context.environment))
        coordinator.theme = theme
        coordinator.content = AnyView(content)
        theme.install(in: controller.view)
        theme.onChange = { [weak coordinator] in coordinator?.restyle() }
        coordinator.installInitial(coordinator.makeHostingController(), into: controller)

        return controller
    }

    func updateUIViewController(_ uiViewController: ContainerViewController, context: Context) {
        uiViewController.setClippingEnabled(clipsToBounds)
        let coordinator = context.coordinator
        coordinator.direction = direction
        coordinator.content = AnyView(content)
        coordinator.theme?.update(parent: NestedHostingAppearance(context.environment))

        guard coordinator.hostingController != nil else {
            coordinator.installInitial(coordinator.makeHostingController(), into: uiViewController)
            return
        }

        if coordinator.transitionID == transitionID {
            coordinator.restyle()
            return
        }

        let nextHost = coordinator.makeHostingController()

        if isAnimationEnabled {
            coordinator.performTransition(
                to: nextHost,
                in: uiViewController
            )
        } else {
            coordinator.replaceWithoutAnimation(
                with: nextHost,
                in: uiViewController
            )
        }

        coordinator.transitionID = transitionID
    }
}

final class ContainerViewController: UIViewController {
    func setClippingEnabled(_ isEnabled: Bool) {
        view.clipsToBounds = isEnabled
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }
}

@MainActor
final class WeekSlideTransitionCoordinator {
    var transitionID: UUID
    var direction: Edge
    var hostingController: UIHostingController<AnyView>?
    var theme: NestedHostingTheme?
    var content = AnyView(EmptyView())

    init(transitionID: UUID, direction: Edge) {
        self.transitionID = transitionID
        self.direction = direction
    }

    func makeHostingController() -> UIHostingController<AnyView> {
        let controller = UIHostingController(rootView: root())
        theme?.apply(to: controller)
        controller.view.backgroundColor = .clear
        return controller
    }

    func restyle() {
        guard let host = hostingController else { return }
        theme?.apply(to: host)
        host.rootView = root()
        host.view.setNeedsLayout()
    }

    private func root() -> AnyView {
        guard let theme else { return content }
        return AnyView(theme.root(content))
    }

    func installInitial(_ hostingController: UIHostingController<AnyView>, into container: ContainerViewController) {
        attach(hostingController, to: container)
        hostingController.didMove(toParent: container)
        self.hostingController = hostingController
    }

    func replaceWithoutAnimation(with nextHost: UIHostingController<AnyView>, in container: ContainerViewController) {
        guard let currentHost = hostingController else {
            installInitial(nextHost, into: container)
            return
        }

        swap(from: currentHost, to: nextHost, in: container)
        hostingController = nextHost
    }

    func performTransition(to nextHost: UIHostingController<AnyView>, in container: ContainerViewController) {
        guard let currentHost = hostingController else {
            installInitial(nextHost, into: container)
            return
        }

        let width = max(container.view.bounds.width, UIScreen.main.bounds.width)
        let incomingOffset = direction == .trailing ? width : -width
        let outgoingOffset = -incomingOffset

        attach(nextHost, to: container)
        nextHost.didMove(toParent: container)
        nextHost.view.transform = CGAffineTransform(translationX: incomingOffset, y: 0)
        nextHost.view.alpha = 1

        UIView.animate(
            withDuration: 0.25,
            delay: 0,
            options: [.curveEaseInOut, .beginFromCurrentState, .allowUserInteraction]
        ) {
            currentHost.view.transform = CGAffineTransform(translationX: outgoingOffset, y: 0)
            nextHost.view.transform = .identity
        } completion: { _ in
            currentHost.willMove(toParent: nil)
            currentHost.view.removeFromSuperview()
            currentHost.removeFromParent()
        }

        hostingController = nextHost
    }

    private func swap(
        from currentHost: UIHostingController<AnyView>,
        to nextHost: UIHostingController<AnyView>,
        in container: ContainerViewController
    ) {
        attach(nextHost, to: container)
        currentHost.willMove(toParent: nil)
        currentHost.view.removeFromSuperview()
        currentHost.removeFromParent()
        nextHost.didMove(toParent: container)
    }

    private func attach(_ hostingController: UIHostingController<AnyView>, to container: ContainerViewController) {
        container.addChild(hostingController)
        hostingController.view.translatesAutoresizingMaskIntoConstraints = false
        container.view.addSubview(hostingController.view)

        NSLayoutConstraint.activate([
            hostingController.view.topAnchor.constraint(equalTo: container.view.topAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: container.view.bottomAnchor),
            hostingController.view.leadingAnchor.constraint(equalTo: container.view.leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: container.view.trailingAnchor)
        ])
    }
}
