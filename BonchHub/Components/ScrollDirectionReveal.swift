import SwiftUI

extension View {
    func revealsOnScrollUp(_ isRevealed: Binding<Bool>) -> some View {
        modifier(ScrollDirectionReveal(isRevealed: isRevealed))
    }
}

private struct ScrollDirectionReveal: ViewModifier {
    @Binding var isRevealed: Bool

    private static let switchDistance: CGFloat = 24

    @State private var travel: CGFloat = 0

    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: ScrollRange.self) { geometry in
            ScrollRange(geometry)
        } action: { old, new in
            follow(from: old, to: new)
        }
    }

    private func follow(from old: ScrollRange, to new: ScrollRange) {
        if new.isAtTop {
            travel = 0
            reveal(true)
            return
        }

        let delta = new.offset - old.offset
        guard delta != 0 else { return }

        if (delta > 0) != (travel > 0) {
            travel = 0
        }
        travel += delta

        if travel > Self.switchDistance {
            reveal(false)
        } else if travel < -Self.switchDistance {
            reveal(true)
        }
    }

    private func reveal(_ revealed: Bool) {
        guard isRevealed != revealed else { return }
        withAnimation(.smooth(duration: 0.3)) {
            isRevealed = revealed
        }
    }
}

private struct ScrollRange: Equatable {
    let offset: CGFloat
    let isAtTop: Bool

    init(_ geometry: ScrollGeometry) {
        let top = -geometry.contentInsets.top
        let bottom = geometry.contentSize.height
            + geometry.contentInsets.bottom
            - geometry.containerSize.height
        offset = min(max(geometry.contentOffset.y, top), max(bottom, top))
        isAtTop = offset <= top
    }
}
