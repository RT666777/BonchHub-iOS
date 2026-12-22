import UIKit

extension UIWindowScene {
    func keyWindowCandidate(preferring previousKeyWindow: UIWindow?) -> UIWindow? {
        let mainWindow = (delegate as? UIWindowSceneDelegate)?.window ?? nil
        return [previousKeyWindow, mainWindow]
            .compactMap { $0 }
            .first { $0.windowScene === self && !$0.isHidden }
    }
}
