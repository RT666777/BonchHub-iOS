import CoreGraphics

nonisolated enum ProfileSectionPaging {
    struct Span: Equatable {
        var from: Int
        var to: Int
        var progress: CGFloat
    }

    static func position(offsetX: CGFloat, width: CGFloat) -> CGFloat {
        guard width > 0, offsetX.isFinite else { return 0 }
        return offsetX / width
    }

    static func selectedPage(position: CGFloat, pageCount: Int) -> Int {
        guard pageCount > 0, position.isFinite else { return 0 }
        let page = Int(position.rounded(.toNearestOrAwayFromZero))
        return min(max(page, 0), pageCount - 1)
    }

    static func isResting(position: CGFloat, width: CGFloat, pageCount: Int) -> Bool {
        guard pageCount > 0, width > 0 else { return true }
        let page = CGFloat(selectedPage(position: position, pageCount: pageCount))
        return abs(position - page) * width < 0.01
    }

    static func span(position: CGFloat, pageCount: Int) -> Span {
        guard pageCount > 0, position.isFinite else { return Span(from: 0, to: 0, progress: 0) }
        let last = CGFloat(pageCount - 1)
        if position <= 0 { return Span(from: 0, to: 0, progress: 0) }
        if position >= last { return Span(from: pageCount - 1, to: pageCount - 1, progress: 0) }
        let from = Int(position.rounded(.down))
        return Span(from: from, to: from + 1, progress: position - CGFloat(from))
    }

    static func interpolate(_ a: CGFloat, _ b: CGFloat, progress: CGFloat) -> CGFloat {
        a + (b - a) * min(max(progress, 0), 1)
    }

    static func bottomReserve(maxScrolled: CGFloat, rest: CGFloat) -> CGFloat {
        guard maxScrolled.isFinite, rest.isFinite else { return 0 }
        return max(0, (rest - maxScrolled).rounded(.up))
    }

    static func followerScrolled(
        leader: CGFloat,
        follower: CGFloat,
        rest: CGFloat,
        limit: CGFloat
    ) -> CGFloat? {
        let wanted: CGFloat
        if leader < rest - 0.5 {
            wanted = max(0, leader)
        } else if follower < rest {
            wanted = rest
        } else {
            return nil
        }
        let clamped = min(wanted, max(0, limit))
        return abs(clamped - follower) > 0.5 ? clamped : nil
    }
}
