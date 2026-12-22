import SwiftUI
import UIKit

enum ProfileInfoMetrics {
    static let sideInset: CGFloat = 16
    static let verticalInset: CGFloat = 15
    static let labelSpacing: CGFloat = 3

    static let labelFont: Font = .system(size: 14)
    static let valueFont: Font = .body
}

struct ProfileInfoRow<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: ProfileInfoMetrics.labelSpacing) {
            Text(title)
                .font(ProfileInfoMetrics.labelFont)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, ProfileInfoMetrics.sideInset)
        .padding(.vertical, ProfileInfoMetrics.verticalInset)
    }
}

extension View {
    func profileInfoRowInsets() -> some View {
        listRowInsets(EdgeInsets())
            .alignmentGuide(.listRowSeparatorLeading) { _ in ProfileInfoMetrics.sideInset }
    }
}

struct ProfileInfoRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .background(configuration.isPressed ? Color(uiColor: .systemGray5) : Color.clear)
            .animation(
                configuration.isPressed ? nil : .easeOut(duration: 0.3),
                value: configuration.isPressed
            )
    }
}
