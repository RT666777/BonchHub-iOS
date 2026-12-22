import UIKit

enum GlassStyling {
    static func surfaceEffect() -> UIVisualEffect {
        if #available(iOS 26.0, *) {
            return UIGlassEffect(style: .regular)
        }
        return UIBlurEffect(style: .systemThickMaterial)
    }

    static func containerEffect(spacing: CGFloat) -> UIVisualEffect? {
        guard #available(iOS 26.0, *) else { return nil }
        let effect = UIGlassContainerEffect()
        effect.spacing = spacing
        return effect
    }

    static var needsManualShadow: Bool {
        if #available(iOS 26.0, *) {
            return false
        }
        return true
    }

    static func floatingButtonConfiguration() -> UIButton.Configuration {
        if #available(iOS 26.0, *) {
            return .glass()
        }
        return .plain()
    }

    static func prominentButtonConfiguration() -> UIButton.Configuration {
        if #available(iOS 26.0, *) {
            return .prominentGlass()
        }
        return .filled()
    }

    static func applyLegacyShadow(to view: UIView, radius: CGFloat, opacity: Float, offsetY: CGFloat) {
        guard needsManualShadow else { return }
        view.layer.shadowColor = UIColor.black.cgColor
        view.layer.shadowOpacity = opacity
        view.layer.shadowRadius = radius
        view.layer.shadowOffset = CGSize(width: 0, height: offsetY)
    }
}
