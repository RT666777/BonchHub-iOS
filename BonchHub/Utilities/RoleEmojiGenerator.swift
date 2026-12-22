import UIKit

enum RoleEmojiGenerator {
    
    static let maxTextLength = 10
    
    private static let canvasSize: CGFloat = 256
    
    private static let badgeWidth: CGFloat = 236
    private static let badgeHeight: CGFloat = 128
    
    private static let cornerRadius: CGFloat = 24
    
    private static let paddingH: CGFloat = 16
    private static let paddingV: CGFloat = 12
    
    static func generate(text: String) -> UIImage? {
        let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxTextLength))
        guard !trimmed.isEmpty else { return nil }
        
        let size = CGSize(width: canvasSize, height: canvasSize)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        
        return renderer.image { context in
            let badgeRect = CGRect(
                x: (canvasSize - badgeWidth) / 2,
                y: (canvasSize - badgeHeight) / 2,
                width: badgeWidth,
                height: badgeHeight
            )
            let path = UIBezierPath(roundedRect: badgeRect, cornerRadius: cornerRadius)
            UIColor.systemBlue.setFill()
            path.fill()
            
            let maxTextWidth = badgeWidth - paddingH * 2
            let maxTextHeight = badgeHeight - paddingV * 2
            
            let fontSize = bestFontSize(
                for: trimmed,
                maxWidth: maxTextWidth,
                maxHeight: maxTextHeight
            )
            
            let font = UIFont.systemFont(ofSize: fontSize, weight: .bold)
            
            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.alignment = .center
            paragraphStyle.lineBreakMode = .byClipping
            
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: UIColor.white,
                .paragraphStyle: paragraphStyle
            ]
            
            let textSize = (trimmed as NSString).boundingRect(
                with: CGSize(width: maxTextWidth, height: maxTextHeight),
                options: [.usesLineFragmentOrigin],
                attributes: attributes,
                context: nil
            ).size
            
            let textRect = CGRect(
                x: (canvasSize - textSize.width) / 2,
                y: (canvasSize - textSize.height) / 2,
                width: textSize.width,
                height: textSize.height
            )
            
            (trimmed as NSString).draw(in: textRect, withAttributes: attributes)
        }
    }
    
    static func generatePNGData(text: String) -> Data? {
        generate(text: text)?.pngData()
    }

    private static func bestFontSize(
        for text: String,
        maxWidth: CGFloat,
        maxHeight: CGFloat
    ) -> CGFloat {
        var lo: CGFloat = 10
        var hi: CGFloat = 200
        var best: CGFloat = lo
        
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            let font = UIFont.systemFont(ofSize: mid, weight: .bold)
            let attrs: [NSAttributedString.Key: Any] = [.font: font]
            let size = (text as NSString).boundingRect(
                with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin],
                attributes: attrs,
                context: nil
            ).size
            
            if size.width <= maxWidth && size.height <= maxHeight {
                best = mid
                lo = mid
            } else {
                hi = mid
            }
        }
        
        return best
    }
}
