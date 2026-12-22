import CoreGraphics
import CoreImage
import Foundation

nonisolated enum QRCode {
    struct Matrix {
        let size: Int
        private let modules: [Bool]

        init(size: Int, modules: [Bool]) {
            self.size = size
            self.modules = modules
        }

        func value(x: Int, y: Int) -> Bool {
            guard x >= 0, x < size, y >= 0, y < size else { return false }
            return modules[y * size + x]
        }
    }

    static let correctionLevel = "H"

    static func matrix(for string: String) -> Matrix? {
        let data = string.data(using: .isoLatin1) ?? Data(string.utf8)

        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue(correctionLevel, forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }

        let size = Int(output.extent.width.rounded())
        guard size > 0 else { return nil }

        var bytes = [UInt8](repeating: 0, count: size * size)
        let drawn: Bool = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let base = buffer.baseAddress,
                  let context = CGContext(
                      data: base,
                      width: size,
                      height: size,
                      bitsPerComponent: 8,
                      bytesPerRow: size,
                      space: CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: CGImageAlphaInfo.none.rawValue
                  )
            else { return false }

            CIContext(cgContext: context, options: nil)
                .draw(output, in: CGRect(x: 0, y: 0, width: size, height: size), from: output.extent)
            return true
        }
        guard drawn else { return nil }

        let modules = bytes.map { $0 < 128 }
        return Matrix(size: size, modules: modules)
    }

    static func cutout(matrixSize: Int, side: CGFloat) -> (modules: Int, rect: CGRect) {
        var cutoutSize = Int((CGFloat(matrixSize) * 0.297).rounded())
        if cutoutSize % 2 == 0 { cutoutSize += 1 }
        cutoutSize = min(23, cutoutSize)

        let module = side / CGFloat(matrixSize)
        let cutoutSide = module * CGFloat(cutoutSize - 2)
        let rect = CGRect(
            x: (side - cutoutSide) / 2,
            y: (side - cutoutSide) / 2,
            width: cutoutSide,
            height: cutoutSide
        )
        return (cutoutSize, rect)
    }

    static func image(
        for string: String,
        side: CGFloat,
        scale: CGFloat,
        color: CGColor,
        backgroundColor: CGColor? = nil,
        hasCutout: Bool = false
    ) -> CGImage? {
        guard let matrix = matrix(for: string) else { return nil }
        return image(
            matrix: matrix,
            side: side,
            scale: scale,
            color: color,
            backgroundColor: backgroundColor,
            hasCutout: hasCutout
        )
    }

    static func image(
        matrix: Matrix,
        side: CGFloat,
        scale: CGFloat,
        color: CGColor,
        backgroundColor: CGColor? = nil,
        hasCutout: Bool = false
    ) -> CGImage? {
        let pixelSide = Int((side * scale).rounded())
        guard pixelSide > 0 else { return nil }

        guard let context = CGContext(
            data: nil,
            width: pixelSide,
            height: pixelSide,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }

        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: 0, y: side)
        context.scaleBy(x: 1, y: -1)

        if let backgroundColor {
            context.setFillColor(backgroundColor)
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        }
        context.setFillColor(color)
        context.setStrokeColor(color)

        draw(matrix: matrix, in: context, side: side, scale: scale, hasCutout: hasCutout)

        return context.makeImage()
    }

    private static func draw(matrix: Matrix, in context: CGContext, side: CGFloat, scale: CGFloat, hasCutout: Bool) {
        let size = matrix.size
        let module = ((side / CGFloat(size)) * scale).rounded(.down) / scale
        guard module > 0 else { return }
        let padding = (((side - module * CGFloat(size)) / 2) * scale).rounded() / scale

        let hole: ClosedRange<Int>? = hasCutout
            ? {
                let modules = cutout(matrixSize: size, side: side).modules
                let start = (size - modules) / 2
                return (start + 1)...(start + modules - 2)
            }()
            : nil

        func isFilled(_ x: Int, _ y: Int) -> Bool {
            if let hole, hole.contains(x), hole.contains(y) { return false }
            return matrix.value(x: x, y: y)
        }

        var markerSize = 0
        for i in 1..<size where !matrix.value(x: i, y: 1) {
            markerSize = i - 1
            break
        }

        func isInsideMarker(_ x: Int, _ y: Int) -> Bool {
            guard markerSize > 0 else { return false }
            let near = markerSize + 1
            let far = size - markerSize - 2
            if y < near, x < near || x > far { return true }
            if y > far, x < near { return true }
            return false
        }

        func rect(x: Int, y: Int) -> CGRect {
            CGRect(
                x: padding + CGFloat(x) * module,
                y: padding + CGFloat(y) * module,
                width: module,
                height: module
            )
        }

        let outerRadius = module / 3
        let innerRadius = module / 4

        for y in 0..<size {
            for x in 0..<size where !isInsideMarker(x, y) {
                if isFilled(x, y) {
                    var corners = Corners.all
                    if isFilled(x, y - 1) { corners.remove([.topLeft, .topRight]) }
                    if isFilled(x, y + 1) { corners.remove([.bottomLeft, .bottomRight]) }
                    if isFilled(x - 1, y) { corners.remove([.topLeft, .bottomLeft]) }
                    if isFilled(x + 1, y) { corners.remove([.topRight, .bottomRight]) }

                    context.addPath(
                        roundedPath(in: rect(x: x, y: y), radius: outerRadius, corners: corners)
                    )
                    context.fillPath()
                } else {
                    var corners = Corners()
                    if isFilled(x - 1, y - 1), isFilled(x - 1, y), isFilled(x, y - 1) { corners.insert(.topLeft) }
                    if isFilled(x + 1, y - 1), isFilled(x + 1, y), isFilled(x, y - 1) { corners.insert(.topRight) }
                    if isFilled(x - 1, y + 1), isFilled(x - 1, y), isFilled(x, y + 1) { corners.insert(.bottomLeft) }
                    if isFilled(x + 1, y + 1), isFilled(x + 1, y), isFilled(x, y + 1) { corners.insert(.bottomRight) }
                    guard !corners.isEmpty else { continue }

                    for wedge in concavePaths(in: rect(x: x, y: y), radius: innerRadius, corners: corners) {
                        context.addPath(wedge)
                        context.fillPath()
                    }
                }
            }
        }

        guard markerSize > 1 else { return }

        let markerSide = (CGFloat(markerSize - 1) * module * 1.05 * scale).rounded(.down) / scale
        context.setLineWidth(module)

        func drawMarker(x: CGFloat, y: CGFloat) {
            let frame = CGRect(x: x + module / 2, y: y + module / 2, width: markerSide, height: markerSide)
            context.addPath(roundedPath(in: frame, radius: markerSide / 3.5, corners: .all))
            context.strokePath()

            let dotSide = markerSide - module * 3
            guard dotSide > 0 else { return }
            let dot = CGRect(x: x + module * 2, y: y + module * 2, width: dotSide, height: dotSide)
            context.addPath(roundedPath(in: dot, radius: dotSide / 3.5, corners: .all))
            context.fillPath()
        }

        context.translateBy(x: padding, y: padding)
        drawMarker(x: module, y: module)
        drawMarker(x: CGFloat(size - 2) * module - markerSide, y: module)
        drawMarker(x: module, y: CGFloat(size - 2) * module - markerSide)
        context.translateBy(x: -padding, y: -padding)
    }

    struct Corners: OptionSet {
        let rawValue: Int

        static let topLeft = Corners(rawValue: 1 << 0)
        static let topRight = Corners(rawValue: 1 << 1)
        static let bottomRight = Corners(rawValue: 1 << 2)
        static let bottomLeft = Corners(rawValue: 1 << 3)
        static let all: Corners = [.topLeft, .topRight, .bottomRight, .bottomLeft]
    }

    private static func roundedPath(in rect: CGRect, radius: CGFloat, corners: Corners) -> CGPath {
        let path = CGMutablePath()
        let r = min(radius, min(rect.width, rect.height) / 2)

        func cornerRadius(_ corner: Corners) -> CGFloat {
            corners.contains(corner) ? r : 0
        }

        let topLeft = cornerRadius(.topLeft)
        let topRight = cornerRadius(.topRight)
        let bottomRight = cornerRadius(.bottomRight)
        let bottomLeft = cornerRadius(.bottomLeft)

        path.move(to: CGPoint(x: rect.minX + topLeft, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - topRight, y: rect.minY))
        if topRight > 0 {
            path.addArc(
                center: CGPoint(x: rect.maxX - topRight, y: rect.minY + topRight),
                radius: topRight,
                startAngle: -.pi / 2,
                endAngle: 0,
                clockwise: false
            )
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - bottomRight))
        if bottomRight > 0 {
            path.addArc(
                center: CGPoint(x: rect.maxX - bottomRight, y: rect.maxY - bottomRight),
                radius: bottomRight,
                startAngle: 0,
                endAngle: .pi / 2,
                clockwise: false
            )
        }
        path.addLine(to: CGPoint(x: rect.minX + bottomLeft, y: rect.maxY))
        if bottomLeft > 0 {
            path.addArc(
                center: CGPoint(x: rect.minX + bottomLeft, y: rect.maxY - bottomLeft),
                radius: bottomLeft,
                startAngle: .pi / 2,
                endAngle: .pi,
                clockwise: false
            )
        }
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + topLeft))
        if topLeft > 0 {
            path.addArc(
                center: CGPoint(x: rect.minX + topLeft, y: rect.minY + topLeft),
                radius: topLeft,
                startAngle: .pi,
                endAngle: .pi * 1.5,
                clockwise: false
            )
        }
        path.closeSubpath()
        return path
    }

    private static func concavePaths(in rect: CGRect, radius: CGFloat, corners: Corners) -> [CGPath] {
        let r = min(radius, min(rect.width, rect.height) / 2)
        guard r > 0 else { return [] }

        func wedge(corner: CGPoint, center: CGPoint, startAngle: CGFloat) -> CGPath {
            let path = CGMutablePath()
            path.move(to: corner)
            path.addArc(
                center: center,
                radius: r,
                startAngle: startAngle,
                endAngle: startAngle + .pi / 2,
                clockwise: false
            )
            path.closeSubpath()
            return path
        }

        var paths: [CGPath] = []
        if corners.contains(.topLeft) {
            paths.append(wedge(
                corner: CGPoint(x: rect.minX, y: rect.minY),
                center: CGPoint(x: rect.minX + r, y: rect.minY + r),
                startAngle: .pi
            ))
        }
        if corners.contains(.topRight) {
            paths.append(wedge(
                corner: CGPoint(x: rect.maxX, y: rect.minY),
                center: CGPoint(x: rect.maxX - r, y: rect.minY + r),
                startAngle: -.pi / 2
            ))
        }
        if corners.contains(.bottomRight) {
            paths.append(wedge(
                corner: CGPoint(x: rect.maxX, y: rect.maxY),
                center: CGPoint(x: rect.maxX - r, y: rect.maxY - r),
                startAngle: 0
            ))
        }
        if corners.contains(.bottomLeft) {
            paths.append(wedge(
                corner: CGPoint(x: rect.minX, y: rect.maxY),
                center: CGPoint(x: rect.minX + r, y: rect.maxY - r),
                startAngle: .pi / 2
            ))
        }
        return paths
    }
}
