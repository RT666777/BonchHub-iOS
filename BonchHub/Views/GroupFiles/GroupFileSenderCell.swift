import UIKit

final class GroupFileSenderCell: UITableViewCell {
    static let reuseID = "GroupFileSenderCell"

    private let avatarView = ChatAvatarView(initialsFontSize: 15)
    private let nameLabel = UILabel()
    private let detailLabel = UILabel()

    private enum Layout {
        static let avatarSize: CGFloat = 40
        static let avatarToText: CGFloat = 12
        static let verticalPadding: CGFloat = 10
    }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setUp()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setUp() {
        nameLabel.font = .preferredFont(forTextStyle: .body)
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.textColor = .label
        nameLabel.numberOfLines = 1

        detailLabel.font = .preferredFont(forTextStyle: .subheadline)
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.textColor = .secondaryLabel
        detailLabel.numberOfLines = 1

        let textStack = UIStackView(arrangedSubviews: [nameLabel, detailLabel])
        textStack.axis = .vertical
        textStack.spacing = 2

        avatarView.translatesAutoresizingMaskIntoConstraints = false
        textStack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(avatarView)
        contentView.addSubview(textStack)

        let margins = contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            avatarView.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            avatarView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            avatarView.widthAnchor.constraint(equalToConstant: Layout.avatarSize),
            avatarView.heightAnchor.constraint(equalToConstant: Layout.avatarSize),
            avatarView.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: Layout.verticalPadding),

            textStack.leadingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: Layout.avatarToText),
            textStack.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            textStack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            textStack.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: Layout.verticalPadding)
        ])

        accessoryType = .none
        accessibilityTraits = .button
        accessibilityHint = "Показать файлы преподавателя"
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let textInset = contentView.layoutMargins.left + Layout.avatarSize + Layout.avatarToText
        if separatorInset.left != textInset {
            separatorInset.left = textInset
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        avatarView.reset()
    }

    func configure(with suggestion: GroupFileSenderSuggestion) {
        avatarView.configure(name: suggestion.title, avatarURL: suggestion.avatarURL, colorSeed: suggestion.title)
        nameLabel.text = suggestion.title
        detailLabel.text = Self.detail(for: suggestion)
        accessibilityLabel = "\(suggestion.title), \(detailLabel.text ?? "")"
    }

    static func detail(
        for suggestion: GroupFileSenderSuggestion,
        calendar: Calendar = .currentRu,
        now: Date = Date()
    ) -> String {
        let count = RussianPlural.counted(suggestion.fileCount, "файл", "файла", "файлов")
        guard let latest = suggestion.latestSentAt else { return count }

        let moment = calendar.isDate(latest, inSameDayAs: now)
            ? "сегодня"
            : GroupFileDateLabel.timestamp(for: latest, calendar: calendar, now: now).lowercased()
        return "\(count) · последний \(moment)"
    }
}
