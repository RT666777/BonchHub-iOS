import SwiftUI
import UIKit

@MainActor
final class ThumbnailFrameRegistry {
    private final class Box {
        weak var view: UIView?
        init(_ view: UIView) { self.view = view }
    }

    private var boxes: [Int: Box] = [:]

    func register(_ view: UIView, at index: Int) {
        boxes[index] = Box(view)
    }

    func frame(at index: Int) -> CGRect? {
        guard let view = boxes[index]?.view, view.window != nil else { return nil }
        guard let window = PhotoTransitionCoordinator.hostWindow ?? view.window else { return nil }
        let frame = view.convert(view.bounds, to: window)
        guard frame.width > 0, frame.height > 0 else { return nil }
        guard frame.intersects(window.bounds) else { return nil }
        return frame
    }
}

struct ThumbnailFrameReporter: UIViewRepresentable {
    let index: Int
    let registry: ThumbnailFrameRegistry

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        registry.register(view, at: index)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        registry.register(uiView, at: index)
    }
}
