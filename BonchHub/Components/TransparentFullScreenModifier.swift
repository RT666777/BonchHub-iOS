import SwiftUI

private final class TransparentFullScreenCoordinator<OverlayContent: View> {
    var presentedController: UIViewController?
    var update: ((OverlayContent) -> Void)?

    func dismissPresented() {
        guard let presented = presentedController else { return }
        presentedController = nil
        update = nil
        presented.view.removeFromSuperview()
        presented.dismiss(animated: false)
    }
}

struct TransparentFullScreenModifier<OverlayContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    let overlayContent: (Binding<Bool>) -> OverlayContent

    func body(content: Content) -> some View {
        content.background(
            TransparentFullScreenPresenter(isPresented: $isPresented, content: overlayContent)
        )
    }
}

private struct TransparentFullScreenPresenter<OverlayContent: View>: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let content: (Binding<Bool>) -> OverlayContent

    typealias Coordinator = TransparentFullScreenCoordinator<OverlayContent>

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context: Context) -> UIViewController {
        let vc = UIViewController()
        vc.view.backgroundColor = .clear
        return vc
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        let coordinator = context.coordinator
        if isPresented {
            let source = $isPresented
            let closingBinding = Binding<Bool>(
                get: { source.wrappedValue },
                set: { [weak coordinator] newValue in
                    source.wrappedValue = newValue
                    if !newValue { coordinator?.dismissPresented() }
                }
            )
            let overlay = content(closingBinding)
            if coordinator.presentedController == nil {
                guard let window = UIApplication.shared.connectedScenes
                        .compactMap({ $0 as? UIWindowScene })
                        .flatMap({ $0.windows })
                        .first(where: { $0.isKeyWindow }),
                      let rootVC = window.rootViewController else { return }

                let (controller, update) = PhotoViewerHost.makeController(rootView: overlay)
                coordinator.presentedController = controller
                coordinator.update = update
                DispatchQueue.main.async { [weak coordinator] in
                    guard let coordinator, coordinator.presentedController === controller else { return }
                    PhotoViewerHost.present(controller, from: rootVC)
                }
            } else {
                coordinator.update?(overlay)
            }
        } else {
            coordinator.dismissPresented()
        }
    }

    static func dismantleUIViewController(_ uiViewController: UIViewController, coordinator: Coordinator) {
        coordinator.dismissPresented()
    }
}

extension View {
    func transparentFullScreenOverlay<Content: View>(
        isPresented: Binding<Bool>,
        @ViewBuilder content: @escaping (Binding<Bool>) -> Content
    ) -> some View {
        modifier(TransparentFullScreenModifier(isPresented: isPresented, overlayContent: content))
    }
}
