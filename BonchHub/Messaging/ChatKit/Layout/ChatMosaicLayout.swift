import UIKit

struct ChatMosaicItemPosition: OptionSet, Hashable {
    let rawValue: Int

    static let top = ChatMosaicItemPosition(rawValue: 1 << 0)
    static let bottom = ChatMosaicItemPosition(rawValue: 1 << 1)
    static let left = ChatMosaicItemPosition(rawValue: 1 << 2)
    static let right = ChatMosaicItemPosition(rawValue: 1 << 3)
}

enum ChatMosaicLayout {
    struct Item: Equatable {
        let frame: CGRect
        let position: ChatMosaicItemPosition
    }

    struct Result: Equatable {
        let items: [Item]
        let size: CGSize
    }

    static let spacing: CGFloat = 1

    private struct ItemInfo {
        let aspectRatio: CGFloat
        var frame: CGRect = .zero
        var position: ChatMosaicItemPosition = []
    }

    private struct Attempt {
        let lineCounts: [Int]
        let heights: [CGFloat]
    }

    static func layout(maxSize: CGSize, itemSizes: [CGSize], spacing: CGFloat = spacing) -> Result {
        var proportions = ""
        var averageAspectRatio: CGFloat = 1
        var forceCalc = false

        var infos = itemSizes.map { size -> ItemInfo in
            let aspectRatio = size.height == 0 ? 1 : size.width / size.height
            if aspectRatio > 1.2 {
                proportions += "w"
            } else if aspectRatio < 0.8 {
                proportions += "n"
            } else {
                proportions += "q"
            }
            if aspectRatio > 2 {
                forceCalc = true
            }
            averageAspectRatio += aspectRatio
            return ItemInfo(aspectRatio: aspectRatio)
        }

        let minWidth: CGFloat = 68
        let minHeight: CGFloat = 81
        let maxAspectRatio = maxSize.width / maxSize.height
        if !infos.isEmpty {
            averageAspectRatio /= CGFloat(infos.count)
        }

        if !forceCalc {
            if infos.count == 2 {
                if proportions == "ww", averageAspectRatio > 1.4 * maxAspectRatio, infos[1].aspectRatio - infos[0].aspectRatio < 0.2 {
                    let width = maxSize.width
                    let height = floor(min(width / infos[0].aspectRatio, min(width / infos[1].aspectRatio, (maxSize.height - spacing) / 2)))
                    infos[0].frame = CGRect(x: 0, y: 0, width: width, height: height)
                    infos[0].position = [.top, .left, .right]
                    infos[1].frame = CGRect(x: 0, y: height + spacing, width: width, height: height)
                    infos[1].position = [.bottom, .left, .right]
                } else if proportions == "ww" || proportions == "qq" {
                    let width = (maxSize.width - spacing) / 2
                    let height = floor(min(width / infos[0].aspectRatio, min(width / infos[1].aspectRatio, maxSize.height)))
                    infos[0].frame = CGRect(x: 0, y: 0, width: width, height: height)
                    infos[0].position = [.top, .left, .bottom]
                    infos[1].frame = CGRect(x: width + spacing, y: 0, width: width, height: height)
                    infos[1].position = [.top, .right, .bottom]
                } else {
                    let secondWidth = floor(min(0.5 * (maxSize.width - spacing), round((maxSize.width - spacing) / infos[0].aspectRatio / (1 / infos[0].aspectRatio + 1 / infos[1].aspectRatio))))
                    let firstWidth = maxSize.width - secondWidth - spacing
                    let height = floor(min(maxSize.height, round(min(firstWidth / infos[0].aspectRatio, secondWidth / infos[1].aspectRatio))))
                    infos[0].frame = CGRect(x: 0, y: 0, width: firstWidth, height: height)
                    infos[0].position = [.top, .left, .bottom]
                    infos[1].frame = CGRect(x: firstWidth + spacing, y: 0, width: secondWidth, height: height)
                    infos[1].position = [.top, .right, .bottom]
                }
            } else if infos.count == 3 {
                if proportions.hasPrefix("n") {
                    let firstHeight = maxSize.height
                    let thirdHeight = min((maxSize.height - spacing) * 0.5, round(infos[1].aspectRatio * (maxSize.width - spacing) / (infos[2].aspectRatio + infos[1].aspectRatio)))
                    let secondHeight = maxSize.height - thirdHeight - spacing
                    let rightWidth = max(minWidth, min((maxSize.width - spacing) * 0.5, round(min(thirdHeight * infos[2].aspectRatio, secondHeight * infos[1].aspectRatio))))
                    let leftWidth = round(min(firstHeight * infos[0].aspectRatio, maxSize.width - spacing - rightWidth))
                    infos[0].frame = CGRect(x: 0, y: 0, width: leftWidth, height: firstHeight)
                    infos[0].position = [.top, .left, .bottom]
                    infos[1].frame = CGRect(x: leftWidth + spacing, y: 0, width: rightWidth, height: secondHeight)
                    infos[1].position = [.right, .top]
                    infos[2].frame = CGRect(x: leftWidth + spacing, y: secondHeight + spacing, width: rightWidth, height: thirdHeight)
                    infos[2].position = [.right, .bottom]
                } else {
                    var width = maxSize.width
                    let firstHeight = floor(min(width / infos[0].aspectRatio, (maxSize.height - spacing) * 0.66))
                    infos[0].frame = CGRect(x: 0, y: 0, width: width, height: firstHeight)
                    infos[0].position = [.top, .left, .right]
                    width = (maxSize.width - spacing) / 2
                    let secondHeight = min(maxSize.height - firstHeight - spacing, round(min(width / infos[1].aspectRatio, width / infos[2].aspectRatio)))
                    infos[1].frame = CGRect(x: 0, y: firstHeight + spacing, width: width, height: secondHeight)
                    infos[1].position = [.left, .bottom]
                    infos[2].frame = CGRect(x: width + spacing, y: firstHeight + spacing, width: width, height: secondHeight)
                    infos[2].position = [.right, .bottom]
                }
            } else if infos.count == 4 {
                if proportions == "wwww" || proportions.hasPrefix("w") {
                    let w = maxSize.width
                    let h0 = round(min(w / infos[0].aspectRatio, (maxSize.height - spacing) * 0.66))
                    infos[0].frame = CGRect(x: 0, y: 0, width: w, height: h0)
                    infos[0].position = [.top, .left, .right]

                    var h = round((maxSize.width - 2 * spacing) / (infos[1].aspectRatio + infos[2].aspectRatio + infos[3].aspectRatio))
                    let w0 = max(minWidth, min((maxSize.width - 2 * spacing) * 0.4, h * infos[1].aspectRatio))
                    let w2 = max(max(minWidth, (maxSize.width - 2 * spacing) * 0.33), h * infos[3].aspectRatio)
                    let w1 = w - w0 - w2 - 2 * spacing
                    h = max(minHeight, min(maxSize.height - h0 - spacing, h))
                    infos[1].frame = CGRect(x: 0, y: h0 + spacing, width: w0, height: h)
                    infos[1].position = [.left, .bottom]
                    infos[2].frame = CGRect(x: w0 + spacing, y: h0 + spacing, width: w1, height: h)
                    infos[2].position = [.bottom]
                    infos[3].frame = CGRect(x: w0 + w1 + 2 * spacing, y: h0 + spacing, width: w2, height: h)
                    infos[3].position = [.right, .bottom]
                } else {
                    let h = maxSize.height
                    let w0 = round(min(h * infos[0].aspectRatio, (maxSize.width - spacing) * 0.6))
                    infos[0].frame = CGRect(x: 0, y: 0, width: w0, height: h)
                    infos[0].position = [.top, .left, .bottom]

                    var w = round((maxSize.height - 2 * spacing) / (1 / infos[1].aspectRatio + 1 / infos[2].aspectRatio + 1 / infos[3].aspectRatio))
                    let h0 = floor(w / infos[1].aspectRatio)
                    let h1 = floor(w / infos[2].aspectRatio)
                    let h2 = h - h0 - h1 - 2 * spacing
                    w = max(minWidth, min(maxSize.width - w0 - spacing, w))
                    infos[1].frame = CGRect(x: w0 + spacing, y: 0, width: w, height: h0)
                    infos[1].position = [.right, .top]
                    infos[2].frame = CGRect(x: w0 + spacing, y: h0 + spacing, width: w, height: h1)
                    infos[2].position = [.right]
                    infos[3].frame = CGRect(x: w0 + spacing, y: h0 + h1 + 2 * spacing, width: w, height: h2)
                    infos[3].position = [.right, .bottom]
                }
            }
        }

        if forceCalc || infos.count >= 5 {
            layoutInRows(&infos, maxSize: maxSize, spacing: spacing, averageAspectRatio: averageAspectRatio, minWidth: minWidth)
        }

        var size = CGSize.zero
        for info in infos {
            size.width = max(size.width, round(info.frame.maxX))
            size.height = max(size.height, round(info.frame.maxY))
        }

        if size.width > maxSize.width, size.width > 0 {
            let scale = maxSize.width / size.width
            for index in infos.indices {
                let frame = infos[index].frame
                infos[index].frame = CGRect(
                    x: frame.minX * scale,
                    y: frame.minY * scale,
                    width: frame.width * scale,
                    height: frame.height * scale
                )
            }
            size = CGSize(width: maxSize.width, height: round(size.height * scale))
        }
        return Result(items: infos.map { Item(frame: $0.frame, position: $0.position) }, size: size)
    }

    private static func layoutInRows(
        _ infos: inout [ItemInfo],
        maxSize: CGSize,
        spacing: CGFloat,
        averageAspectRatio: CGFloat,
        minWidth: CGFloat
    ) {
        let croppedRatios: [CGFloat] = infos.map { info in
            var ratio = info.aspectRatio
            if averageAspectRatio > 1.1 {
                ratio = max(1, ratio)
            } else {
                ratio = min(1, ratio)
            }
            return max(0.66667, min(1.7, ratio))
        }
        let count = croppedRatios.count
        guard count > 1 else {
            let height = floor(min(maxSize.width / max(croppedRatios.first ?? 1, 0.01), maxSize.height))
            if !infos.isEmpty {
                infos[0].frame = CGRect(x: 0, y: 0, width: maxSize.width, height: height)
                infos[0].position = [.top, .bottom, .left, .right]
            }
            return
        }

        func multiHeight(_ ratios: ArraySlice<CGFloat>) -> CGFloat {
            (maxSize.width - CGFloat(ratios.count - 1) * spacing) / ratios.reduce(0, +)
        }

        var attempts: [Attempt] = []

        for firstLine in 1 ..< count {
            let secondLine = count - firstLine
            if firstLine > 3 || secondLine > 3 {
                continue
            }
            attempts.append(Attempt(
                lineCounts: [firstLine, secondLine],
                heights: [
                    multiHeight(croppedRatios[0 ..< firstLine]),
                    multiHeight(croppedRatios[firstLine ..< count])
                ]
            ))
        }

        if count - 1 > 1 {
            for firstLine in 1 ..< count - 1 {
                for secondLine in 1 ..< count - firstLine {
                    let thirdLine = count - firstLine - secondLine
                    if firstLine > 3 || secondLine > (averageAspectRatio < 0.85 ? 4 : 3) || thirdLine > 3 {
                        continue
                    }
                    attempts.append(Attempt(
                        lineCounts: [firstLine, secondLine, thirdLine],
                        heights: [
                            multiHeight(croppedRatios[0 ..< firstLine]),
                            multiHeight(croppedRatios[firstLine ..< count - thirdLine]),
                            multiHeight(croppedRatios[firstLine + secondLine ..< count])
                        ]
                    ))
                }
            }
        }

        if count - 2 >= 1, count - 2 > 1 {
            for firstLine in 1 ..< count - 2 {
                guard count - firstLine >= 2 else { continue }
                for secondLine in 1 ..< count - firstLine {
                    guard count - firstLine - secondLine > 1 else { continue }
                    for thirdLine in 1 ..< count - firstLine - secondLine {
                        let fourthLine = count - firstLine - secondLine - thirdLine
                        if firstLine > 3 || secondLine > 3 || thirdLine > 3 || fourthLine > 3 {
                            continue
                        }
                        attempts.append(Attempt(
                            lineCounts: [firstLine, secondLine, thirdLine, fourthLine],
                            heights: [
                                multiHeight(croppedRatios[0 ..< firstLine]),
                                multiHeight(croppedRatios[firstLine ..< count - thirdLine - fourthLine]),
                                multiHeight(croppedRatios[firstLine + secondLine ..< count - fourthLine]),
                                multiHeight(croppedRatios[firstLine + secondLine + thirdLine ..< count])
                            ]
                        ))
                    }
                }
            }
        }

        let maxHeight = floor(maxSize.width / 3 * 4)
        var optimal: Attempt?
        var optimalDiff: CGFloat = 0
        for attempt in attempts {
            var totalHeight = spacing * CGFloat(attempt.heights.count - 1)
            var minLineHeight: CGFloat = .greatestFiniteMagnitude
            for height in attempt.heights {
                totalHeight += floor(height)
                minLineHeight = min(minLineHeight, totalHeight)
            }

            var diff = abs(totalHeight - maxHeight)
            let lines = attempt.lineCounts
            if lines.count > 1,
               lines[0] > lines[1]
                || (lines.count > 2 && lines[1] > lines[2])
                || (lines.count > 3 && lines[2] > lines[3]) {
                diff *= 1.5
            }
            if minLineHeight < minWidth {
                diff *= 1.5
            }
            if optimal == nil || diff < optimalDiff {
                optimal = attempt
                optimalDiff = diff
            }
        }

        guard let optimal else { return }

        var index = 0
        var y: CGFloat = 0
        for (row, rowCount) in optimal.lineCounts.enumerated() {
            let lineHeight = ceil(optimal.heights[row])
            var x: CGFloat = 0
            var rowFlags: ChatMosaicItemPosition = []
            if row == 0 {
                rowFlags.insert(.top)
            }
            if row == optimal.lineCounts.count - 1 {
                rowFlags.insert(.bottom)
            }
            for column in 0 ..< rowCount {
                var flags = rowFlags
                if column == 0 {
                    flags.insert(.left)
                }
                if column == rowCount - 1 {
                    flags.insert(.right)
                }
                let width = ceil(croppedRatios[index] * lineHeight)
                infos[index].frame = CGRect(x: x, y: y, width: width, height: lineHeight)
                infos[index].position = flags
                x += width + spacing
                index += 1
            }
            y += lineHeight + spacing
        }

        index = 0
        var maxWidth: CGFloat = 0
        var lastIndices: [Int] = []
        for rowCount in optimal.lineCounts {
            index += rowCount
            lastIndices.append(index - 1)
            maxWidth = max(maxWidth, infos[index - 1].frame.maxX)
        }
        for last in lastIndices {
            var frame = infos[last].frame
            frame.size.width = max(frame.width, maxWidth - frame.minX)
            infos[last].frame = frame
        }
    }
}
