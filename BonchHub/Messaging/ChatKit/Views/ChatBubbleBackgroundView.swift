import UIKit

final class ChatBubbleBackgroundView: UIView {
    private static let shapeInset: CGFloat = 2
    private static let imageOverhang: CGFloat = 1

    private let imageView = UIImageView()

    private var isIncoming = true
    private var bubblePosition: ChatBubblePosition = .single
    private var fillColor: UIColor = ChatPalette.incomingFill

    private struct CacheKey: Hashable {
        let isIncoming: Bool
        let bubblePosition: ChatBubblePosition
        let color: UInt64
    }

    private static var imageCache: [CacheKey: UIImage] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)

        if #available(iOS 17.0, *) {
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
                self.refreshBubbleImage()
            }
        }

        imageView.contentMode = .scaleToFill
        addSubview(imageView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = Self.imageFrame(forBubbleBounds: bounds)
    }

    func configure(isIncoming: Bool, bubblePosition: ChatBubblePosition, fillColor: UIColor) {
        self.isIncoming = isIncoming
        self.bubblePosition = bubblePosition
        self.fillColor = fillColor
        refreshBubbleImage()
    }

    func makeTransitionSnapshotView() -> UIView? {
        guard let image = imageView.image else {
            return snapshotView(afterScreenUpdates: false)
        }

        let snapshotView = UIImageView(image: image)
        snapshotView.contentMode = .scaleToFill
        snapshotView.frame = Self.imageFrame(forBubbleBounds: bounds)
        return snapshotView
    }

    private static func imageFrame(forBubbleBounds bounds: CGRect) -> CGRect {
        bounds.insetBy(dx: -imageOverhang, dy: -imageOverhang)
    }

    private func refreshBubbleImage() {
        imageView.image = Self.bubbleImage(
            isIncoming: isIncoming,
            bubblePosition: bubblePosition,
            fillColor: fillColor,
            traitCollection: traitCollection
        )
    }

    private static func bubbleImage(
        isIncoming: Bool,
        bubblePosition: ChatBubblePosition,
        fillColor: UIColor,
        traitCollection: UITraitCollection
    ) -> UIImage {
        let resolvedFillColor = fillColor.resolvedColor(with: traitCollection)
        let cacheKey = CacheKey(
            isIncoming: isIncoming,
            bubblePosition: bubblePosition,
            color: resolvedFillColor.cacheValue
        )
        if let cached = imageCache[cacheKey] {
            return cached
        }

        let bubbleArguments = teacherChatBubbleArguments(
            incoming: isIncoming,
            bubblePosition: bubblePosition
        )

        let mainDiameter = ChatLayout.mainRadius * 2.0 + 1.0
        let shapeSize = CGSize(width: mainDiameter + ChatLayout.tailWidth, height: mainDiameter)
        let imageSize = CGSize(
            width: shapeSize.width + shapeInset * 2.0,
            height: shapeSize.height + shapeInset * 2.0
        )
        let bottomEllipse = CGRect(x: 24.0, y: 16.0, width: 27.0, height: 17.0)
        let topEllipse = CGRect(x: 33.0, y: 14.0, width: 23.0, height: 21.0)

        let image = UIGraphicsImageRenderer(size: imageSize).image { rendererContext in
            let context = rendererContext.cgContext

            context.setFillColor(resolvedFillColor.cgColor)

            if isIncoming {
                context.translateBy(x: imageSize.width, y: 0.0)
                context.scaleBy(x: -1.0, y: 1.0)
            }
            context.translateBy(x: shapeInset, y: shapeInset)

            let bubbleRect = CGRect(x: 0.0, y: 0.0, width: mainDiameter, height: mainDiameter)
            variableRoundedRectPath(
                in: bubbleRect,
                topLeft: bubbleArguments.topLeftRadius,
                topRight: bubbleArguments.topRightRadius,
                bottomLeft: bubbleArguments.bottomLeftRadius,
                bottomRight: bubbleArguments.bottomRightRadius
            ).fill()

            guard bubbleArguments.drawTail else { return }

            let tailPath = UIBezierPath()
            tailPath.move(to: CGPoint(x: bottomEllipse.minX, y: bottomEllipse.midY))
            tailPath.addQuadCurve(
                to: CGPoint(x: bottomEllipse.midX, y: bottomEllipse.maxY),
                controlPoint: CGPoint(x: bottomEllipse.minX, y: bottomEllipse.maxY)
            )
            tailPath.addQuadCurve(
                to: CGPoint(x: bottomEllipse.maxX, y: bottomEllipse.midY),
                controlPoint: CGPoint(x: bottomEllipse.maxX, y: bottomEllipse.maxY)
            )
            tailPath.fill()

            context.fill(CGRect(
                x: mainDiameter / 2.0,
                y: floor(mainDiameter / 2.0),
                width: mainDiameter / 2.0,
                height: ceil(bottomEllipse.midY) - floor(mainDiameter / 2.0)
            ))

            context.setBlendMode(.clear)
            context.fillEllipse(in: topEllipse)
            context.setBlendMode(.normal)
        }

        let horizontalCap = shapeInset + ChatLayout.mainRadius
        let verticalCap = shapeInset + ChatLayout.mainRadius + 1.0
        let leadingCap = isIncoming ? imageSize.width - horizontalCap - 1.0 : horizontalCap

        let resizable = image.resizableImage(
            withCapInsets: UIEdgeInsets(
                top: verticalCap,
                left: leadingCap,
                bottom: imageSize.height - verticalCap - 1.0,
                right: imageSize.width - leadingCap - 1.0
            ),
            resizingMode: .stretch
        )

        imageCache[cacheKey] = resizable
        return resizable
    }
}

private extension UIColor {
    var cacheValue: UInt64 {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: &alpha)

        let r = UInt64((red * 255.0).rounded())
        let g = UInt64((green * 255.0).rounded())
        let b = UInt64((blue * 255.0).rounded())
        let a = UInt64((alpha * 255.0).rounded())
        return (r << 24) | (g << 16) | (b << 8) | a
    }
}
