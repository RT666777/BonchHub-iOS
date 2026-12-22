import ObjectiveC
import UIKit

enum SystemNavigationTransition {
    static func makePushAnimator() -> UIViewControllerAnimatedTransitioning? {
        let className = "_UINavigation" + "ParallaxTransition"
        let initSelectorName = "initWith" + "CurrentOperation:"

        guard let privateClass = NSClassFromString(className) as? NSObject.Type else {
            return nil
        }

        let initSelector = NSSelectorFromString(initSelectorName)
        guard privateClass.instancesRespond(to: initSelector),
              let method = class_getInstanceMethod(privateClass, initSelector) else {
            return nil
        }

        guard let allocated = (privateClass as AnyObject)
            .perform(NSSelectorFromString("alloc"))?
            .takeUnretainedValue() else {
            return nil
        }

        typealias InitIMP = @convention(c) (AnyObject, Selector, Int) -> Unmanaged<AnyObject>
        let initImp = unsafeBitCast(method_getImplementation(method), to: InitIMP.self)

        let pushOperation = UINavigationController.Operation.push.rawValue
        let animator = initImp(allocated, initSelector, pushOperation).takeRetainedValue()

        return animator as? UIViewControllerAnimatedTransitioning
    }
}
