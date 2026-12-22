import CoreGraphics

enum PolylineTrimmer {
    static func trimmed(_ points: [CGPoint], fraction: CGFloat) -> [CGPoint] {
        guard points.count > 1 else { return points }

        let clamped = min(max(fraction, 0), 1)
        guard clamped > 0 else { return [points[0]] }
        guard clamped < 1 else { return points }

        let lengths = zip(points, points.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
        let total = lengths.reduce(0, +)
        guard total > 0 else { return [points[0]] }

        var remaining = total * clamped
        var result = [points[0]]

        for (index, length) in lengths.enumerated() {
            if remaining >= length {
                result.append(points[index + 1])
                remaining -= length
                continue
            }
            let ratio = length > 0 ? remaining / length : 0
            let start = points[index]
            let end = points[index + 1]
            result.append(
                CGPoint(
                    x: start.x + (end.x - start.x) * ratio,
                    y: start.y + (end.y - start.y) * ratio
                )
            )
            break
        }

        return result
    }

    static func length(of points: [CGPoint]) -> CGFloat {
        zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }
}
