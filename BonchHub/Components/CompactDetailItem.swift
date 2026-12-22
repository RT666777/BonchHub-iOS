import SwiftUI

struct CompactDetailItem: View {
    let icon: String
    let color: Color
    let title: String
    let value: String
    var showsDisclosureIndicator: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption)
                    .foregroundColor(color)

                Text(title)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .textCase(.uppercase)
            }

            HStack(spacing: 5) {
                valueLabel
                    .fixedSize(horizontal: false, vertical: true)

                if showsDisclosureIndicator {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.tint)
                        .transition(.scale.combined(with: .opacity))
                }
            }
        }
    }

    @ViewBuilder
    private var valueLabel: some View {
        let label = Text(value.isEmpty ? "—" : value)
            .font(.system(.body, design: .rounded))
            .fontWeight(.medium)
            .foregroundColor(.primary)

        if showsDisclosureIndicator {
            label
        } else {
            label.textSelection(.enabled)
        }
    }
}

struct DetailItemLinkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.07 : 0))
                    .padding(-8)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.75), value: configuration.isPressed)
    }
}
