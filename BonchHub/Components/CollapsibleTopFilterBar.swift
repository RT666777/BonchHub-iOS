import SwiftUI

extension View {
    func collapsibleTopFilterBar(
        isPresented: Bool,
        @ViewBuilder _ bar: () -> some View
    ) -> some View {
        modifier(CollapsibleTopFilterBar(isPresented: isPresented, bar: bar()))
    }
}

private struct CollapsibleTopFilterBar<Bar: View>: ViewModifier {
    let isPresented: Bool
    let bar: Bar

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    @State private var barHeight: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .safeAreaPadding(.top, barHeight)
            .overlay(alignment: .top) {
                if isPresented {
                    Color.clear
                        .frame(height: 0)
                        .background(barBackground, ignoresSafeAreaEdges: .top)
                        .transition(.identity)
                }
            }
            .overlay(alignment: .top) {
                if isPresented {
                    bar
                        .background(barBackground, ignoresSafeAreaEdges: [])
                        .overlay(alignment: .bottom) { barDivider }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                            barHeight = $0
                        }
                        .accessibilitySortPriority(1)
                        .transition(barTransition)
                }
            }
    }

    private var barBackground: AnyShapeStyle {
        if #available(iOS 26.0, *) {
            AnyShapeStyle(.background)
        } else {
            AnyShapeStyle(.bar)
        }
    }

    @ViewBuilder
    private var barDivider: some View {
        if #available(iOS 26.0, *) {
            Rectangle()
                .fill(.primary.opacity(0.1))
                .frame(height: 1 / displayScale)
        }
    }

    private var barTransition: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity)
    }
}
