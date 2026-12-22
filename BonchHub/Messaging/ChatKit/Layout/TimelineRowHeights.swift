import CoreGraphics

protocol TimelineRowItem: Equatable {
    var timelineRowID: String { get }
}

struct TimelineRowHeights<Item: TimelineRowItem> {
    private(set) var heights: [CGFloat] = []
    private(set) var offsets: [CGFloat] = [0]
    private(set) var width: CGFloat = 0

    private(set) var environment: String = ""

    private(set) var measuredCount = 0

    private var measured: [String: Measured] = [:]

    private var rowByID: [String: Int] = [:]

    private struct Measured {
        let item: Item
        let height: CGFloat
    }

    var contentHeight: CGFloat { offsets.last ?? 0 }
    var count: Int { heights.count }

    private(set) var topPadding: CGFloat = 0

    static func make(
        items: [Item],
        width: CGFloat,
        headerHeight: CGFloat,
        uncoveredHeight: CGFloat,
        environment: String,
        reusing previous: TimelineRowHeights?,
        measure: (Item) -> CGFloat
    ) -> TimelineRowHeights {
        let carried: [String: Measured]
        if let previous,
           abs(previous.width - width) <= 0.5,
           previous.environment == environment {
            carried = previous.measured
        } else {
            carried = [:]
        }

        var result = TimelineRowHeights()
        result.width = width
        result.environment = environment
        result.heights.reserveCapacity(items.count)
        result.measured.reserveCapacity(items.count)
        result.rowByID.reserveCapacity(items.count)

        var offsets: [CGFloat] = [headerHeight]
        offsets.reserveCapacity(items.count + 1)
        var running = headerHeight

        for item in items {
            let id = item.timelineRowID
            let height: CGFloat
            if let cached = carried[id], cached.item == item {
                height = cached.height
            } else {
                height = measure(item)
                result.measuredCount += 1
            }

            result.rowByID[id] = result.heights.count
            result.heights.append(height)
            result.measured[id] = Measured(item: item, height: height)

            running += height
            offsets.append(running)
        }

        let padding = uncoveredHeight > 0 && !items.isEmpty
            ? max(0, uncoveredHeight - running)
            : 0
        if padding > 0 {
            result.topPadding = padding
            for index in offsets.indices {
                offsets[index] += padding
            }
        }

        result.offsets = offsets
        return result
    }

    func height(atRow row: Int) -> CGFloat {
        guard heights.indices.contains(row) else { return 0 }
        return heights[row]
    }

    func row(forID id: String) -> Int? {
        rowByID[id]
    }

    func top(ofRow row: Int) -> CGFloat? {
        guard heights.indices.contains(row) else { return nil }
        return offsets[row]
    }

    func bottom(ofRow row: Int) -> CGFloat? {
        guard heights.indices.contains(row) else { return nil }
        return offsets[row + 1]
    }

    func rect(forRow row: Int, width: CGFloat) -> CGRect {
        guard heights.indices.contains(row) else { return .zero }
        return CGRect(x: 0, y: offsets[row], width: width, height: heights[row])
    }

    func offsetPinningBottom(
        ofRow row: Int,
        viewportHeight: CGFloat,
        bottomInset: CGFloat
    ) -> CGFloat? {
        guard heights.indices.contains(row) else { return nil }
        return offsets[row + 1] - viewportHeight + bottomInset
    }
}
