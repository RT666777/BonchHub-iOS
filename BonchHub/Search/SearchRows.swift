import SwiftUI
import UIKit

enum SearchFieldMetrics {
    static var height: CGFloat {
        if #available(iOS 26.0, *) { return 44 }
        return 36
    }

    static let horizontalPadding: CGFloat = 12
}

extension View {
    @ViewBuilder
    func searchFieldBackground(isGlass: Bool = true) -> some View {
        if #available(iOS 26.0, *) {
            background {
                ZStack {
                    Capsule()
                        .fill(Color(.tertiarySystemFill))
                        .opacity(isGlass ? 0 : 1)
                    Color.clear
                        .glassEffect(.regular, in: Capsule())
                        .opacity(isGlass ? 1 : 0)
                }
            }
        } else {
            background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }
}

struct MenuSearchFieldRow: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.primary)
                    .accessibilityHidden(true)
                Text("Поиск")
                Spacer(minLength: 0)
            }
            .font(.body)
            .foregroundStyle(.secondary)
            .padding(.horizontal, SearchFieldMetrics.horizontalPadding)
            .frame(height: SearchFieldMetrics.height)
            .contentShape(Rectangle())
            .searchFieldBackground(isGlass: false)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Поиск")
        .accessibilityHint("Разделы, настройки, люди и сообщения")
        .accessibilityAddTraits(.isSearchField)
    }
}

struct SearchResultRow: View {
    let item: SearchItem
    var isProminent = false

    @ScaledMetric(relativeTo: .body) private var avatarSize: CGFloat = 36
    @ScaledMetric(relativeTo: .title3) private var prominentIconSize: CGFloat = 44

    var body: some View {
        HStack(spacing: 12) {
            leading
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                SearchHighlightedLabel(text: item.title, highlights: item.titleHighlights)
                    .font(isProminent ? .headline : .body)
                    .foregroundStyle(item.isLocked ? Color.secondary : Color.primary)
                    .lineLimit(isProminent ? 2 : 1)

                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let snippet = item.snippet, !snippet.text.isEmpty {
                    SearchHighlightedLabel(text: snippet.text, highlights: snippet.highlights)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 8)

            trailing
        }
        .padding(.vertical, isProminent ? 4 : 0)
        .foregroundStyle(Color.primary)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint(item.isLocked ? "Требуется привязка личного кабинета" : "")
    }

    private var subtitle: String? {
        if item.kind == .section { return nil }
        if let subtitle = item.subtitle, !subtitle.isEmpty { return subtitle }
        if item.kind == .letter, let fileName = item.fileName { return fileName }
        return nil
    }

    @ViewBuilder
    private var leading: some View {
        switch item.kind {
        case .person:
            AvatarView(url: item.avatarUrl, name: item.title, size: isProminent ? prominentIconSize : avatarSize)
        case .chat where item.isGroup != true:
            AvatarView(url: item.avatarUrl, name: item.title, size: isProminent ? prominentIconSize : avatarSize)
        case .teacher where item.photoUrl != nil:
            AvatarView(url: item.photoUrl, name: item.title, size: isProminent ? prominentIconSize : avatarSize)
        default:
            if isProminent {
                ProminentIconBox(icon: icon, color: color, side: prominentIconSize)
            } else {
                SearchIconBox(icon: icon, color: color)
                    .opacity(item.isLocked ? 0.5 : 1)
            }
        }
    }

    @ViewBuilder
    private var trailing: some View {
        if item.isLocked {
            Image(systemName: "lock.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        } else if let date = SearchDateFormatting.text(for: item) {
            Text(date)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private var icon: String {
        if let icon = item.icon, UIImage(systemName: icon) != nil { return icon }
        return "magnifyingglass"
    }

    private var color: Color {
        SearchColor.color(named: item.color)
    }

    private var accessibilityLabel: String {
        let kind: String? = switch item.kind {
        case .setting: "Настройка"
        case .section: "Раздел"
        case .action: "Действие"
        case .message: "Сообщение"
        case .letter: "Письмо"
        case .teacher: "Преподаватель"
        case .task: "Задача"
        case .chat: "Чат"
        case .groupPost: "Публикация группы"
        default: nil
        }
        return [kind, item.title, subtitle, item.snippet?.text]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: ". ")
    }
}

private struct ProminentIconBox: View {
    let icon: String
    let color: Color
    let side: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: side * 0.24, style: .continuous)
            .fill(color)
            .frame(width: side, height: side)
            .overlay {
                Image(systemName: icon)
                    .font(.system(size: side * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
            }
    }
}

struct SearchHighlightedLabel: View {
    let text: String
    let highlights: [SearchRange]

    var body: some View {
        Text(Self.attributed(text, highlights: highlights))
    }

    static func attributed(_ text: String, highlights: [SearchRange]) -> AttributedString {
        var result = AttributedString(text)
        guard !highlights.isEmpty else { return result }
        let utf16 = text.utf16
        for range in highlights {
            guard range.lowerBound >= 0, range.lowerBound < range.upperBound, range.upperBound <= utf16.count,
                  let start = utf16.index(utf16.startIndex, offsetBy: range.lowerBound, limitedBy: utf16.endIndex)
                    .flatMap({ $0.samePosition(in: text) }),
                  let end = utf16.index(utf16.startIndex, offsetBy: range.upperBound, limitedBy: utf16.endIndex)
                    .flatMap({ $0.samePosition(in: text) }),
                  let lower = AttributedString.Index(start, within: result),
                  let upper = AttributedString.Index(end, within: result) else {
                continue
            }
            result[lower..<upper].inlinePresentationIntent = .stronglyEmphasized
        }
        return result
    }
}

enum SearchColor {
    static func color(named name: String?) -> Color {
        switch name {
        case "red": return .red
        case "orange": return .orange
        case "yellow": return .yellow
        case "green": return .green
        case "mint": return .mint
        case "teal": return .teal
        case "cyan": return .cyan
        case "blue": return .blue
        case "indigo": return .indigo
        case "purple": return .purple
        case "pink": return .pink
        case "brown": return .brown
        case "accent": return .accentColor
        default: return .gray
        }
    }
}

enum SearchDateFormatting {
    private static let iso: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let isoWithoutFraction = ISO8601DateFormatter()

    private static let time: DateFormatter = formatter("HH:mm")
    private static let dayMonth: DateFormatter = formatter("d MMM")
    private static let full: DateFormatter = formatter("dd.MM.yy")

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = format
        return formatter
    }

    static func text(for item: SearchItem, now: Date = Date()) -> String? {
        switch item.kind {
        case .message:
            guard let sentAt = item.sentAt, let date = parse(sentAt) else { return nil }
            return short(date, now: now)
        case .letter:
            return item.date
        default:
            return nil
        }
    }

    static func parse(_ value: String) -> Date? {
        if let date = iso.date(from: value) ?? isoWithoutFraction.date(from: value) {
            return date
        }
        if let date = isoWithoutFraction.date(from: value + "Z") {
            return date
        }
        return nil
    }

    private static func short(_ date: Date, now: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) {
            return time.string(from: date)
        }
        if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
            return dayMonth.string(from: date)
        }
        return full.string(from: date)
    }
}

struct SearchScrollViewProbe: UIViewRepresentable {
    let onFound: (UIScrollView) -> Void

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.onFound = onFound
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.onFound = onFound
    }

    final class ProbeView: UIView {
        var onFound: (UIScrollView) -> Void = { _ in }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let scrollView = sequence(first: self as UIView, next: { $0.superview })
                    .lazy
                    .compactMap { $0 as? UIScrollView }
                    .first
                if let scrollView { self.onFound(scrollView) }
            }
        }
    }
}

struct SearchNothingFoundView: View {
    let query: String

    var body: some View {
        ContentUnavailableView("Ничего не нашлось", systemImage: "magnifyingglass")
    }
}

private struct SearchIconBox: View {
    let icon: String
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(color)
            .frame(width: 28, height: 28)
            .overlay {
                ViewThatFits {
                    Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                    Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(width: 25, height: 25)
            }
    }
}
