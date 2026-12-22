import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

nonisolated struct SpotlightArtwork: @unchecked Sendable {
    let photo: UIImage
    let backdrop: UIImage

    private static let backdropSide: CGFloat = 96

    static func load(from url: URL, screenPixelSize: CGSize) async -> SpotlightArtwork? {
        guard let photo = await ImageCacheService.shared.image(for: url, filling: screenPixelSize) else {
            return nil
        }
        return await Task.detached(priority: .userInitiated) {
            make(from: photo)
        }.value
    }

    static func make(from photo: UIImage) -> SpotlightArtwork {
        SpotlightArtwork(photo: photo, backdrop: blurred(photo) ?? photo)
    }

    private static func blurred(_ photo: UIImage) -> UIImage? {
        guard let source = photo.cgImage else { return nil }
        let scale = backdropSide / CGFloat(max(source.width, source.height))
        let input = CIImage(cgImage: source)
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let extent = input.extent.integral

        let blur = CIFilter.gaussianBlur()
        blur.inputImage = input.clampedToExtent()
        blur.radius = 9
        let color = CIFilter.colorControls()
        color.inputImage = blur.outputImage
        color.saturation = 1.25

        guard let output = color.outputImage?.cropped(to: extent),
              let rendered = CIContext(options: [.useSoftwareRenderer: false])
                  .createCGImage(output, from: extent)
        else { return nil }
        return UIImage(cgImage: rendered)
    }
}
