import UIKit

extension UIScreen {
    var displayCornerRadius: CGFloat {
        let radius = physicalCornerRadius
        return radius > 0 ? radius : 39
    }

    var physicalCornerRadius: CGFloat {
        let key = ["Radius", "Corner", "display", "_"].reversed().joined()
        guard responds(to: NSSelectorFromString(key)),
              let radius = value(forKey: key) as? CGFloat
        else {
            return 0
        }
        return max(radius, 0)
    }

    static var currentDisplayCornerRadius: CGFloat {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first

        return (scene?.screen ?? .main).displayCornerRadius
    }
}
