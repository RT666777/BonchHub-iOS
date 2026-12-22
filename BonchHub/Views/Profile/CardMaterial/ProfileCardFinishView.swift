import Metal
import QuartzCore
import UIKit

final class ProfileCardFinishView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    static var isAvailable: Bool { ProfileCardRenderer.finish != nil }

    private typealias Slot = ProfileCardFinishUniforms.TextureSlot

    var onNeedsRender: () -> Void = {}

    private var metalLayer: CAMetalLayer { layer as! CAMetalLayer }
    private var drawn: [Float] = []
    private var elementMask: (textures: ProfileCardFinishMaskTextures, size: CGSize)?
    private var maskVersion: Float = 0
    private var previousMask: (textures: ProfileCardFinishMaskTextures, size: CGSize)?
    private var textureSlots = [MTLTexture?](repeating: nil, count: Slot.allCases.count)
    private var statics: ProfileCardRenderer.Statics?
    private var maskMix: CGFloat = 1
    private var shownSince: CFTimeInterval?
    private var maskFade: (start: CFTimeInterval, link: CADisplayLink)?
    private static let maskFadeDuration: CFTimeInterval = 0.45
    var seed: Float = 0

    private var settle: (origin: CGPoint, reach: CGFloat, start: CFTimeInterval?, link: CADisplayLink?)?
    private static let settleDuration: CFTimeInterval = 0.35

    func setMask(_ textures: ProfileCardFinishMaskTextures?, size: CGSize, fades: Bool = true) {
        guard textures?.color !== elementMask?.textures.color || size != elementMask?.size else { return }
        let isSeen = window != nil && shownSince.map { CACurrentMediaTime() - $0 > 0.1 } == true
        let fadesIn = fades && textures != nil && isSeen && !UIAccessibility.isReduceMotionEnabled
        if fadesIn {
            if maskFade == nil || maskMix >= 0.5 { previousMask = elementMask }
            elementMask = textures.map { ($0, size) }
            startMaskFade()
        } else {
            stopMaskFade()
            elementMask = textures.map { ($0, size) }
        }
        maskVersion += 1
        updateMaskSlots()
        if let current = settle, current.start == nil, textures?.stickerMaterial != nil {
            startSettle()
        }
    }

    private func updateMaskSlots() {
        let current = elementMask?.textures
        let previous = current == nil ? nil : previousMask?.textures
        textureSlots[Slot.maskColor.rawValue] = current?.color
        textureSlots[Slot.maskRelief.rawValue] = current?.relief
        textureSlots[Slot.stickerColor.rawValue] = current?.stickerColor
        textureSlots[Slot.stickerRelief.rawValue] = current?.stickerRelief
        textureSlots[Slot.stickerMaterial.rawValue] = current?.stickerMaterial
        textureSlots[Slot.previousColor.rawValue] = previous?.color
        textureSlots[Slot.previousRelief.rawValue] = previous?.relief
        textureSlots[Slot.previousStickerColor.rawValue] = previous?.stickerColor
        textureSlots[Slot.previousStickerRelief.rawValue] = previous?.stickerRelief
        textureSlots[Slot.previousStickerMaterial.rawValue] = previous?.stickerMaterial
    }

    func settleSticker(at origin: CGPoint, reach: CGFloat) {
        settle?.link?.invalidate()
        guard !UIAccessibility.isReduceMotionEnabled else {
            settle = nil
            return
        }
        settle = (origin, reach, nil, nil)
    }

    private func startSettle() {
        guard let current = settle else { return }
        current.link?.invalidate()
        let link = CADisplayLink(target: WeakTarget(self), selector: #selector(WeakTarget.settleTick))
        link.add(to: .main, forMode: .common)
        settle = (current.origin, current.reach, CACurrentMediaTime(), link)
    }

    fileprivate func settleTick(_ link: CADisplayLink) {
        guard let current = settle, let start = current.start else { return }
        if link.targetTimestamp - start >= Self.settleDuration {
            link.invalidate()
            settle = nil
        }
        onNeedsRender()
    }

    private func settleState(at time: CFTimeInterval) -> (radius: CGFloat, light: CGFloat)? {
        guard let current = settle else { return nil }
        guard let start = current.start else { return (0, 0) }
        let t = min(1, max(0, (time - start) / Self.settleDuration))
        let eased = 1 - pow(1 - t, 2.2)
        let light = t * t * (3 - 2 * t)
        return (current.reach * CGFloat(eased), CGFloat(light))
    }

    private func startMaskFade() {
        maskFade?.link.invalidate()
        maskMix = 0
        let link = CADisplayLink(target: WeakTarget(self), selector: #selector(WeakTarget.maskFadeTick))
        link.add(to: .main, forMode: .common)
        maskFade = (CACurrentMediaTime(), link)
    }

    private func stopMaskFade() {
        maskFade?.link.invalidate()
        maskFade = nil
        maskMix = 1
        previousMask = nil
        updateMaskSlots()
    }

    fileprivate func maskFadeTick(_ link: CADisplayLink) {
        guard let fade = maskFade else { return }
        let t = min(1, (link.targetTimestamp - fade.start) / Self.maskFadeDuration)
        maskMix = CGFloat(t * t * (3 - 2 * t))
        if t >= 1 { stopMaskFade() }
        onNeedsRender()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window == nil else { return }
        shownSince = nil
        settle?.link?.invalidate()
        settle = nil
        if maskFade != nil {
            stopMaskFade()
            drawn = []
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true

        let layer = metalLayer
        ProfileCardRenderer.finish?.configure(layer)
        layer.cornerRadius = UniversityCardView.cornerRadius
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
        backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func render(light: ProfileCardTilt.Light, strength: CGFloat, tuning: ProfileCardFinishTuning, into pass: ProfileCardRenderer.Frame) {
        guard let renderer = ProfileCardRenderer.finish else { return }
        let size = bounds.size
        let scale = window?.screen.scale ?? traitCollection.displayScale
        guard size.width > 1, size.height > 1, scale > 0, strength > 0 else { return }

        let zones = UniversityCardView.zones(height: size.height)
        let layout = ProfileCardFinishUniforms.Layout(
            size: size,
            scale: scale,
            dark: traitCollection.userInterfaceStyle == .dark,
            headerBottom: zones.headerBottom,
            footerTop: zones.footerTop,
            corner: UniversityCardView.cornerRadius,
            photo: zones.photo,
            photoCorner: UniversityCardView.photoCornerRadius,
            mask: elementMask.map { CGRect(origin: frame.origin, size: $0.size) },
            previousMask: previousMask.map { CGRect(origin: frame.origin, size: $0.size) },
            hasStickers: elementMask?.textures.stickerColor != nil,
            previousHasStickers: previousMask?.textures.stickerColor != nil,
            hasStickerMaterial: elementMask?.textures.stickerMaterial != nil,
            previousHasStickerMaterial: previousMask?.textures.stickerMaterial != nil,
            stickerSettle: settle.flatMap { current in
                settleState(at: current.link?.targetTimestamp ?? CACurrentMediaTime()).map {
                    (current.origin, $0.radius, $0.light)
                }
            }
        )
        var uniforms = ProfileCardFinishUniforms.make(layout: layout, light: light, strength: strength, tuning: tuning, seed: seed, maskMix: maskMix)
        uniforms.append(maskVersion)
        guard uniforms != drawn else { return }

        let pixels = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        if metalLayer.drawableSize != pixels {
            metalLayer.drawableSize = pixels
            metalLayer.contentsScale = scale
        }
        guard let statics = renderer.statics(width: Int(pixels.width), height: Int(pixels.height), uniforms: uniforms, frame: pass)
        else { return }
        if statics !== self.statics {
            self.statics = statics
            textureSlots[Slot.staticsSurface.rawValue] = statics.surface
            textureSlots[Slot.staticsWear.rawValue] = statics.wear
        }
        guard renderer.draw(uniforms, textures: textureSlots, in: metalLayer, frame: pass) else { return }
        drawn = uniforms
        if shownSince == nil, window != nil { shownSince = CACurrentMediaTime() }
    }

    func invalidate() {
        drawn = []
    }
}

private extension ProfileCardFinishView {
    final class WeakTarget: NSObject {
        weak var owner: ProfileCardFinishView?
        init(_ owner: ProfileCardFinishView) { self.owner = owner }

        @objc func maskFadeTick(_ link: CADisplayLink) {
            guard let owner else { return link.invalidate() }
            owner.maskFadeTick(link)
        }

        @objc func settleTick(_ link: CADisplayLink) {
            guard let owner else { return link.invalidate() }
            owner.settleTick(link)
        }
    }
}
