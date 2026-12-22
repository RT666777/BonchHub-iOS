import UIKit
import ObjectiveC

enum ContextMenuDismissalTuning {
    static let slowdown = 2.0

    static var isRowMenuActive = false

    private static var isInsideDismissal = false
    private static var isInstalled = false

    static func installIfNeeded() {
        guard !isInstalled else { return }
        isInstalled = true
        guard let marker = prepareDismissalMarker(),
              let spring = prepareSpringOverride(),
              let behavior = prepareBehaviorOverride() else { return }
        marker()
        spring()
        behavior()
    }

    private typealias Installer = () -> Void

    private typealias DismissalIMP = @convention(c) (AnyObject, Selector, Int, AnyObject?, AnyObject?) -> Void

    private static func prepareDismissalMarker() -> Installer? {
        guard let cls = NSClassFromString(["_UIRapid", "ClickPresentation", "Assistant"].joined()) else { return nil }
        let selector = NSSelectorFromString(["_animateDismissal", "WithReason:actions:completion:"].joined())
        guard let method = class_getInstanceMethod(cls, selector),
              let encoding = typeEncoding(of: method),
              encoding.hasPrefix("v"), encoding.filter({ $0 == "@" }).count == 3 else { return nil }

        return {
            let original = unsafeBitCast(method_getImplementation(method), to: DismissalIMP.self)
            let block: @convention(block) (AnyObject, Int, AnyObject?, AnyObject?) -> Void = { this, reason, actions, completion in
                isInsideDismissal = true
                defer { isInsideDismissal = false }
                original(this, selector, reason, actions, completion)
            }
            method_setImplementation(method, imp_implementationWithBlock(block))
        }
    }

    private static var isTuning: Bool { isRowMenuActive && isInsideDismissal }

    private typealias SpringIMP = @convention(c) (
        AnyClass, Selector, Double, Double, Bool, Double, Double, Double, Double, AnyObject?, AnyObject?
    ) -> Void

    private static func prepareSpringOverride() -> Installer? {
        let selector = NSSelectorFromString([
            "_animateUsingSpringWithDampingRatio:response:tracking:",
            "dampingRatioSmoothing:responseSmoothing:targetSmoothing:",
            "projectionDeceleration:animations:completion:"
        ].joined())
        guard let method = class_getClassMethod(UIView.self, selector),
              let encoding = typeEncoding(of: method),
              encoding.hasPrefix("v"), encoding.filter({ $0 == "d" }).count == 6 else { return nil }

        return {
            let original = unsafeBitCast(method_getImplementation(method), to: SpringIMP.self)
            let block: @convention(block) (
                AnyClass, Double, Double, Bool, Double, Double, Double, Double, AnyObject?, AnyObject?
            ) -> Void = { cls, damping, response, tracking, dSmooth, rSmooth, tSmooth, decel, animations, completion in
                let response = isTuning && !tracking ? response * slowdown : response
                original(cls, selector, damping, response, tracking, dSmooth, rSmooth, tSmooth, decel, animations, completion)
            }
            method_setImplementation(method, imp_implementationWithBlock(block))
        }
    }

    private typealias BehaviorIMP = @convention(c) (AnyClass, Selector, AnyObject?, Bool, AnyObject?, AnyObject?) -> Void

    private static func prepareBehaviorOverride() -> Installer? {
        let selector = NSSelectorFromString("_animateUsingSpringBehavior:tracking:animations:completion:")
        guard let method = class_getClassMethod(UIView.self, selector),
              typeEncoding(of: method)?.hasPrefix("v") == true,
              let settingsClass = NSClassFromString(["UIViewSpring", "AnimationBehaviorSettings"].joined()) as? NSObject.Type,
              makeSettings(settingsClass, like: nil) != nil else { return nil }

        return {
            let original = unsafeBitCast(method_getImplementation(method), to: BehaviorIMP.self)
            let block: @convention(block) (AnyClass, AnyObject?, Bool, AnyObject?, AnyObject?) -> Void = { cls, behavior, tracking, animations, completion in
                var behavior = behavior
                if isTuning, !tracking,
                   let system = behavior as? NSObject, system.isKind(of: settingsClass),
                   let tuned = makeSettings(settingsClass, like: system) {
                    behavior = tuned
                }
                original(cls, selector, behavior, tracking, animations, completion)
            }
            method_setImplementation(method, imp_implementationWithBlock(block))
        }
    }

    private static func makeSettings(_ settingsClass: NSObject.Type, like system: NSObject?) -> NSObject? {
        for name in ["response", "setResponse:", "dampingRatio", "setDampingRatio:", "copyWithZone:"] {
            guard settingsClass.instancesRespond(to: NSSelectorFromString(name)) else { return nil }
        }
        guard let system else { return settingsClass.init() }
        guard let response = system.value(forKey: "response") as? Double, response > 0,
              let tuned = system.copy() as? NSObject else { return nil }
        tuned.setValue(response * slowdown, forKey: "response")
        return tuned
    }

    private static func typeEncoding(of method: Method) -> String? {
        method_getTypeEncoding(method).map { String(cString: $0) }
    }
}
