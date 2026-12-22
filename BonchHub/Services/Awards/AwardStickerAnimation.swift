import CoreGraphics
import Foundation
import RLottie

nonisolated protocol AwardStickerFrameSource: AnyObject, Sendable {
    var pixelSide: Int { get }
    var frameCount: Int { get }
    var frameRate: Int { get }

    func drawFrame(_ index: Int, into buffer: UnsafeMutableRawPointer) -> Bool
}

nonisolated enum AwardStickerFrame {
    static let maximumPixelSide = 1024

    static let bitmapInfo = CGBitmapInfo(
        rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    )

    static func byteCount(_ pixelSide: Int) -> Int {
        pixelSide * pixelSide * 4
    }

    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    static func image(_ index: Int, from source: AwardStickerFrameSource) -> CGImage? {
        let side = source.pixelSide
        let length = byteCount(side)
        guard let data = CFDataCreateMutable(nil, length) else { return nil }
        CFDataSetLength(data, length)
        guard let bytes = CFDataGetMutableBytePtr(data),
              source.drawFrame(index, into: UnsafeMutableRawPointer(bytes)),
              let provider = CGDataProvider(data: data)
        else { return nil }
        return CGImage(
            width: side,
            height: side,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: side * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}

nonisolated final class AwardStickerAnimation: AwardStickerFrameSource, @unchecked Sendable {
    static let maximumFrameCount = 600

    let pixelSide: Int
    let frameCount: Int
    let frameRate: Int

    private let animation: OpaquePointer
    private let startFrame: Int

    init?(json: Data, pixelSide: Int) {
        guard (1...AwardStickerFrame.maximumPixelSide).contains(pixelSide) else { return nil }
        var string = json
        string.append(0)
        let loaded = string.withUnsafeBytes { bytes in
            bytes.baseAddress.flatMap { base in
                lottie_animation_from_data(base.assumingMemoryBound(to: CChar.self), "", "")
            }
        }
        guard let loaded else { return nil }

        let rate = lottie_animation_get_framerate(loaded)
        let duration = lottie_animation_get_duration(loaded)
        let count = Int((duration * rate).rounded())
        guard rate.isFinite, rate >= 1, rate <= 120,
              (1...Self.maximumFrameCount).contains(count)
        else {
            lottie_animation_destroy(loaded)
            return nil
        }
        animation = loaded
        self.pixelSide = pixelSide
        frameRate = Int(rate.rounded())
        frameCount = count
        startFrame = lottie_animation_get_frame_at_pos(loaded, 0)
    }

    deinit {
        lottie_animation_destroy(animation)
    }

    func drawFrame(_ index: Int, into buffer: UnsafeMutableRawPointer) -> Bool {
        guard (0..<frameCount).contains(index) else { return false }
        lottie_animation_render(
            animation,
            startFrame + index,
            buffer.assumingMemoryBound(to: UInt32.self),
            pixelSide,
            pixelSide,
            pixelSide * 4
        )
        return true
    }
}
