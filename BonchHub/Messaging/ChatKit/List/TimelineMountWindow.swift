import CoreGraphics

enum TimelineMountWindow {
    static func rows(offsets: [CGFloat], from: CGFloat, to: CGFloat) -> Range<Int> {
        let rowCount = offsets.count - 1
        guard rowCount > 0, to > from else { return 0..<0 }

        let first = partitioningIndex(count: rowCount) { row in
            offsets[row + 1] > from
        }
        let end = partitioningIndex(count: rowCount) { row in
            offsets[row] >= to
        }

        guard first < end else { return 0..<0 }
        return first..<end
    }

    private static func partitioningIndex(count: Int, where predicate: (Int) -> Bool) -> Int {
        var low = 0
        var high = count
        while low < high {
            let middle = low + (high - low) / 2
            if predicate(middle) {
                high = middle
            } else {
                low = middle + 1
            }
        }
        return low
    }
}
