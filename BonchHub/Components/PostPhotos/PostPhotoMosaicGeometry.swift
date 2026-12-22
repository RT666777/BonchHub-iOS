import CoreGraphics

nonisolated enum PostPhotoMosaicGeometry {
    static let spacing: CGFloat = 2
    static let cornerRadius: CGFloat = 12

    static let wideAspect: CGFloat = 1.2
    static let stackedPairAspect: CGFloat = 1.5
    static let maxHeightRatio: CGFloat = 1.25

    struct Layout: Equatable {
        let frames: [CGRect]
        let height: CGFloat
    }

    static func layout(aspects rawAspects: [CGFloat], width: CGFloat) -> Layout {
        let aspects = rawAspects.prefix(4).map { $0.isFinite && $0 > 0 ? $0 : 1 }
        guard !aspects.isEmpty, width > 0 else { return Layout(frames: [], height: 0) }
        let s = spacing

        switch aspects.count {
        case 1:
            let height = rounded(width / clamp(aspects[0], 0.8, 16.0 / 9.0))
            return Layout(frames: [CGRect(x: 0, y: 0, width: width, height: height)], height: height)

        case 2:
            if aspects.allSatisfy({ $0 >= wideAspect }), mean(aspects) >= stackedPairAspect {
                let rowHeight = min(
                    rounded(width / clamp(mean(aspects), 1.6, 2.5)),
                    floor((width * maxHeightRatio - s) / 2)
                )
                return Layout(
                    frames: [
                        CGRect(x: 0, y: 0, width: width, height: rowHeight),
                        CGRect(x: 0, y: rowHeight + s, width: width, height: rowHeight)
                    ],
                    height: rowHeight * 2 + s
                )
            }
            let secondWidth = floor((width - s) / 2)
            let firstWidth = width - secondWidth - s
            let height = rounded(secondWidth / clamp(mean(aspects), 0.8, 1))
            return Layout(
                frames: [
                    CGRect(x: 0, y: 0, width: firstWidth, height: height),
                    CGRect(x: firstWidth + s, y: 0, width: secondWidth, height: height)
                ],
                height: height
            )

        case 3:
            if aspects[0] >= wideAspect {
                let topHeight = rounded(width / clamp(aspects[0], 1.5, 2.5))
                let tileWidth = floor((width - s) / 2)
                let bottomHeight = rounded(tileWidth / clamp(mean(Array(aspects[1...])), 1, 4.0 / 3.0))
                let y = topHeight + s
                return Layout(
                    frames: [
                        CGRect(x: 0, y: 0, width: width, height: topHeight),
                        CGRect(x: 0, y: y, width: tileWidth, height: bottomHeight),
                        CGRect(x: tileWidth + s, y: y, width: width - tileWidth - s, height: bottomHeight)
                    ],
                    height: y + bottomHeight
                )
            }
            let leftWidth = rounded((width - s) * 0.6)
            let rightWidth = width - leftWidth - s
            let height = rounded(leftWidth / clamp(aspects[0], 0.75, 1))
            let rightHeight = floor((height - s) / 2)
            let x = leftWidth + s
            return Layout(
                frames: [
                    CGRect(x: 0, y: 0, width: leftWidth, height: height),
                    CGRect(x: x, y: 0, width: rightWidth, height: rightHeight),
                    CGRect(x: x, y: rightHeight + s, width: rightWidth, height: height - rightHeight - s)
                ],
                height: height
            )

        default:
            if aspects[0] >= wideAspect {
                let topHeight = rounded(width / clamp(aspects[0], 1.5, 2.5))
                let tileWidth = floor((width - 2 * s) / 3)
                let y = topHeight + s
                let bottomHeight = rounded(tileWidth)
                return Layout(
                    frames: [
                        CGRect(x: 0, y: 0, width: width, height: topHeight),
                        CGRect(x: 0, y: y, width: tileWidth, height: bottomHeight),
                        CGRect(x: tileWidth + s, y: y, width: tileWidth, height: bottomHeight),
                        CGRect(x: 2 * (tileWidth + s), y: y, width: width - 2 * (tileWidth + s), height: bottomHeight)
                    ],
                    height: y + bottomHeight
                )
            }
            let rightWidth = floor((width - s) / 2)
            let leftWidth = width - rightWidth - s
            let height = rounded(leftWidth / clamp(aspects[0], 0.75, 1))
            let topHeight = rounded((height - s) / 2)
            let bottomY = topHeight + s
            let bottomHeight = height - bottomY
            let x = leftWidth + s
            let halfWidth = floor((rightWidth - s) / 2)
            return Layout(
                frames: [
                    CGRect(x: 0, y: 0, width: leftWidth, height: height),
                    CGRect(x: x, y: 0, width: rightWidth, height: topHeight),
                    CGRect(x: x, y: bottomY, width: halfWidth, height: bottomHeight),
                    CGRect(x: x + halfWidth + s, y: bottomY, width: rightWidth - halfWidth - s, height: bottomHeight)
                ],
                height: height
            )
        }
    }

    static func cornerRadii(for frame: CGRect, in bounds: CGSize) -> (topLeft: CGFloat, topRight: CGFloat, bottomLeft: CGFloat, bottomRight: CGFloat) {
        let epsilon: CGFloat = 0.5
        let left = frame.minX <= epsilon
        let top = frame.minY <= epsilon
        let right = frame.maxX >= bounds.width - epsilon
        let bottom = frame.maxY >= bounds.height - epsilon
        let r = cornerRadius
        return (
            topLeft: left && top ? r : 0,
            topRight: right && top ? r : 0,
            bottomLeft: left && bottom ? r : 0,
            bottomRight: right && bottom ? r : 0
        )
    }

    private static func clamp(_ value: CGFloat, _ lower: CGFloat, _ upper: CGFloat) -> CGFloat {
        min(max(value, lower), upper)
    }

    private static func mean(_ values: [CGFloat]) -> CGFloat {
        values.reduce(0, +) / CGFloat(values.count)
    }

    private static func rounded(_ value: CGFloat) -> CGFloat {
        value.rounded(.down)
    }
}
