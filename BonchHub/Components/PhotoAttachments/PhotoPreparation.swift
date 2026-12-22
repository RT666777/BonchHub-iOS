import ImageIO
import UIKit
import UniformTypeIdentifiers

nonisolated struct PreparedPhoto: Sendable {
    let uploadData: Data
    let displayImage: UIImage
    let pixelWidth: Int
    let pixelHeight: Int
    var video: PreparedVideoAttachment? = nil
}

nonisolated struct PreparedVideoAttachment: Sendable {
    let sourceURL: URL
    let durationMs: Int
    let hasAudio: Bool
}

extension PreparedPhoto {
    nonisolated static func video(from source: URL) async -> PreparedPhoto? {
        guard let preview = await VideoPreparation.preview(of: source),
              let posterData = preview.poster.jpegData(compressionQuality: 0.85) else { return nil }
        return PreparedPhoto(
            uploadData: posterData,
            displayImage: preview.poster,
            pixelWidth: Int(preview.displaySize.width.rounded()),
            pixelHeight: Int(preview.displaySize.height.rounded()),
            video: PreparedVideoAttachment(sourceURL: source, durationMs: preview.durationMs, hasAudio: preview.hasAudio)
        )
    }
}

nonisolated enum PhotoPreparation {
    static let uploadMaxPixelSize = 2560
    static let displayMaxPixelSize = 1280
    static let uploadQuality: CGFloat = 0.85

    enum Failure: LocalizedError {
        case unreadable

        var errorDescription: String? { "Не удалось прочитать фото." }
    }

    static func prepare(fileURL: URL) throws -> PreparedPhoto {
        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil) else {
            throw Failure.unreadable
        }
        return try prepare(source: source)
    }

    static func prepare(data: Data) throws -> PreparedPhoto {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw Failure.unreadable
        }
        return try prepare(source: source)
    }

    static func prepare(cameraImage: UIImage) throws -> PreparedPhoto {
        let size = cameraImage.size
        guard size.width > 0, size.height > 0 else { throw Failure.unreadable }
        let scale = min(1, CGFloat(uploadMaxPixelSize) / max(size.width * cameraImage.scale, size.height * cameraImage.scale))
        let targetSize = CGSize(
            width: floor(size.width * cameraImage.scale * scale),
            height: floor(size.height * cameraImage.scale * scale)
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            cameraImage.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        guard let cgImage = rendered.cgImage else { throw Failure.unreadable }
        return try finish(fullImage: cgImage)
    }

    private static func prepare(source: CGImageSource) throws -> PreparedPhoto {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: uploadMaxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let fullImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw Failure.unreadable
        }
        return try finish(fullImage: fullImage)
    }

    private static func finish(fullImage: CGImage) throws -> PreparedPhoto {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data as CFMutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw Failure.unreadable
        }
        CGImageDestinationAddImage(
            destination,
            fullImage,
            [kCGImageDestinationLossyCompressionQuality: uploadQuality] as CFDictionary
        )
        guard CGImageDestinationFinalize(destination) else { throw Failure.unreadable }

        let uploadData = data as Data
        guard let displaySource = CGImageSourceCreateWithData(uploadData as CFData, nil),
              let displayImage = CGImageSourceCreateThumbnailAtIndex(
                displaySource,
                0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: displayMaxPixelSize,
                    kCGImageSourceShouldCacheImmediately: true
                ] as CFDictionary
              ) else {
            throw Failure.unreadable
        }

        return PreparedPhoto(
            uploadData: uploadData,
            displayImage: UIImage(cgImage: displayImage),
            pixelWidth: fullImage.width,
            pixelHeight: fullImage.height
        )
    }
}
