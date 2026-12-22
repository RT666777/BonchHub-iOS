import CoreGraphics

enum TimelineAnchor: Equatable {
    case auto

    case pinToBottom

    case keepVisibleContent

    case content(TimelineVisibleAnchor)

    case item(id: String, alignment: TimelineAnchorAlignment)

    case keepOffset
}

enum TimelineAnchorAlignment: Equatable {
    case top
    case bottom
    case center
}

struct TimelineViewport: Equatable {
    var height: CGFloat
    var insetTop: CGFloat
    var insetBottom: CGFloat

    init(height: CGFloat, insetTop: CGFloat, insetBottom: CGFloat) {
        self.height = height
        self.insetTop = insetTop
        self.insetBottom = insetBottom
    }

    var minOffsetY: CGFloat { -insetTop }

    func maxOffsetY(contentHeight: CGFloat) -> CGFloat {
        max(minOffsetY, contentHeight - height + insetBottom)
    }

    func clamp(_ offsetY: CGFloat, contentHeight: CGFloat) -> CGFloat {
        min(maxOffsetY(contentHeight: contentHeight), max(minOffsetY, offsetY))
    }

    func clamp(
        _ offsetY: CGFloat,
        contentHeight: CGFloat,
        keepingOverscrollAt currentOffsetY: CGFloat
    ) -> CGFloat {
        let lower = min(minOffsetY, currentOffsetY)
        let upper = max(maxOffsetY(contentHeight: contentHeight), currentOffsetY)
        return min(upper, max(lower, offsetY))
    }

    func clamp(
        _ offsetY: CGFloat,
        contentHeight: CGFloat,
        keepingOverscrollOf previousOffsetY: CGFloat,
        in previous: TimelineViewport
    ) -> CGFloat {
        let below = max(0, previousOffsetY - previous.maxOffsetY(contentHeight: contentHeight))
        let above = max(0, previous.minOffsetY - previousOffsetY)
        let lower = minOffsetY - above
        let upper = maxOffsetY(contentHeight: contentHeight) + below
        return min(upper, max(lower, offsetY))
    }
}

struct TimelineVisibleAnchor: Equatable {
    let id: String
    let contentDelta: CGFloat

    init(id: String, contentDelta: CGFloat) {
        self.id = id
        self.contentDelta = contentDelta
    }
}

enum TimelineOffsetSolver {
    static let bottomProximity: CGFloat = 60

    static func isNearBottom(
        offsetY: CGFloat,
        viewport: TimelineViewport,
        contentHeight: CGFloat,
        tolerance: CGFloat = bottomProximity
    ) -> Bool {
        let maxOffsetY = viewport.maxOffsetY(contentHeight: contentHeight)
        let clamped = viewport.clamp(offsetY, contentHeight: contentHeight)
        return maxOffsetY - clamped <= tolerance
    }

    static func resolve<Item: TimelineRowItem>(
        anchor: TimelineAnchor,
        layout: TimelineRowHeights<Item>,
        viewport: TimelineViewport,
        currentOffsetY: CGFloat,
        visibleAnchor: TimelineVisibleAnchor?,
        wasNearBottom: Bool
    ) -> CGFloat {
        let contentHeight = layout.contentHeight
        let raw = unclampedOffsetY(
            anchor: anchor,
            layout: layout,
            viewport: viewport,
            currentOffsetY: currentOffsetY,
            visibleAnchor: visibleAnchor,
            wasNearBottom: wasNearBottom
        )
        return viewport.clamp(
            raw,
            contentHeight: contentHeight,
            keepingOverscrollAt: currentOffsetY
        )
    }

    private static func unclampedOffsetY<Item: TimelineRowItem>(
        anchor: TimelineAnchor,
        layout: TimelineRowHeights<Item>,
        viewport: TimelineViewport,
        currentOffsetY: CGFloat,
        visibleAnchor: TimelineVisibleAnchor?,
        wasNearBottom: Bool
    ) -> CGFloat {
        switch anchor {
        case .auto:
            let resolved: TimelineAnchor = wasNearBottom ? .pinToBottom : .keepVisibleContent
            return unclampedOffsetY(
                anchor: resolved,
                layout: layout,
                viewport: viewport,
                currentOffsetY: currentOffsetY,
                visibleAnchor: visibleAnchor,
                wasNearBottom: wasNearBottom
            )

        case .pinToBottom:
            return layout.contentHeight - viewport.height + viewport.insetBottom

        case .keepVisibleContent:
            guard let visibleAnchor else { return currentOffsetY }
            return unclampedOffsetY(
                anchor: .content(visibleAnchor),
                layout: layout,
                viewport: viewport,
                currentOffsetY: currentOffsetY,
                visibleAnchor: visibleAnchor,
                wasNearBottom: wasNearBottom
            )

        case let .content(target):
            guard let row = layout.row(forID: target.id),
                  let top = layout.top(ofRow: row) else {
                return currentOffsetY
            }
            return top - target.contentDelta

        case let .item(id, alignment):
            guard let row = layout.row(forID: id) else {
                return unclampedOffsetY(
                    anchor: .keepVisibleContent,
                    layout: layout,
                    viewport: viewport,
                    currentOffsetY: currentOffsetY,
                    visibleAnchor: visibleAnchor,
                    wasNearBottom: wasNearBottom
                )
            }
            switch alignment {
            case .top:
                guard let top = layout.top(ofRow: row) else { return currentOffsetY }
                return top - viewport.insetTop
            case .bottom:
                guard let bottom = layout.bottom(ofRow: row) else { return currentOffsetY }
                return bottom - viewport.height + viewport.insetBottom
            case .center:
                guard let top = layout.top(ofRow: row) else { return currentOffsetY }
                let uncovered = viewport.height - viewport.insetTop - viewport.insetBottom
                let slack = max(0, uncovered - layout.height(atRow: row))
                return top - viewport.insetTop - floor(slack / 2)
            }

        case .keepOffset:
            return currentOffsetY
        }
    }

    static func offsetForViewportChange(
        offsetY: CGFloat,
        destinationY: CGFloat,
        contentShift: CGFloat,
        previous: TimelineViewport,
        updated: TimelineViewport,
        contentHeight: CGFloat,
        isUserDriving: Bool
    ) -> CGFloat {
        let belongsAtBottom = isNearBottom(
            offsetY: destinationY,
            viewport: previous,
            contentHeight: contentHeight
        )
        let follows = belongsAtBottom && !isUserDriving
        let insetDelta = updated.insetBottom - previous.insetBottom
        let correction = follows ? insetDelta : (isUserDriving ? contentShift : 0)
        return updated.clamp(
            offsetY + correction,
            contentHeight: contentHeight,
            keepingOverscrollOf: offsetY,
            in: previous
        )
    }

    static func demotedForUserDrivenScroll(_ anchor: TimelineAnchor) -> TimelineAnchor {
        switch anchor {
        case .auto, .pinToBottom, .item:
            return .keepVisibleContent
        case .keepVisibleContent, .content, .keepOffset:
            return anchor
        }
    }
}
