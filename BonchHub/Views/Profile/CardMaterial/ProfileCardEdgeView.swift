import QuartzCore
import UIKit

final class ProfileCardEdgeView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    static var isAvailable: Bool { ProfileCardRenderer.edge != nil }

    static let margin: CGFloat = 32

    private var metalLayer: CAMetalLayer { layer as! CAMetalLayer }
    private var drawn: [Float] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        backgroundColor = .clear
        ProfileCardRenderer.edge?.configure(metalLayer)
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func invalidate() {
        drawn = []
    }

    func render(
        pose: ProfileCardTilt.Pose,
        card: CGRect,
        anchor: CGPoint,
        light: ProfileCardTilt.Light,
        strength: CGFloat,
        into pass: ProfileCardRenderer.Frame
    ) {
        guard let renderer = ProfileCardRenderer.edge else { return }
        let visible = strength > 0 && pose.isTilted
        if isHidden == visible { isHidden = !visible }
        guard visible else { return }

        let size = bounds.size
        let scale = window?.screen.scale ?? traitCollection.displayScale
        guard size.width > 1, size.height > 1, scale > 0 else { return }

        let zones = UniversityCardView.zones(height: card.height)
        let uniforms = ProfileCardEdgeUniforms.make(
            layer: size,
            scale: scale,
            anchor: anchor,
            card: card.size,
            cornerRadius: UniversityCardView.cornerRadius,
            pose: pose,
            dark: traitCollection.userInterfaceStyle == .dark,
            headerBottom: zones.headerBottom,
            footerTop: zones.footerTop,
            toLight: SIMD3(Double(light.direction.x) * 0.55, Double(light.direction.y) * 0.55, 0.75),
            strength: strength
        )
        guard uniforms != drawn else { return }

        let pixels = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        if metalLayer.drawableSize != pixels {
            metalLayer.drawableSize = pixels
            metalLayer.contentsScale = scale
        }
        guard renderer.draw(uniforms, in: metalLayer, frame: pass) else { return }
        drawn = uniforms
    }
}
