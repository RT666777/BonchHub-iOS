import UIKit

enum ChatTextMeasure {
    struct Measurement {
        let height: CGFloat
        let longestLineWidth: CGFloat
        let trailingLineWidth: CGFloat
    }

    static func measure(attributedText: NSAttributedString, maxWidth: CGFloat) -> Measurement {
        let textStorage = NSTextStorage(attributedString: attributedText)
        let layoutManager = NSLayoutManager()
        let textContainer = NSTextContainer(size: CGSize(width: maxWidth, height: .greatestFiniteMagnitude))

        textContainer.lineFragmentPadding = 0
        textContainer.maximumNumberOfLines = 0
        textContainer.lineBreakMode = .byWordWrapping

        layoutManager.addTextContainer(textContainer)
        textStorage.addLayoutManager(layoutManager)

        layoutManager.ensureLayout(for: textContainer)

        let glyphRange = layoutManager.glyphRange(for: textContainer)
        var longestLineWidth: CGFloat = 0
        var trailingLineWidth: CGFloat = 0
        layoutManager.enumerateLineFragments(forGlyphRange: glyphRange) { _, usedRect, _, _, _ in
            let lineWidth = ceil(usedRect.width)
            longestLineWidth = max(longestLineWidth, lineWidth)
            trailingLineWidth = lineWidth
        }

        if layoutManager.extraLineFragmentTextContainer != nil {
            trailingLineWidth = 0
        }

        let usedRect = layoutManager.usedRect(for: textContainer)
        return Measurement(
            height: ceil(usedRect.height),
            longestLineWidth: longestLineWidth,
            trailingLineWidth: trailingLineWidth
        )
    }
}

func variableRoundedRectPath(
    in rect: CGRect,
    topLeft: CGFloat,
    topRight: CGFloat,
    bottomLeft: CGFloat,
    bottomRight: CGFloat
) -> UIBezierPath {
    let path = UIBezierPath()

    path.move(to: CGPoint(x: rect.minX + topLeft, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.maxX - topRight, y: rect.minY))
    path.addArc(
        withCenter: CGPoint(x: rect.maxX - topRight, y: rect.minY + topRight),
        radius: topRight,
        startAngle: -.pi / 2,
        endAngle: 0,
        clockwise: true
    )
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - bottomRight))
    path.addArc(
        withCenter: CGPoint(x: rect.maxX - bottomRight, y: rect.maxY - bottomRight),
        radius: bottomRight,
        startAngle: 0,
        endAngle: .pi / 2,
        clockwise: true
    )
    path.addLine(to: CGPoint(x: rect.minX + bottomLeft, y: rect.maxY))
    path.addArc(
        withCenter: CGPoint(x: rect.minX + bottomLeft, y: rect.maxY - bottomLeft),
        radius: bottomLeft,
        startAngle: .pi / 2,
        endAngle: .pi,
        clockwise: true
    )
    path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + topLeft))
    path.addArc(
        withCenter: CGPoint(x: rect.minX + topLeft, y: rect.minY + topLeft),
        radius: topLeft,
        startAngle: .pi,
        endAngle: -.pi / 2,
        clockwise: true
    )
    path.close()

    return path
}
