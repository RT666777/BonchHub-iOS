import ObjectiveC
import UIKit

protocol GlassLumaRangeHosting: UIView {
    var glassLumaRange: ClosedRange<Double>? { get }
}

nonisolated enum GlassLumaRange {
    static let light: ClosedRange<Double> = 0.60...0.61
    static let dark: ClosedRange<Double> = 0.0...0.15

    static func range(for style: UIUserInterfaceStyle) -> ClosedRange<Double> {
        style == .dark ? dark : light
    }

    static func installIfNeeded() {
        guard #available(iOS 26.0, *) else { return }
        _ = installation
    }

    private static let backdropClassNames = [
        "_TtC5UIKit17UISDFBackdropView",
        "_TtC5UIKitP33_ACD4A08F4BE9D00246F2A9C24A80CA8817UISDFBackdropView"
    ]
    private static let selector = NSSelectorFromString("backdropLayer:didChangeLuma:")
    private static let expectedTypeEncoding = "v32@0:8@16d24"

    private typealias DidChangeLuma = @convention(c) (AnyObject, Selector, CALayer, Double) -> Void

    private static let installation: Void = {
        for name in backdropClassNames {
            guard let backdropClass = NSClassFromString(name) else { continue }
            install(on: backdropClass)
            return
        }
    }()

    private static func install(on backdropClass: AnyClass) {
        guard let method = class_getInstanceMethod(backdropClass, selector),
              let encoding = method_getTypeEncoding(method),
              String(cString: encoding) == expectedTypeEncoding else {
            return
        }

        let original = unsafeBitCast(method_getImplementation(method), to: DidChangeLuma.self)
        let selector = selector
        let replacement: @convention(block) @Sendable (AnyObject, CALayer, Double) -> Void = { view, layer, luma in
            var luma = luma
            if Thread.isMainThread {
                let range = MainActor.assumeIsolated {
                    (view as? UIView).flatMap(hostRange(above:))
                }
                if let range {
                    luma = min(max(luma, range.lowerBound), range.upperBound)
                }
            }
            original(view, selector, layer, luma)
        }
        class_replaceMethod(
            backdropClass,
            selector,
            imp_implementationWithBlock(replacement),
            encoding
        )
    }

    @MainActor
    private static func hostRange(above view: UIView) -> ClosedRange<Double>? {
        var current = view.superview
        while let candidate = current {
            if let host = candidate as? GlassLumaRangeHosting {
                return host.glassLumaRange
            }
            current = candidate.superview
        }
        return nil
    }
}
