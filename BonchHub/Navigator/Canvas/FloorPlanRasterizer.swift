import CoreGraphics
import CoreText

nonisolated struct ResolvedFloorPlan: @unchecked Sendable {
    struct Shape {
        let path: CGPath
        let boundingBox: CGRect
        let fill: CGColor?
        let stroke: CGColor?
        let strokeWidth: CGFloat
        let usesEvenOddFill: Bool
    }

    struct Room {
        let boundingBox: CGRect
        let label: PlaceLabel?
        let logo: Logo?
    }

    struct Logo {
        let image: CGImage
        let center: MapPoint
        let height: CGFloat
    }

    let floor: Floor
    let labelColor: CGColor
    let labelAngles: Set<Int>
    let shapes: [Shape]
    let rooms: [Room]
}

nonisolated struct FloorPlanFrame: @unchecked Sendable {
    let image: CGImage
    let mapRect: CGRect
    let cameraScale: CGFloat
    let floor: Floor
    let labelOrientation: PlanLabelOrientation
}

nonisolated enum FloorPlanRasterizer {
    static let maximumPixels = 16_000_000

    static func render(
        _ plan: ResolvedFloorPlan,
        mapRect: CGRect,
        pixelScale: CGFloat,
        cameraScale: CGFloat,
        drawsLabels: Bool = true,
        labelOrientation: PlanLabelOrientation = .upright
    ) -> FloorPlanFrame? {
        let width = Int((mapRect.width * pixelScale).rounded())
        let height = Int((mapRect.height * pixelScale).rounded())
        guard width > 0, height > 0, width * height <= maximumPixels else { return nil }

        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }

        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)

        context.scaleBy(x: pixelScale, y: pixelScale)
        context.translateBy(x: -mapRect.minX, y: -mapRect.minY)

        for shape in plan.shapes {
            guard shape.boundingBox.intersects(mapRect) else { continue }

            if let fill = shape.fill {
                context.addPath(shape.path)
                context.setFillColor(fill)
                context.fillPath(using: shape.usesEvenOddFill ? .evenOdd : .winding)
            }
            if let stroke = shape.stroke, shape.strokeWidth > 0 {
                context.addPath(shape.path)
                context.setStrokeColor(stroke)
                context.setLineWidth(shape.strokeWidth)
                context.setLineJoin(.round)
                context.strokePath()
            }
        }

        if drawsLabels {
            for room in plan.rooms where room.boundingBox.isNull || room.boundingBox.intersects(mapRect) {
                drawLabel(of: room, color: plan.labelColor, orientation: labelOrientation, in: context)
            }
        }

        guard let image = context.makeImage() else { return nil }
        return FloorPlanFrame(
            image: image,
            mapRect: mapRect,
            cameraScale: cameraScale,
            floor: plan.floor,
            labelOrientation: drawsLabels ? labelOrientation : .upright
        )
    }

    private static func drawLabel(
        of room: ResolvedFloorPlan.Room,
        color: CGColor,
        orientation: PlanLabelOrientation,
        in context: CGContext
    ) {
        if let logo = room.logo {
            drawLogo(logo, in: context, room: room, flipped: orientation.flipsHorizontal)
            return
        }
        guard let label = room.label else { return }

        context.saveGState()
        context.translateBy(x: label.point.x, y: label.point.y)
        if label.angle != 0 { context.rotate(by: label.angle) }
        if orientation.flips(labelAngle: label.angle) {
            context.rotate(by: .pi)
        }
        draw(numberLine(label.text, size: label.size, color: color), centeredAt: .zero, in: context)
        context.restoreGState()
    }

    private static func drawLogo(
        _ logo: ResolvedFloorPlan.Logo,
        in context: CGContext,
        room: ResolvedFloorPlan.Room,
        flipped: Bool
    ) {
        let image = logo.image
        var height = logo.height
        var width = height * CGFloat(image.width) / CGFloat(max(image.height, 1))
        let maxWidth = room.boundingBox.isNull ? width : room.boundingBox.width * 0.86
        let maxHeight = room.boundingBox.isNull ? height : room.boundingBox.height * 0.8
        let fit = min(1, maxWidth / max(width, 1), maxHeight / max(height, 1))
        width *= fit
        height *= fit

        let rect = CGRect(x: logo.center.x - width / 2, y: logo.center.y - height / 2, width: width, height: height)
        context.saveGState()
        if flipped {
            context.translateBy(x: logo.center.x, y: logo.center.y)
            context.rotate(by: .pi)
            context.translateBy(x: -logo.center.x, y: -logo.center.y)
        }
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    private static func numberLine(_ text: String, size: CGFloat, color: CGColor) -> CTLine {
        var attributes: [CFString: Any] = [kCTForegroundColorAttributeName: color]
        if let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil) {
            attributes[kCTFontAttributeName] = font
        }
        return CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary))
    }

    private static func draw(_ line: CTLine, centeredAt point: CGPoint, in context: CGContext) {
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: point.x - width / 2, y: point.y + (ascent - descent) / 2)
        CTLineDraw(line, context)
    }

    private static let colorSpace = CGColorSpaceCreateDeviceRGB()
}
