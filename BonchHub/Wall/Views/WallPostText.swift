import SwiftUI
import UIKit

struct WallPostText: View {
    let text: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isExpanded = false
    @State private var isRevealing = false
    @State private var fullHeight: CGFloat = 0
    @State private var collapsedHeight: CGFloat = 0
    @State private var reveal = ListRowHeightReveal()
    @State private var place = WallPostTextPlace()

    static let collapsedLineLimit = 8

    private var showsFullText: Bool {
        isExpanded || isRevealing
    }

    private var isLong: Bool {
        fullHeight > collapsedHeight + 1
    }

    private func measured(_ height: CGFloat, isFull: Bool) {
        if isFull {
            fullHeight = height
        } else {
            collapsedHeight = height
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            styledText
                .lineLimit(showsFullText ? nil : Self.collapsedLineLimit)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [showsFullText] in
                    measured($0, isFull: showsFullText)
                }
                .background(alignment: .topLeading) {
                    styledText
                        .lineLimit(showsFullText ? Self.collapsedLineLimit : nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .hidden()
                        .accessibilityHidden(true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [showsFullText] in
                            measured($0, isFull: !showsFullText)
                        }
                }
                .revealedHeight(reveal)

            if isLong {
                Button(isExpanded ? "Свернуть" : "Показать полностью", action: toggle)
                    .buttonStyle(.borderless)
                    .font(.subheadline.weight(.semibold))
            }
        }
        .background(WallPostTextPlaceProbe(place: place))
    }

    private func toggle() {
        let from = isExpanded ? fullHeight : collapsedHeight
        let to = isExpanded ? collapsedHeight : fullHeight
        let scroll = isExpanded ? place.scrollToCardTopIfHidden() : nil
        isExpanded.toggle()

        guard !reduceMotion else {
            scroll?(1)
            return
        }
        isRevealing = true
        reveal.run(from: from, to: to, onProgress: scroll) {
            isRevealing = false
        }
    }

    private var styledText: some View {
        Text(Self.attributed(text))
            .font(.body)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.openURL, OpenURLAction { url in
                MainActor.assumeIsolated { Self.open(url) }
            })
    }

    static func attributed(_ text: String) -> AttributedString {
        var result = AttributedString(text).linkingUsernameMentions()
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return result
        }
        let nsText = text as NSString
        for match in detector.matches(in: text, range: NSRange(location: 0, length: nsText.length)) {
            guard let url = match.url,
                  let stringRange = Range(match.range, in: text),
                  let lower = AttributedString.Index(stringRange.lowerBound, within: result),
                  let upper = AttributedString.Index(stringRange.upperBound, within: result) else {
                continue
            }
            result[lower..<upper].link = url
        }
        return result
    }

    static func open(_ url: URL) -> OpenURLAction.Result {
        if let link = DeepLink(url: url), case let .user(username) = link.destination {
            UserProfilePresenter.shared.open(username: username)
            return .handled
        }
        return DeepLink.isAppScheme(url.absoluteString) ? .discarded : .systemAction
    }
}

@MainActor
final class WallPostTextPlace {
    fileprivate weak var probe: UIView?

    func scrollToCardTopIfHidden() -> ((CGFloat) -> Void)? {
        guard let probe else { return nil }
        let ancestors = sequence(first: probe.superview, next: { $0?.superview }).compactMap { $0 }
        guard let cell = ancestors.first(where: { $0 is UICollectionViewCell || $0 is UITableViewCell }),
              let scrollView = ancestors.first(where: { $0 is UIScrollView && !($0 is UITextView) }) as? UIScrollView,
              cell.superview === scrollView
        else { return nil }
        let start = scrollView.contentOffset.y
        let target = cell.frame.minY - scrollView.adjustedContentInset.top
        guard target < start else { return nil }
        var isTakenOver = false
        return { [weak scrollView] progress in
            guard let scrollView, !isTakenOver else { return }
            guard !scrollView.isTracking else {
                isTakenOver = true
                return
            }
            scrollView.contentOffset.y = start + (target - start) * progress
        }
    }
}

private struct WallPostTextPlaceProbe: UIViewRepresentable {
    let place: WallPostTextPlace

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        place.probe = view
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        place.probe = uiView
    }
}

nonisolated enum WallDateLabel {
    static func text(for date: Date, calendar: Calendar = .currentRu, now: Date = Date()) -> String {
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Formatters.ruLocale))
        if calendar.isDate(date, inSameDayAs: now) {
            return "сегодня в \(time)"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "вчера в \(time)"
        }
        var day = date.formatted(.dateTime.day().month(.wide).locale(Formatters.ruLocale))
        if !calendar.isDate(date, equalTo: now, toGranularity: .year) {
            day += " \(calendar.component(.year, from: date))"
        }
        return "\(day) в \(time)"
    }
}
