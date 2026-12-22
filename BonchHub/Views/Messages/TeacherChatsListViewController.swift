import UIKit

final class TeacherChatsListViewController: UIViewController {
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let refreshControl = UIRefreshControl()
    private let placeholderView = ChatListPlaceholderView()

    private var threads: [TeacherChatThread] = []
    private var isLoading = false
    private var errorMessage: String?
    private var onSelectThread: ((TeacherChatThread) -> Void)?
    private var onRefresh: (() async -> Void)?

    var tabRootScrollView: UIScrollView? { tableView }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .clear

        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.showsVerticalScrollIndicator = false
        tableView.alwaysBounceVertical = true
        tableView.contentInsetAdjustmentBehavior = .always
        tableView.register(TeacherChatThreadCell.self, forCellReuseIdentifier: TeacherChatThreadCell.reuseIdentifier)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.refreshControl = refreshControl
        refreshControl.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)

        view.addSubview(tableView)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        updatePlaceholder()
    }

    func update(
        threads: [TeacherChatThread],
        isLoading: Bool,
        errorMessage: String?,
        onSelectThread: @escaping (TeacherChatThread) -> Void,
        onRefresh: @escaping () async -> Void
    ) {
        let threadsChanged = self.threads != threads
        let loadingChanged = self.isLoading != isLoading
        let errorChanged = self.errorMessage != errorMessage

        self.threads = threads
        self.isLoading = isLoading
        self.errorMessage = errorMessage
        self.onSelectThread = onSelectThread
        self.onRefresh = onRefresh

        if !refreshControl.isRefreshing {
            refreshControl.endRefreshing()
        }

        if threadsChanged {
            tableView.reloadData()
        }

        if threadsChanged || loadingChanged || errorChanged {
            updatePlaceholder()
        }
    }

    private func updatePlaceholder() {
        if isLoading && threads.isEmpty {
            let loadingView = UIActivityIndicatorView(style: .large)
            loadingView.color = .systemGray2
            loadingView.startAnimating()
            tableView.backgroundView = loadingView
            return
        }

        if threads.isEmpty {
            let message = errorMessage ?? "Нет сообщений преподавателям"
            let buttonTitle = errorMessage == nil ? nil : "Обновить"
            placeholderView.configure(
                iconName: "bubble.left.and.bubble.right.fill",
                title: message,
                actionTitle: buttonTitle
            ) { [weak self] in
                guard let self else { return }
                Task { await self.onRefresh?() }
            }
            tableView.backgroundView = placeholderView
            return
        }

        tableView.backgroundView = nil
    }

    @objc
    private func handleRefresh() {
        Task { [weak self] in
            guard let self else { return }
            await onRefresh?()
            await MainActor.run {
                self.refreshControl.endRefreshing()
            }
        }
    }
}

extension TeacherChatsListViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        threads.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(
            withIdentifier: TeacherChatThreadCell.reuseIdentifier,
            for: indexPath
        ) as? TeacherChatThreadCell else {
            return UITableViewCell()
        }

        cell.configure(with: threads[indexPath.row])
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        onSelectThread?(threads[indexPath.row])
    }
}

private final class TeacherChatThreadCell: UITableViewCell {
    static let reuseIdentifier = "TeacherChatThreadCell"

    private let avatarView = ChatAvatarView(initialsFontSize: 22)
    private let titleLabel = UILabel()
    private let previewLabel = UILabel()
    private let timestampLabel = UILabel()
    private let attachmentIconView = UIImageView(image: UIImage(systemName: "paperclip"))
    private let badgeView = UserMessagingChatListBadgeView()
    private var configuredThreadID: String?
    private let titleSpacerView = UIView()

    private lazy var titleStack: UIStackView = {
        let stack = UIStackView(arrangedSubviews: [titleLabel, titleSpacerView, timestampLabel])
        stack.axis = .horizontal
        stack.alignment = .firstBaseline
        stack.spacing = 8
        return stack
    }()

    private lazy var previewStack: UIStackView = {
        let stack = UIStackView(arrangedSubviews: [attachmentIconView, previewLabel, badgeView])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 4
        stack.setCustomSpacing(8, after: previewLabel)
        return stack
    }()

    private lazy var labelsStack: UIStackView = {
        let stack = UIStackView(arrangedSubviews: [titleStack, previewStack])
        stack.axis = .vertical
        stack.spacing = 4
        return stack
    }()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .default

        let pressedBackgroundView = UIView()
        pressedBackgroundView.backgroundColor = ChatPalette.pressedOverlay
        selectedBackgroundView = pressedBackgroundView
        multipleSelectionBackgroundView = pressedBackgroundView

        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.textColor = .label
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

        timestampLabel.font = .systemFont(ofSize: 13, weight: .regular)
        timestampLabel.textColor = ChatPalette.listSecondaryText
        timestampLabel.numberOfLines = 1
        timestampLabel.lineBreakMode = .byClipping
        timestampLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        timestampLabel.setContentHuggingPriority(.required, for: .horizontal)

        previewLabel.font = .systemFont(ofSize: 15, weight: .regular)
        previewLabel.textColor = ChatPalette.listSecondaryText
        previewLabel.numberOfLines = 1
        previewLabel.lineBreakMode = .byTruncatingTail

        attachmentIconView.tintColor = ChatPalette.listSecondaryText
        attachmentIconView.contentMode = .scaleAspectFit
        attachmentIconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        attachmentIconView.setContentHuggingPriority(.required, for: .horizontal)
        attachmentIconView.setContentCompressionResistancePriority(.required, for: .horizontal)

        badgeView.setContentCompressionResistancePriority(.required, for: .horizontal)
        badgeView.setContentHuggingPriority(.required, for: .horizontal)

        titleSpacerView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleSpacerView.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let container = UIStackView(arrangedSubviews: [avatarView, labelsStack])
        container.axis = .horizontal
        container.alignment = .center
        container.spacing = 12

        contentView.addSubview(container)
        container.translatesAutoresizingMaskIntoConstraints = false
        avatarView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            avatarView.widthAnchor.constraint(equalToConstant: 54),
            avatarView.heightAnchor.constraint(equalToConstant: 54),
            attachmentIconView.widthAnchor.constraint(equalToConstant: 14),
            attachmentIconView.heightAnchor.constraint(equalToConstant: 14),
            container.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            container.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            container.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            container.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        avatarView.reset()
    }

    func configure(with thread: TeacherChatThread) {
        avatarView.configure(
            name: thread.counterpartyName,
            avatarURL: thread.avatarURL,
            colorSeed: thread.counterpartyName
        )
        titleLabel.text = thread.shortCounterpartyName
        timestampLabel.text = thread.latestMessage?.threadListTimestamp
        previewLabel.text = thread.latestMessage?.previewText ?? "Сообщений пока нет"
        attachmentIconView.isHidden = !(thread.latestMessage?.hasAttachment ?? false)

        let isSameThread = configuredThreadID == thread.id
        configuredThreadID = thread.id
        badgeView.setContent(
            thread.unreadCount > 0 ? .count(thread.unreadCount) : .none,
            isMuted: false,
            animated: isSameThread && window != nil
        )
    }
}
