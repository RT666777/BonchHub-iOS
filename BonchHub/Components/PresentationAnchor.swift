import SwiftUI
import UIKit

struct PresentationAnchor: UIViewControllerRepresentable {
    final class Handle {
        fileprivate weak var controller: UIViewController?

        @MainActor
        var sourceController: UIViewController? {
            guard let controller, controller.view.window != nil else { return nil }
            return controller
        }
    }

    let handle: Handle

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.isUserInteractionEnabled = false
        controller.view.backgroundColor = .clear
        handle.controller = controller
        return controller
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        handle.controller = uiViewController
    }
}
