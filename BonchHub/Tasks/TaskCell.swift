import SwiftUI
import UIKit

nonisolated struct TaskRowModel: Equatable, Sendable {
    let clientID: String
    let title: String
    let hasNotes: Bool
    let isCompleted: Bool
    let dueText: TaskDueText.Text?
    let lessonLine: String?
    let lessonColorName: String?
    let lessonState: String?
    let carriesOver: Bool
    let hasReminder: Bool
    var sharedLine: String? = nil

    static func make(_ task: TaskItem, section: TaskSection?, now: Date, calendar: Calendar,
                     isMineShared: Bool = false) -> TaskRowModel {
        TaskRowModel(
            clientID: task.clientID,
            title: task.title,
            hasNotes: !(task.notes ?? "").isEmpty,
            isCompleted: task.isCompleted,
            dueText: TaskDueText.text(for: task, in: section, now: now, calendar: calendar),
            lessonLine: task.lesson.map { "\($0.subject) · \($0.lessonType.rawValue)" },
            lessonColorName: task.lesson.map { $0.lessonType.rawValue },
            lessonState: task.lesson.flatMap { TaskDueText.lessonStateText($0, calendar: calendar) },
            carriesOver: task.carryOver && task.lesson != nil,
            hasReminder: task.reminder != .none,
            sharedLine: task.shared?.caption(isMine: isMineShared)
        )
    }
}

final class TaskCell: UICollectionViewListCell {
    let checkControl = TaskCheckControl()
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let lessonLabel = UILabel()
    private let textStack = UIStackView()

    private var model: TaskRowModel?
    private lazy var checkCenter = checkControl.centerYAnchor.constraint(equalTo: titleLabel.topAnchor)
    private lazy var minimumHeight: NSLayoutConstraint = {
        let constraint = contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 52)
        constraint.priority = .required - 1
        return constraint
    }()

    var onToggle: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildLayout()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func buildLayout() {
        checkControl.translatesAutoresizingMaskIntoConstraints = false
        checkControl.addAction(UIAction { [weak self] _ in self?.onToggle?() }, for: .touchUpInside)

        titleLabel.numberOfLines = 0
        titleLabel.adjustsFontForContentSizeCategory = true

        detailLabel.numberOfLines = 2
        detailLabel.font = .preferredFont(forTextStyle: .subheadline)
        detailLabel.adjustsFontForContentSizeCategory = true

        lessonLabel.numberOfLines = 1
        lessonLabel.lineBreakMode = .byTruncatingTail
        lessonLabel.font = .preferredFont(forTextStyle: .subheadline)
        lessonLabel.adjustsFontForContentSizeCategory = true

        textStack.axis = .vertical
        textStack.spacing = 2
        textStack.alignment = .fill
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.addArrangedSubview(titleLabel)
        textStack.addArrangedSubview(detailLabel)
        textStack.addArrangedSubview(lessonLabel)

        contentView.addSubview(checkControl)
        contentView.addSubview(textStack)

        let margins = contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            checkControl.leadingAnchor.constraint(equalTo: margins.leadingAnchor, constant: -6),
            checkControl.widthAnchor.constraint(equalToConstant: 34),
            checkControl.heightAnchor.constraint(greaterThanOrEqualToConstant: 34),
            checkCenter,

            textStack.leadingAnchor.constraint(equalTo: checkControl.trailingAnchor, constant: 8),
            textStack.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            textStack.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 11),
            textStack.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -11),
            textStack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            minimumHeight
        ])
        separatorLayoutGuide.leadingAnchor.constraint(equalTo: textStack.leadingAnchor).isActive = true
    }

    func configure(with model: TaskRowModel, animated: Bool) {
        checkCenter.constant = UIFont.preferredFont(forTextStyle: .body).lineHeight / 2
        let previous = self.model
        let isSameTask = previous?.clientID == model.clientID
        self.model = model

        let completionChanged = isSameTask && previous?.isCompleted != model.isCompleted
        if isSameTask {
            checkControl.setChecked(model.isCompleted, animated: animated && completionChanged)
        } else {
            checkControl.reset(checked: model.isCompleted)
        }
        checkControl.accessibilityLabel = model.isCompleted ? "Выполнено" : "Не выполнено"

        let applyText = { [self] in
            titleLabel.attributedText = Self.title(model)
            detailLabel.attributedText = Self.detail(model)
            detailLabel.isHidden = detailLabel.attributedText?.length ?? 0 == 0
            lessonLabel.attributedText = Self.lesson(model)
            lessonLabel.isHidden = lessonLabel.attributedText == nil
        }
        if animated && completionChanged {
            UIView.transition(with: textStack, duration: 0.25, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                applyText()
            }
        } else {
            applyText()
        }

        accessibilityElements = nil
        isAccessibilityElement = true
        accessibilityLabel = [
            model.title, model.dueText?.string, model.lessonLine, model.lessonState, model.sharedLine,
            model.carriesOver && !model.isCompleted ? "переносится до выполнения" : nil
        ].compactMap { $0 }.joined(separator: ", ")
        accessibilityValue = model.isCompleted ? "Выполнено" : nil
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: model.isCompleted ? "Отметить невыполненной" : "Отметить выполненной") { [weak self] _ in
                self?.onToggle?()
                return true
            }
        ]
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        onToggle = nil
    }

    private static func title(_ model: TaskRowModel) -> NSAttributedString {
        var attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.preferredFont(forTextStyle: .body),
            .foregroundColor: model.isCompleted ? UIColor.secondaryLabel : UIColor.label
        ]
        if model.isCompleted {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            attributes[.strikethroughColor] = UIColor.tertiaryLabel
        }
        return NSAttributedString(string: model.title, attributes: attributes)
    }

    private static func detail(_ model: TaskRowModel) -> NSAttributedString {
        let font = UIFont.preferredFont(forTextStyle: .subheadline)
        let result = NSMutableAttributedString()
        func append(_ text: String, color: UIColor, symbol: String? = nil, symbolColor: UIColor? = nil) {
            if result.length > 0 {
                result.append(NSAttributedString(string: "  ", attributes: [.font: font]))
            }
            if let symbol, let image = UIImage(
                systemName: symbol,
                withConfiguration: UIImage.SymbolConfiguration(font: font, scale: .small)
            )?.withTintColor(symbolColor ?? color, renderingMode: .alwaysOriginal) {
                result.append(NSAttributedString(attachment: NSTextAttachment(image: image)))
                result.append(NSAttributedString(string: "\u{00A0}", attributes: [.font: font]))
            }
            result.append(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]))
        }

        let secondary: UIColor = model.isCompleted ? .tertiaryLabel : .secondaryLabel
        if let due = model.dueText {
            let color: UIColor
            switch (model.isCompleted, due.tone) {
            case (true, _): color = secondary
            case (false, .overdue): color = .systemRed
            case (false, .soon): color = .systemOrange
            case (false, .normal): color = secondary
            }
            append(due.string, color: color, symbol: model.hasReminder ? "bell.fill" : nil)
        }
        if let state = model.lessonState, !model.isCompleted {
            append(state, color: .systemOrange, symbol: "exclamationmark.circle.fill")
        }
        if let shared = model.sharedLine {
            append(shared, color: secondary, symbol: "person.2.fill",
                   symbolColor: model.isCompleted ? secondary : .systemIndigo)
        }
        if model.carriesOver, !model.isCompleted {
            append("", color: secondary, symbol: "arrow.turn.up.right")
        }
        if model.hasNotes {
            append("", color: secondary, symbol: "note.text")
        }
        return result
    }

    private static func lesson(_ model: TaskRowModel) -> NSAttributedString? {
        guard let lesson = model.lessonLine else { return nil }
        let font = UIFont.preferredFont(forTextStyle: .subheadline)
        let secondary: UIColor = model.isCompleted ? .tertiaryLabel : .secondaryLabel
        let tint = model.isCompleted ? secondary : Self.lessonColor(model.lessonColorName)
        let result = NSMutableAttributedString()
        if let image = UIImage(
            systemName: "calendar",
            withConfiguration: UIImage.SymbolConfiguration(font: font, scale: .small)
        )?.withTintColor(tint, renderingMode: .alwaysOriginal) {
            result.append(NSAttributedString(attachment: NSTextAttachment(image: image)))
            result.append(NSAttributedString(string: "\u{00A0}", attributes: [.font: font]))
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        result.append(NSAttributedString(string: lesson, attributes: [.font: font, .foregroundColor: secondary]))
        result.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: result.length))
        return result
    }

    private static func lessonColor(_ rawType: String?) -> UIColor {
        guard let rawType else { return .secondaryLabel }
        let type = LessonType(rawValue: rawType) ?? LessonType.from(serverType: rawType)
        return UIColor(type.color)
    }
}

final class TaskCheckControl: UIControl {
    private let imageView = UIImageView()
    private(set) var isChecked = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .title3, scale: .medium)
        imageView.contentMode = .center
        addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        isAccessibilityElement = false
        apply(animated: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isEnabled: Bool {
        didSet { imageView.alpha = isEnabled ? 1 : 0.4 }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: min(0, (bounds.width - 44) / 2), dy: min(0, (bounds.height - 44) / 2)).contains(point)
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.15, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.imageView.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.86, y: 0.86) : .identity
            }
        }
    }

    func setChecked(_ checked: Bool, animated: Bool) {
        guard checked != isChecked || imageView.image == nil else { return }
        isChecked = checked
        apply(animated: animated)
    }

    func reset(checked: Bool) {
        isChecked = checked
        apply(animated: false)
    }

    private func image(checked: Bool) -> UIImage? {
        UIImage(systemName: checked ? "checkmark.circle.fill" : "circle")?
            .withTintColor(checked ? tintColor : .tertiaryLabel, renderingMode: .alwaysOriginal)
    }

    private func apply(animated: Bool) {
        guard let image = image(checked: isChecked) else { return }
        guard animated, !UIAccessibility.isReduceMotionEnabled else {
            imageView.removeAllSymbolEffects(animated: false)
            imageView.image = image
            return
        }
        imageView.setSymbolImage(image, contentTransition: .replace)
        imageView.addSymbolEffect(.bounce)
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        imageView.image = image(checked: isChecked)
    }
}
