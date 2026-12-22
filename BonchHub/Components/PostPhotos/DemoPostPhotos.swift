import UIKit

@MainActor
enum DemoPostPhotos {
    static func store(_ jpegData: Data, id: Int) -> PostPhoto? {
        guard let (url, size) = write(jpegData) else { return nil }
        return PostPhoto(
            id: id,
            fullURL: url,
            previewURL: url,
            pixelWidth: Int(size.width),
            pixelHeight: Int(size.height),
            placeholder: nil
        )
    }

    static func write(_ jpegData: Data) -> (URL, CGSize)? {
        guard let image = UIImage(data: jpegData) else { return nil }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("wall-photos-demo", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent("\(UUID().uuidString).jpg")
            try jpegData.write(to: url, options: .atomic)
            ImageCacheService.shared.store(image, for: url)
            return (url, CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale))
        } catch {
            return nil
        }
    }

    static func rendered(id: Int, symbol: String, tint: UIColor, portrait: Bool) -> PostPhoto? {
        let size = portrait ? CGSize(width: 900, height: 1200) : CGSize(width: 1200, height: 900)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let colors = [tint.withAlphaComponent(0.55).cgColor, tint.withAlphaComponent(0.95).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }
            let configuration = UIImage.SymbolConfiguration(pointSize: size.width * 0.28, weight: .regular)
            if let glyph = UIImage(systemName: symbol, withConfiguration: configuration)?
                .withTintColor(.white.withAlphaComponent(0.9), renderingMode: .alwaysOriginal) {
                let origin = CGPoint(x: (size.width - glyph.size.width) / 2, y: (size.height - glyph.size.height) / 2)
                glyph.draw(at: origin)
            }
        }
        guard let data = image.jpegData(compressionQuality: 0.85) else { return nil }
        return store(data, id: id)
    }
}
