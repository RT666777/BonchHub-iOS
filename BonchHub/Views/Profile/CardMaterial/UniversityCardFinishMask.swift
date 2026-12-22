import Metal
import SwiftUI
import UIKit

struct ProfileCardFinishMaskTextures {
    let color: MTLTexture
    let relief: MTLTexture
    var stickerColor: MTLTexture? = nil
    var stickerRelief: MTLTexture? = nil
    var stickerMaterial: MTLTexture? = nil
}

@MainActor
final class UniversityCardFinishMask {
    private(set) var textures: ProfileCardFinishMaskTextures?
    private(set) var size: CGSize = .zero

    var onChange: () -> Void = {}
    var traits: () -> UITraitCollection? = { nil }

    private var card: AnyView?
    private var stickerPasses: UniversityCardStickerPasses = .noStickers
    private var placeSize: CGSize = .zero
    private var pending: DispatchWorkItem?
    private var rendered: (style: UIUserInterfaceStyle, scale: CGFloat, size: CGSize)?
    private var generation = 0

    private static let delay: TimeInterval = 0.25

    func update(card: AnyView, stickerPasses: UniversityCardStickerPasses = .noStickers) {
        self.card = card
        self.stickerPasses = stickerPasses
        setNeedsRender()
    }

    func update(size: CGSize) {
        guard size != placeSize, size.width > 0, size.height > 0 else { return }
        placeSize = size
        setNeedsRender()
    }

    func traitsDidChange() {
        guard let traits = traits() else { return }
        if rendered?.style != traits.userInterfaceStyle || rendered?.scale != traits.displayScale {
            setNeedsRender()
        }
    }

    private func setNeedsRender() {
        guard ProfileCardRenderer.finish != nil else { return }
        generation += 1
        pending?.cancel()
        if textures == nil, card != nil, placeSize.width > 0, placeSize.height > 0 {
            render(immediately: true)
            return
        }
        let work = DispatchWorkItem { [weak self] in self?.render() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.delay, execute: work)
    }

    private func render(immediately: Bool = false) {
        pending = nil
        guard let card, placeSize.width > 0, placeSize.height > 0 else { return }
        let traits = traits() ?? UITraitCollection.current
        let scale = max(1, traits.displayScale)
        let style = traits.userInterfaceStyle
        let size = placeSize
        guard let color = Self.image(card, mode: .color, style: style, size: size, scale: scale),
              let classes = Self.image(card, mode: .classes, style: style, size: size, scale: scale)
        else { return }
        let stickers = stickerPasses != .noStickers
            ? Self.image(card, mode: .stickers, style: style, size: size, scale: scale)
            : nil
        let material = stickerPasses == .printAndMaterial
            ? Self.image(card, mode: .stickerMaterial, style: style, size: size, scale: scale)
            : nil

        if immediately {
            let baked = ProfileCardFinishMaskBaking.bake(color: color, classes: classes, scale: scale)
            let bakedStickers = stickers.flatMap {
                ProfileCardFinishMaskBaking.bakeStickers($0, height: baked?.elementHeight, material: material, scale: scale)
            }
            guard let baked,
                  let device = ProfileCardRenderer.finish?.device,
                  let textures = Self.textures(from: baked, stickers: bakedStickers, device: device)
            else { return }
            apply(textures, size: size, style: style, scale: scale)
            return
        }

        let generation = generation
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let baked = ProfileCardFinishMaskBaking.bake(color: color, classes: classes, scale: scale)
            let bakedStickers = stickers.flatMap {
                ProfileCardFinishMaskBaking.bakeStickers($0, height: baked?.elementHeight, material: material, scale: scale)
            }
            DispatchQueue.main.async {
                guard let self, self.generation == generation, let baked,
                      let device = ProfileCardRenderer.finish?.device,
                      let textures = Self.textures(from: baked, stickers: bakedStickers, device: device)
                else { return }
                self.apply(textures, size: size, style: style, scale: scale)
            }
        }
    }

    func renderNow() {
        guard ProfileCardRenderer.finish != nil else { return }
        generation += 1
        pending?.cancel()
        render(immediately: true)
    }

    private func apply(_ textures: ProfileCardFinishMaskTextures, size: CGSize, style: UIUserInterfaceStyle, scale: CGFloat) {
        self.textures = textures
        self.size = size
        rendered = (style, scale, size)
        onChange()
    }

    private static func image(
        _ card: AnyView,
        mode: UniversityCardFinishMaskMode,
        style: UIUserInterfaceStyle,
        size: CGSize,
        scale: CGFloat
    ) -> CGImage? {
        let renderer = ImageRenderer(
            content: card
                .environment(\.universityCardFinishMask, mode)
                .environment(\.colorScheme, style == .dark ? .dark : .light)
                .frame(width: size.width, height: size.height)
        )
        renderer.scale = scale
        renderer.isOpaque = false
        return renderer.cgImage
    }

    private static func textures(
        from baked: ProfileCardFinishMaskBaking.Baked,
        stickers: ProfileCardFinishMaskBaking.BakedStickers?,
        device: MTLDevice
    ) -> ProfileCardFinishMaskTextures? {
        guard var textures = textures(from: baked, device: device) else { return nil }
        if let stickers {
            let region = MTLRegionMake2D(0, 0, stickers.width, stickers.height)
            let colorDescriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm, width: stickers.width, height: stickers.height, mipmapped: false
            )
            colorDescriptor.usage = .shaderRead
            let reliefDescriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba16Float, width: stickers.width, height: stickers.height, mipmapped: false
            )
            reliefDescriptor.usage = .shaderRead
            if let color = device.makeTexture(descriptor: colorDescriptor),
               let relief = device.makeTexture(descriptor: reliefDescriptor) {
                stickers.color.withUnsafeBytes {
                    color.replace(region: region, mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: stickers.width * 4)
                }
                stickers.relief.withUnsafeBytes {
                    relief.replace(region: region, mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: stickers.width * 8)
                }
                textures.stickerColor = color
                textures.stickerRelief = relief
            }
            if let material = stickers.material {
                let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: .rgba8Unorm, width: stickers.width, height: stickers.height, mipmapped: false
                )
                descriptor.usage = .shaderRead
                if let texture = device.makeTexture(descriptor: descriptor) {
                    material.withUnsafeBytes {
                        texture.replace(region: region, mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: stickers.width * 4)
                    }
                    textures.stickerMaterial = texture
                }
            }
        }
        return textures
    }

    private static func textures(from baked: ProfileCardFinishMaskBaking.Baked, device: MTLDevice) -> ProfileCardFinishMaskTextures? {
        let region = MTLRegionMake2D(0, 0, baked.width, baked.height)
        let colorDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: baked.width, height: baked.height, mipmapped: false
        )
        colorDescriptor.usage = .shaderRead
        let reliefDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: baked.width, height: baked.height, mipmapped: false
        )
        reliefDescriptor.usage = .shaderRead
        guard let color = device.makeTexture(descriptor: colorDescriptor),
              let relief = device.makeTexture(descriptor: reliefDescriptor) else { return nil }
        baked.color.withUnsafeBytes {
            color.replace(region: region, mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: baked.width * 4)
        }
        baked.relief.withUnsafeBytes {
            relief.replace(region: region, mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: baked.width * 8)
        }
        return ProfileCardFinishMaskTextures(color: color, relief: relief)
    }

}
