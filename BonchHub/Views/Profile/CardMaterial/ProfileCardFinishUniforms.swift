import CoreGraphics
import Metal

enum ProfileCardFinishUniforms {
    enum Slot: Int, CaseIterable {
        case sizeX, sizeY, scale, strength, dark
        case header, footer, corner
        case photoX, photoY, photoW, photoH, photoR
        case highlightGain, filmGain, brushGain, grainGain, rimGain, shadeGain, foilGain, reliefGain, wearGain
        case hasMask, maskX, maskY, maskW, maskH
        case eyeX, eyeY, eyeZ, upX, upY, upZ, dirX, dirY, vivid, seed
        case maskMix, hasPrevious, previousX, previousY, previousW, previousH
        case hasStickers, previousHasStickers
        case drapeHeight
        case hasStickerMaterial, previousHasStickerMaterial
        case glossGain, hologramGain
        case stickerSettleX, stickerSettleY, stickerSettleRadius
        case stickerSettleLight
        case lamps
    }

    enum TextureSlot: Int, CaseIterable {
        case maskColor, maskRelief, previousColor, previousRelief
        case stickerColor, stickerRelief, previousStickerColor, previousStickerRelief
        case stickerMaterial, previousStickerMaterial
        case staticsSurface, staticsWear
    }

    enum Statics {
        static let surfaceFormat: MTLPixelFormat = .rgba16Float
        static let wearFormat: MTLPixelFormat = .rgba8Unorm

        static let slots: [Slot] = [
            .sizeX, .sizeY, .scale, .header, .footer, .corner,
            .photoX, .photoY, .photoW, .photoH, .photoR, .seed,
        ]

        static func key(_ uniforms: [Float], width: Int, height: Int) -> String {
            var key = "\(width)x\(height)"
            for slot in slots { key += ":\(uniforms[slot.rawValue].bitPattern)" }
            return key
        }
    }

    static let lampStride = 5
    static var count: Int { Slot.lamps.rawValue + ProfileCardTilt.lampCount * lampStride }

    struct Layout {
        var size: CGSize
        var scale: CGFloat
        var dark: Bool
        var headerBottom: CGFloat
        var footerTop: CGFloat
        var corner: CGFloat
        var photo: CGRect
        var photoCorner: CGFloat
        var mask: CGRect?
        var previousMask: CGRect?
        var hasStickers = false
        var previousHasStickers = false
        var hasStickerMaterial = false
        var previousHasStickerMaterial = false
        var stickerSettle: (origin: CGPoint, radius: CGFloat, light: CGFloat)?
    }

    static func seed(for identity: String?) -> Float {
        guard let identity, !identity.isEmpty else { return 0 }
        var hash: UInt32 = 2_166_136_261
        for byte in identity.utf8 {
            hash = (hash ^ UInt32(byte)) &* 16_777_619
        }
        return Float(hash % 1009) / 1009 + 0.0005
    }

    static func make(
        layout: Layout,
        light: ProfileCardTilt.Light,
        strength: CGFloat,
        tuning: ProfileCardFinishTuning,
        seed: Float = 0,
        maskMix: CGFloat = 1
    ) -> [Float] {
        var u = [Float](repeating: 0, count: count)
        func set(_ slot: Slot, _ value: some BinaryFloatingPoint) { u[slot.rawValue] = Float(value) }

        set(.sizeX, layout.size.width)
        set(.sizeY, layout.size.height)
        set(.scale, layout.scale)
        set(.strength, strength)
        set(.dark, layout.dark ? 1.0 : 0.0)
        set(.header, layout.headerBottom)
        set(.footer, layout.size.height - layout.footerTop)
        set(.corner, layout.corner)
        set(.photoX, layout.photo.minX)
        set(.photoY, layout.photo.minY)
        set(.photoW, layout.photo.width)
        set(.photoH, layout.photo.height)
        set(.photoR, layout.photoCorner)

        set(.highlightGain, tuning.highlight)
        set(.filmGain, tuning.film)
        set(.brushGain, tuning.brush)
        set(.grainGain, tuning.grain)
        set(.wearGain, tuning.wear)
        set(.rimGain, tuning.rim)
        set(.shadeGain, tuning.shade)
        set(.foilGain, tuning.foil)
        set(.reliefGain, tuning.relief)
        set(.drapeHeight, tuning.drape)
        set(.glossGain, tuning.gloss)
        set(.hologramGain, tuning.hologram)

        set(.eyeX, light.eye.x)
        set(.eyeY, light.eye.y)
        set(.eyeZ, light.eye.z)
        set(.upX, light.up.x)
        set(.upY, light.up.y)
        set(.upZ, light.up.z)
        set(.dirX, light.direction.x)
        set(.dirY, light.direction.y)
        set(.vivid, light.vivid)
        set(.seed, seed)
        for (index, lamp) in ProfileCardTilt.room.enumerated() where index < light.lamps.count {
            let base = Slot.lamps.rawValue + index * lampStride
            let direction = light.lamps[index]
            u[base] = direction.x
            u[base + 1] = direction.y
            u[base + 2] = direction.z
            u[base + 3] = Float(lamp.size * .pi / 180)
            u[base + 4] = Float(lamp.power)
        }

        if let mask = layout.mask {
            set(.hasMask, 1.0)
            set(.maskX, mask.minX)
            set(.maskY, mask.minY)
            set(.maskW, mask.width)
            set(.maskH, mask.height)
            set(.maskMix, min(1, max(0, maskMix)))
        } else {
            set(.maskW, 1.0)
            set(.maskH, 1.0)
        }
        set(.hasStickers, layout.mask != nil && layout.hasStickers ? 1.0 : 0.0)
        set(.previousHasStickers, layout.previousMask != nil && layout.previousHasStickers ? 1.0 : 0.0)
        let settle = layout.stickerSettle
        set(.stickerSettleX, settle?.origin.x ?? 0)
        set(.stickerSettleY, settle?.origin.y ?? 0)
        set(.stickerSettleRadius, settle.map { min($0.radius, 1e6) } ?? 1e6)
        set(.stickerSettleLight, settle.map { min(1, max(0, $0.light)) } ?? 1)
        set(.hasStickerMaterial, layout.mask != nil && layout.hasStickers && layout.hasStickerMaterial ? 1.0 : 0.0)
        set(.previousHasStickerMaterial,
            layout.previousMask != nil && layout.previousHasStickers && layout.previousHasStickerMaterial ? 1.0 : 0.0)
        if let previous = layout.previousMask {
            set(.hasPrevious, 1.0)
            set(.previousX, previous.minX)
            set(.previousY, previous.minY)
            set(.previousW, previous.width)
            set(.previousH, previous.height)
        } else {
            set(.previousW, 1.0)
            set(.previousH, 1.0)
        }
        return u
    }
}
