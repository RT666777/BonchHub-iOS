import UIKit

extension CGRect {
    func pixelAlignedToScreen(scale: CGFloat = UIScreen.main.scale) -> CGRect {
        let resolvedScale = max(1.0, scale)
        return CGRect(
            x: (origin.x * resolvedScale).rounded() / resolvedScale,
            y: (origin.y * resolvedScale).rounded() / resolvedScale,
            width: max(1.0 / resolvedScale, (size.width * resolvedScale).rounded() / resolvedScale),
            height: max(1.0 / resolvedScale, (size.height * resolvedScale).rounded() / resolvedScale)
        )
    }
}
