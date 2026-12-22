import SwiftUI

extension Color {
    static let datingAccent = Color.pink
}

nonisolated enum DatingMetrics {
    static let cardRadius: CGFloat = 26
    static let innerRadius: CGFloat = 20
    static let thumbRadius: CGFloat = 14
    static let likeInset: CGFloat = 14
    static let blockSpacing: CGFloat = 12
    static let photoAspect: CGFloat = 4.0 / 5.0
    static let controlHeight: CGFloat = 56
    static let cardFill = Color(UIColor.secondarySystemGroupedBackground)
}

struct DatingDemoArt: View {
    static let scheme = "dating-demo"

    let symbol: String
    let hue: Double
    let initial: String?

    init?(url: URL) {
        guard url.scheme == Self.scheme,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        symbol = value("s") ?? "sparkles"
        hue = Double(value("h") ?? "0").map { $0 / 360 } ?? 0
        initial = value("t")
    }

    var body: some View {
        MeshGradient(
            width: 3,
            height: 3,
            points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.5], [0.62, 0.42], [1, 0.5],
                [0, 1], [0.5, 1], [1, 1],
            ],
            colors: [
                tone(0, 0.55, 0.95), tone(0.04, 0.45, 0.98), tone(0.08, 0.5, 0.9),
                tone(-0.04, 0.6, 0.85), tone(0.02, 0.35, 1.0), tone(0.1, 0.55, 0.88),
                tone(-0.08, 0.7, 0.62), tone(0, 0.7, 0.7), tone(0.06, 0.65, 0.74),
            ]
        )
        .overlay {
            GeometryReader { proxy in
                let side = min(proxy.size.width, proxy.size.height)
                Group {
                    if let initial {
                        Text(initial)
                            .font(.system(size: side * 0.5, weight: .bold, design: .rounded))
                    } else {
                        Image(systemName: symbol)
                            .font(.system(size: side * 0.3, weight: .regular))
                    }
                }
                .foregroundStyle(.white.opacity(0.88))
                .shadow(color: .black.opacity(0.12), radius: side * 0.04, y: side * 0.02)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .offset(y: -proxy.size.height * 0.04)
            }
        }
        .accessibilityHidden(true)
    }

    private func tone(_ shift: Double, _ saturation: Double, _ brightness: Double) -> Color {
        var value = (hue + shift).truncatingRemainder(dividingBy: 1)
        if value < 0 { value += 1 }
        return Color(hue: value, saturation: saturation, brightness: brightness)
    }
}

struct DatingPhotoView: View {
    let photo: DatingPhoto?

    var body: some View {
        Color(UIColor.tertiarySystemFill)
            .overlay {
                if let photo {
                    if let art = DatingDemoArt(url: photo.url) {
                        art
                    } else {
                        CachedAsyncImage(url: photo.url) { phase in
                            ZStack {
                                switch phase {
                                case let .success(image, _):
                                    image.resizable().scaledToFill()
                                        .transition(.opacity)
                                case .empty:
                                    Color.clear
                                case .failure:
                                    Image(systemName: "photo")
                                        .font(.title)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .animation(.easeOut(duration: 0.2), value: phase.isLoaded)
                        }
                    }
                } else {
                    Image(systemName: "person.crop.rectangle")
                        .font(.title)
                        .foregroundStyle(.tertiary)
                }
            }
            .clipped()
    }
}

private extension CachedImagePhase {
    var isLoaded: Bool {
        if case .success = self { return true }
        return false
    }
}

struct DatingFlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                    proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height)
                )
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

struct DatingInterestChip: View {
    let interest: DatingInterest
    var isShared = false

    var body: some View {
        HStack(spacing: 5) {
            Text(interest.emoji)
            Text(interest.title)
        }
        .font(.subheadline.weight(isShared ? .semibold : .regular))
        .foregroundStyle(isShared ? Color.datingAccent : .primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            isShared ? Color.datingAccent.opacity(0.14) : Color(UIColor.tertiarySystemFill),
            in: Capsule()
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isShared ? "\(interest.title), общий интерес" : interest.title)
    }
}

struct DatingVerifiedBadge: View {
    var compact = false

    var body: some View {
        Label {
            if !compact { Text("Студент СПбГУТ") }
        } icon: {
            Image(systemName: "checkmark.seal.fill")
        }
        .labelStyle(.titleAndIcon)
        .font(.caption.weight(.semibold))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Подтверждённый студент СПбГУТ")
    }
}

struct DatingModeLabel: View {
    let mode: DatingMode

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: mode.systemImage)
                .frame(width: 18)
            Text(mode.title)
        }
        .font(.caption.weight(.semibold))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mode.title)
    }
}

extension View {
    func datingBottomEdge() -> some View {
        datingSoftBottomEdge()
    }
}

struct DatingCloseButton: View {
    var isCancel = false
    let action: () -> Void

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(role: isCancel ? .cancel : .close, action: action)
                .tint(Color.primary)
        } else if isCancel {
            Button("Отменить", role: .cancel, action: action)
        } else {
            Button(action: action) {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
            }
            .tint(Color.primary)
            .accessibilityLabel("Закрыть")
        }
    }
}

enum DatingFormat {
    static func nameLine(_ profile: DatingProfile) -> String {
        profile.age > 0 ? "\(profile.firstName), \(profile.age)" : profile.firstName
    }

    static func years(_ age: Int) -> String {
        let mod10 = age % 10
        let mod100 = age % 100
        let word: String
        if mod10 == 1, mod100 != 11 {
            word = "год"
        } else if (2...4).contains(mod10), !(12...14).contains(mod100) {
            word = "года"
        } else {
            word = "лет"
        }
        return "\(age) \(word)"
    }

    static func resetTime(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(Locale(identifier: "ru_RU")))
    }

    static func waitingForAnswer(_ count: Int) -> String {
        let mod10 = count % 10
        let mod100 = count % 100
        return mod10 == 1 && mod100 != 11 ? "\(count) ждёт ответа" : "\(count) ждут ответа"
    }

    static func relative(_ date: Date) -> String {
        date.formatted(.relative(presentation: .named, unitsStyle: .wide).locale(Locale(identifier: "ru_RU")))
    }
}
