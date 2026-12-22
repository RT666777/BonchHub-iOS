import SwiftUI

extension View {
    func topFilterBar(@ViewBuilder _ bar: () -> some View) -> some View {
        modifier(TopFilterBarInset(bar: bar()))
    }
}

private struct TopFilterBarInset<Bar: View>: ViewModifier {
    let bar: Bar

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.safeAreaBar(edge: .top, spacing: 0) { bar }
        } else {
            content.safeAreaInset(edge: .top, spacing: 0) {
                bar.background(.bar)
            }
        }
    }
}
