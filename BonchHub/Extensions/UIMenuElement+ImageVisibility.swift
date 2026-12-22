import UIKit

extension UIMenuElement {
    @discardableResult
    func keepingVisibleImage() -> Self {
        guard #available(iOS 27.0, *) else { return self }

        #if compiler(>=6.4)
        preferredImageVisibility = .visible
        #else
        if responds(to: Self.setPreferredImageVisibility) {
            setValue(NSNumber(value: 1), forKey: Self.preferredImageVisibilityKey)
        }
        #endif
        return self
    }

    #if compiler(<6.4)
    private static let setPreferredImageVisibility = Selector(("setPreferredImageVisibility:"))
    private static let preferredImageVisibilityKey = "preferredImageVisibility"
    #endif
}
