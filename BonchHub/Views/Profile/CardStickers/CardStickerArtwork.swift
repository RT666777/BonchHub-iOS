import Accelerate
import Combine
import CoreGraphics
import UIKit

@MainActor
final class CardStickerArtwork: ObservableObject {
    static let shared = CardStickerArtwork()

    nonisolated static let pixelSide = 640
    nonisolated static let borderFraction: CGFloat = 0.032
    nonisolated static let paperColor = (red: 0.975, green: 0.968, blue: 0.948)

    @Published private(set) var images: [String: CGImage] = [:]
    private(set) var shapes: [String: CardStickerShape] = [:]
    private var tasks: [String: Task<Void, Never>] = [:]

    func image(for sticker: AwardSticker) -> CGImage? {
        images[sticker.id]
    }

    func shape(for sticker: AwardSticker) -> CardStickerShape {
        shapes[sticker.id] ?? .square
    }

    func request(_ stickers: [AwardSticker]) {
        for sticker in stickers where images[sticker.id] == nil && tasks[sticker.id] == nil {
            let task = Task { [weak self] in
                let frame = await AwardStickerLibrary.shared.firstFrame(
                    for: sticker,
                    pixelSide: Self.artPixelSide
                )
                let paper = await Self.makePaper(from: frame)
                guard let self else { return }
                self.tasks[sticker.id] = nil
                if let paper {
                    self.shapes[sticker.id] = paper.shape
                    self.images[sticker.id] = paper.image
                }
            }
            tasks[sticker.id] = task
        }
    }

    nonisolated static var artPixelSide: Int {
        let margin = Int((CGFloat(pixelSide) * borderFraction).rounded(.up)) + 4
        return pixelSide - margin * 2
    }

    @concurrent
    nonisolated private static func makePaper(from frame: CGImage?) async -> (image: CGImage, shape: CardStickerShape)? {
        guard let frame else { return nil }
        return paper(around: frame)
    }

    nonisolated static func paper(around art: CGImage) -> (image: CGImage, shape: CardStickerShape)? {
        let side = pixelSide
        let count = side * side
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let inset = CGFloat(side - art.width) / 2
        let artRect = CGRect(x: inset, y: inset, width: CGFloat(art.width), height: CGFloat(art.height))

        var alpha = [UInt8](repeating: 0, count: count)
        let drawn = alpha.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
            ) else { return false }
            context.draw(art, in: artRect)
            return true
        }
        guard drawn else { return nil }

        let border = Float(CGFloat(side) * borderFraction)
        let sigma = border / 1.645
        var solid = [Float](repeating: 0, count: count)
        for index in 0..<count where alpha[index] > 102 {
            solid[index] = 1
        }
        let spread = ProfileCardFinishMaskBaking.blur(solid, width: side, height: side, sigma: sigma)
        let threshold: Float = 0.05
        let slope: Float = 0.103 / sigma
        var mask = [UInt8](repeating: 0, count: count)
        for index in 0..<count {
            let cut = min(1, max(0, (spread[index] - threshold) / slope + 0.5))
            let value = max(cut, Float(alpha[index]) / 255)
            mask[index] = UInt8((value * 255).rounded())
        }

        guard let maskProvider = CGDataProvider(data: Data(mask) as CFData),
              let maskImage = CGImage(
                  width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side,
                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                  provider: maskProvider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
              ),
              let context = CGContext(
                  data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        context.interpolationQuality = .high
        context.clip(to: bounds, mask: maskImage)
        context.setFillColor(red: paperColor.red, green: paperColor.green, blue: paperColor.blue, alpha: 1)
        context.fill(bounds)
        context.draw(art, in: artRect)
        guard let image = context.makeImage() else { return nil }
        return (image, CardStickerShape(mask: mask, side: side))
    }
}

nonisolated struct CardStickerShape: Sendable {
    let points: [SIMD2<Float>]

    static let square = CardStickerShape(points: [
        SIMD2(-0.5, -0.5), SIMD2(0.5, -0.5), SIMD2(0.5, 0.5), SIMD2(-0.5, 0.5),
    ])

    init(points: [SIMD2<Float>]) {
        self.points = points
    }

    init(mask: [UInt8], side: Int) {
        let step = max(1, side / 80)
        func filled(_ x: Int, _ y: Int) -> Bool {
            x >= 0 && y >= 0 && x < side && y < side && mask[y * side + x] > 127
        }
        var points: [SIMD2<Float>] = []
        var y = 0
        while y < side {
            var x = 0
            while x < side {
                if filled(x, y), !filled(x - step, y) || !filled(x + step, y) || !filled(x, y - step) || !filled(x, y + step) {
                    points.append(SIMD2(Float(x) / Float(side) - 0.5, Float(y) / Float(side) - 0.5))
                }
                x += step
            }
            y += step
        }
        self.points = points.isEmpty ? Self.square.points : points
    }

    func extent(rotation: Double) -> (x: Double, y: Double) {
        let c = Float(cos(rotation)), s = Float(sin(rotation))
        var ex: Float = 0, ey: Float = 0
        for p in points {
            ex = max(ex, abs(p.x * c - p.y * s))
            ey = max(ey, abs(p.x * s + p.y * c))
        }
        return (Double(ex), Double(ey))
    }
}

nonisolated enum CardStickerMaterial: Hashable, Sendable {
    case paper
    case vinyl
    case hologram

    init(tier: AwardTier) {
        switch tier {
        case .common: self = .paper
        case .special: self = .vinyl
        case .legendary: self = .hologram
        }
    }

    var maskColor: (red: Double, green: Double) {
        switch self {
        case .paper: (0, 0)
        case .vinyl: (1, 0)
        case .hologram: (0.6, 1)
        }
    }
}

nonisolated struct UniversityCardSticker: Identifiable, Hashable, Sendable {
    let id: Int
    let placement: AwardCardPlacement
    let image: CGImage?
    var material: CardStickerMaterial = .paper
    var isSettling = false

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.placement == rhs.placement && lhs.image === rhs.image
            && lhs.material == rhs.material && lhs.isSettling == rhs.isSettling
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(placement)
    }
}

enum UniversityCardStickerPasses: Equatable {
    case noStickers
    case print
    case printAndMaterial
}

extension Array where Element == UniversityCardSticker {
    nonisolated var finishPasses: UniversityCardStickerPasses {
        let drawn = filter { $0.image != nil }
        guard !drawn.isEmpty else { return .noStickers }
        return drawn.contains { $0.material != .paper || $0.isSettling } ? .printAndMaterial : .print
    }
}

extension CardStickerArtwork {
    func cardStickers(from awards: [UserAward]) -> [UniversityCardSticker] {
        let placed = awards.cardStickers()
        request(placed.map(\.award.sticker))
        return placed.compactMap { award in
            guard let placement = award.cardSticker else { return nil }
            return UniversityCardSticker(
                id: award.id, placement: placement, image: image(for: award.award.sticker),
                material: CardStickerMaterial(tier: award.award.tier)
            )
        }
    }
}
