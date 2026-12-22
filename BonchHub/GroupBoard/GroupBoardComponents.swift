import SwiftUI

struct GroupCard<Content: View>: View {
    var title: String?
    var symbol: String?
    var tint: Color = .blue
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                HStack(spacing: 8) {
                    if let symbol {
                        Image(systemName: symbol)
                            .foregroundStyle(tint)
                    }
                    Text(title)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 12)
            }
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, title == nil ? 20 : 0)
                .padding(.bottom, 20)
        }
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct GroupPostTile: View {
    let symbol: String
    let color: Color
    var side: CGFloat = 32

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: side * 0.47, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: side, height: side)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: side * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

extension GroupPost {
    var tileSymbol: String {
        if isImportant { return "exclamationmark" }
        return isHomework ? "book.closed.fill" : "megaphone.fill"
    }

    var tileColor: Color {
        if isImportant { return .orange }
        return isHomework ? .blue : .indigo
    }
}

struct GroupRoundActionButton: View {
    let symbol: String
    let label: String
    var isProminent = false
    var tint: Color = .accentColor
    let action: () -> Void

    var body: some View {
        let button = Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(isProminent ? Color.white : tint)
                .frame(width: 22, height: 22)
        }
        .accessibilityLabel(label)
        .buttonBorderShape(.circle)
        .tint(tint)

        if #available(iOS 26.0, *) {
            if isProminent {
                button.buttonStyle(.glassProminent)
            } else {
                button.buttonStyle(.glass)
            }
        } else if isProminent {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }
}

struct GroupReadProgress: View {
    let read: Int
    let audience: Int

    private var fraction: Double {
        audience > 0 ? min(1, Double(read) / Double(audience)) : 0
    }

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .stroke(Color.accentColor.opacity(0.18), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 34, height: 34)
            .accessibilityHidden(true)

            Text("Прочитали \(read) из \(audience)")
                .font(.body.weight(.semibold))
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

struct GroupPostAuthorHeader: View {
    let name: String
    let caption: String

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(url: nil, name: name, size: 40)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.subheadline.weight(.semibold))
                Text(caption)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

struct GroupImportantBadge: View {
    var body: some View {
        Label("Важное", systemImage: "exclamationmark.circle.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.orange)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.orange.opacity(0.15), in: Capsule())
    }
}

extension View {
    func errorHaptic(on message: String?) -> some View {
        onChange(of: message) { _, new in
            if new != nil { HapticManager.shared.notification(.error) }
        }
    }
}

extension Binding where Value: Equatable {
    func withSelectionHaptic() -> Binding<Value> {
        Binding(
            get: { wrappedValue },
            set: { newValue in
                if newValue != wrappedValue { HapticManager.shared.selection() }
                wrappedValue = newValue
            }
        )
    }
}
