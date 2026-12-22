import QuartzCore
import UIKit

struct OnboardingIntroContent {
    let page: OnboardingIntroPage
    let version: String
    let features: [OnboardingPage]
}

final class OnboardingIntroView: UIView {
    var reduceMotion = false

    private let iconView = OnboardingIntroAppIconView()
    private let versionLabel = UILabel()
    private let chipsView: OnboardingIntroChipsView
    private let notesView: OnboardingIntroNotesView

    private var needsEntrance = true

    private static let iconSpacing: CGFloat = 14
    private static let versionSpacing: CGFloat = 28
    private static let chipsSpacing: CGFloat = 28
    private static let verticalBias: CGFloat = 0.42

    init(content: OnboardingIntroContent) {
        chipsView = OnboardingIntroChipsView(pages: content.features)
        notesView = OnboardingIntroNotesView(notes: content.page.notes)
        super.init(frame: .zero)

        maximumContentSizeCategory = .extraExtraLarge

        versionLabel.text = "\(content.page.versionTitle) \(content.version)"
        versionLabel.font = OnboardingIntroPalette.font(.subheadline, size: 15, weight: .medium)
        versionLabel.adjustsFontForContentSizeCategory = true
        versionLabel.textColor = OnboardingIntroPalette.secondaryText
        versionLabel.textAlignment = .center

        [iconView, versionLabel, chipsView, notesView].forEach(addSubview)

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: Self, _) in
            view.setNeedsLayout()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        iconView.updateIcon()
        if needsEntrance {
            setNeedsLayout()
        }
    }

    private struct Plan {
        let iconSide: CGFloat
        let showsChips: Bool
    }

    private static let plans: [Plan] = [
        Plan(iconSide: 96, showsChips: true),
        Plan(iconSide: 84, showsChips: true),
        Plan(iconSide: 72, showsChips: true),
        Plan(iconSide: 84, showsChips: false),
        Plan(iconSide: 72, showsChips: false),
        Plan(iconSide: 60, showsChips: false)
    ]

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        guard width > 0, bounds.height > 0 else { return }

        let versionHeight = ceil(versionLabel.sizeThatFits(bounds.size).height)
        let chipsHeight = chipsView.height(forWidth: width)
        let notesHeight = notesView.height(forWidth: width)

        func contentHeight(_ plan: Plan) -> CGFloat {
            var height = plan.iconSide + Self.iconSpacing + versionHeight + Self.versionSpacing
            if plan.showsChips {
                height += chipsHeight + Self.chipsSpacing
            }
            return height + notesHeight
        }

        let plan = Self.plans.first { contentHeight($0) <= bounds.height }
            ?? Self.plans[Self.plans.count - 1]

        var y = max(0, (bounds.height - contentHeight(plan)) * Self.verticalBias).rounded()

        iconView.frame = CGRect(
            x: ((width - plan.iconSide) / 2).rounded(),
            y: y,
            width: plan.iconSide,
            height: plan.iconSide
        )
        y += plan.iconSide + Self.iconSpacing

        versionLabel.frame = CGRect(x: 0, y: y, width: width, height: versionHeight)
        y += versionHeight + Self.versionSpacing

        chipsView.isHidden = !plan.showsChips
        if plan.showsChips {
            chipsView.frame = CGRect(x: 0, y: y, width: width, height: chipsHeight)
            y += chipsHeight + Self.chipsSpacing
        }

        notesView.frame = CGRect(x: 0, y: y, width: width, height: notesHeight)

        if needsEntrance, window != nil {
            needsEntrance = false
            playEntrance()
        }
    }

    private func playEntrance() {
        let now = CACurrentMediaTime()
        let chips = chipsView.isHidden ? [] : chipsView.chipViews

        reveal(iconView, delay: 0, offsetY: 12, scale: 0.8, now: now)
        reveal(versionLabel, delay: 0.06, offsetY: 12, scale: 0.96, now: now)
        for (index, chip) in chips.enumerated() {
            reveal(chip, delay: 0.14 + 0.045 * Double(index), offsetY: 16, scale: 0.86, now: now)
        }
        reveal(notesView, delay: 0.2 + 0.045 * Double(chips.count), offsetY: 24, scale: 0.96, now: now)
    }

    private func reveal(_ view: UIView, delay: CFTimeInterval, offsetY: CGFloat, scale: CGFloat, now: CFTimeInterval) {
        let layer = view.layer
        let from = reduceMotion
            ? CATransform3DIdentity
            : CATransform3DConcat(
                CATransform3DMakeScale(scale, scale, 1),
                CATransform3DMakeTranslation(0, offsetY, 0)
            )
        let beginTime = layer.convertTime(now, from: nil) + (reduceMotion ? delay / 2 : delay)

        let values: [(String, NSObject, NSObject)] = [
            ("transform", NSValue(caTransform3D: from), NSValue(caTransform3D: layer.transform)),
            ("opacity", NSNumber(value: 0), NSNumber(value: layer.opacity))
        ]
        for (keyPath, fromValue, toValue) in values {
            let animation = OnboardingMotion.animation(
                keyPath: keyPath,
                from: fromValue,
                to: toValue,
                reduceMotion: reduceMotion,
                for: self
            )
            animation.beginTime = beginTime
            animation.fillMode = .backwards
            layer.add(animation, forKey: "entrance.\(keyPath)")
        }
    }
}

private enum OnboardingIntroPalette {
    static let surface = UIColor(white: 1, alpha: 0.075)
    static let surfaceBorder = UIColor(white: 1, alpha: 0.07)
    static let secondaryText = UIColor(white: 1, alpha: 0.62)
    static let separator = UIColor(white: 1, alpha: 0.1)

    static func color(_ accent: OnboardingAccent) -> UIColor {
        switch accent {
        case .blue: .systemBlue
        case .mint: .systemMint
        case .orange: .systemOrange
        case .pink: .systemPink
        case .purple: .systemPurple
        case .red: .systemRed
        case .teal: .systemTeal
        case .yellow: .systemYellow
        }
    }

    static func font(_ style: UIFont.TextStyle, size: CGFloat, weight: UIFont.Weight) -> UIFont {
        UIFontMetrics(forTextStyle: style).scaledFont(for: .systemFont(ofSize: size, weight: weight))
    }
}

private final class OnboardingIntroAppIconView: UIView {
    private let imageView = UIImageView()

    private static let cornerRatio: CGFloat = 0.2237
    private var masksShape = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = false
        imageView.contentMode = .scaleAspectFit
        imageView.layer.cornerCurve = .continuous
        addSubview(imageView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateIcon() {
        let selected = AppIcon.allCases.first { $0.iconName == UIApplication.shared.alternateIconName } ?? .primary
        if selected == .primary {
            imageView.image = UIImage(named: "OnboardingAppIcon")
            masksShape = false
        } else {
            imageView.image = UIImage(named: selected.previewImageName)
            masksShape = true
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = bounds
        imageView.clipsToBounds = masksShape
        imageView.layer.cornerRadius = masksShape ? bounds.width * Self.cornerRatio : 0
    }
}

private final class OnboardingIntroChipsView: UIView {
    let chipViews: [OnboardingIntroChipView]

    private static let spacing: CGFloat = 8

    init(pages: [OnboardingPage]) {
        chipViews = pages.map { OnboardingIntroChipView(page: $0) }
        super.init(frame: .zero)
        chipViews.forEach(addSubview)

        isAccessibilityElement = true
        accessibilityLabel = "Что изменилось: " + pages.map(\.title).joined(separator: ", ")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func height(forWidth width: CGFloat) -> CGFloat {
        rows(forWidth: width).last.map { $0.y + $0.height } ?? 0
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for row in rows(forWidth: bounds.width) {
            var x = ((bounds.width - row.width) / 2).rounded()
            for (chip, size) in row.items {
                chip.frame = CGRect(x: x, y: row.y, width: size.width, height: size.height)
                x += size.width + Self.spacing
            }
        }
    }

    private struct Row {
        var items: [(OnboardingIntroChipView, CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
        var y: CGFloat = 0
    }

    private func rows(forWidth width: CGFloat) -> [Row] {
        guard width > 0 else { return [] }
        var rows: [Row] = []
        var current = Row()
        for chip in chipViews {
            var size = chip.sizeThatFits(.zero)
            size.width = min(size.width, width)
            let needed = current.items.isEmpty ? size.width : current.width + Self.spacing + size.width
            if needed > width, !current.items.isEmpty {
                rows.append(current)
                current = Row(y: current.y + current.height + Self.spacing)
            }
            current.width = current.items.isEmpty ? size.width : current.width + Self.spacing + size.width
            current.height = max(current.height, size.height)
            current.items.append((chip, size))
        }
        if !current.items.isEmpty {
            rows.append(current)
        }
        return rows
    }
}

private final class OnboardingIntroChipView: UIView {
    private let iconView = UIImageView()
    private let label = UILabel()

    private static let leadingPadding: CGFloat = 11
    private static let trailingPadding: CGFloat = 14
    private static let iconSpacing: CGFloat = 6

    init(page: OnboardingPage) {
        super.init(frame: .zero)
        backgroundColor = OnboardingIntroPalette.surface
        layer.cornerCurve = .continuous
        layer.borderWidth = 1 / 3
        layer.borderColor = OnboardingIntroPalette.surfaceBorder.cgColor

        iconView.image = UIImage(systemName: page.symbolName)
        iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .subheadline)
            .applying(UIImage.SymbolConfiguration(weight: .semibold))
        iconView.tintColor = OnboardingIntroPalette.color(page.accent)
        iconView.contentMode = .center

        label.text = page.title
        label.font = OnboardingIntroPalette.font(.subheadline, size: 15, weight: .medium)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = UIColor(white: 1, alpha: 0.92)
        label.lineBreakMode = .byTruncatingTail

        addSubview(iconView)
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var iconSide: CGFloat {
        ceil(label.font.lineHeight)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let text = label.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude))
        return CGSize(
            width: ceil(Self.leadingPadding + iconSide + Self.iconSpacing + text.width + Self.trailingPadding),
            height: ceil(text.height) + 16
        )
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        let side = iconSide
        iconView.frame = CGRect(
            x: Self.leadingPadding,
            y: ((bounds.height - side) / 2).rounded(),
            width: side,
            height: side
        )
        let textX = iconView.frame.maxX + Self.iconSpacing
        let textHeight = ceil(label.font.lineHeight)
        label.frame = CGRect(
            x: textX,
            y: ((bounds.height - textHeight) / 2).rounded(),
            width: max(0, bounds.width - textX - Self.trailingPadding),
            height: textHeight
        )
    }
}

private final class OnboardingIntroNotesView: UIView {
    private let rowViews: [OnboardingIntroNoteRowView]
    private let separators: [UIView]

    private static let cornerRadius: CGFloat = 26

    init(notes: [OnboardingIntroNote]) {
        rowViews = notes.map { OnboardingIntroNoteRowView(note: $0) }
        separators = notes.dropFirst().map { _ in
            let separator = UIView()
            separator.backgroundColor = OnboardingIntroPalette.separator
            return separator
        }
        super.init(frame: .zero)
        backgroundColor = OnboardingIntroPalette.surface
        layer.cornerRadius = Self.cornerRadius
        layer.cornerCurve = .continuous
        layer.borderWidth = 1 / 3
        layer.borderColor = OnboardingIntroPalette.surfaceBorder.cgColor

        rowViews.forEach(addSubview)
        separators.forEach(addSubview)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func height(forWidth width: CGFloat) -> CGFloat {
        rowViews.reduce(0) { $0 + $1.height(forWidth: width) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = window?.screen.scale ?? traitCollection.displayScale
        var y: CGFloat = 0
        for (index, row) in rowViews.enumerated() {
            if index > 0 {
                separators[index - 1].frame = CGRect(
                    x: row.textLeading,
                    y: y,
                    width: bounds.width - row.textLeading,
                    height: 1 / scale
                )
            }
            let height = row.height(forWidth: bounds.width)
            row.frame = CGRect(x: 0, y: y, width: bounds.width, height: height)
            y += height
        }
    }
}

private final class OnboardingIntroNoteRowView: UIView {
    private let tileView = UIView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let textLabel = UILabel()

    private static let horizontalPadding: CGFloat = 16
    private static let verticalPadding: CGFloat = 15
    private static let tileSide: CGFloat = 32
    private static let tileSpacing: CGFloat = 14
    private static let textSpacing: CGFloat = 3

    var textLeading: CGFloat {
        Self.horizontalPadding + Self.tileSide + Self.tileSpacing
    }

    init(note: OnboardingIntroNote) {
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityLabel = "\(note.title). \(note.text)"

        tileView.backgroundColor = OnboardingIntroPalette.color(note.accent)
        tileView.layer.cornerRadius = 9
        tileView.layer.cornerCurve = .continuous

        iconView.image = UIImage(systemName: note.symbolName)
        iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        iconView.tintColor = .white
        iconView.contentMode = .center

        titleLabel.text = note.title
        titleLabel.font = OnboardingIntroPalette.font(.body, size: 16, weight: .semibold)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = .white
        titleLabel.numberOfLines = 0

        textLabel.text = note.text
        textLabel.font = OnboardingIntroPalette.font(.subheadline, size: 14, weight: .regular)
        textLabel.adjustsFontForContentSizeCategory = true
        textLabel.textColor = OnboardingIntroPalette.secondaryText
        textLabel.numberOfLines = 0

        tileView.addSubview(iconView)
        addSubview(tileView)
        addSubview(titleLabel)
        addSubview(textLabel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func textSizes(forWidth width: CGFloat) -> (title: CGSize, text: CGSize) {
        let available = CGSize(width: max(0, width - textLeading - Self.horizontalPadding), height: .greatestFiniteMagnitude)
        let title = titleLabel.sizeThatFits(available)
        let text = textLabel.sizeThatFits(available)
        return (
            CGSize(width: available.width, height: ceil(title.height)),
            CGSize(width: available.width, height: ceil(text.height))
        )
    }

    func height(forWidth width: CGFloat) -> CGFloat {
        let sizes = textSizes(forWidth: width)
        let textHeight = sizes.title.height + Self.textSpacing + sizes.text.height
        return max(textHeight, Self.tileSide) + Self.verticalPadding * 2
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let sizes = textSizes(forWidth: bounds.width)
        let titleFrame = CGRect(
            x: textLeading,
            y: Self.verticalPadding,
            width: sizes.title.width,
            height: sizes.title.height
        )
        titleLabel.frame = titleFrame
        textLabel.frame = CGRect(
            x: textLeading,
            y: titleFrame.maxY + Self.textSpacing,
            width: sizes.text.width,
            height: sizes.text.height
        )
        tileView.frame = CGRect(
            x: Self.horizontalPadding,
            y: Self.verticalPadding + 1,
            width: Self.tileSide,
            height: Self.tileSide
        )
        iconView.frame = tileView.bounds
    }
}
