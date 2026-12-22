import Combine
import UIKit

final class AwardDetailViewController: UIViewController {
    private let subject: AwardsSubject
    private let awardIds: [UserAward.ID]
    private var awardsById: [UserAward.ID: UserAward]
    private var currentIndex: Int
    private var didScrollToInitialPage = false
    private var measuredHeights: [CGFloat: CGFloat] = [:]
    private var storeSubscription: AnyCancellable?

    private lazy var layout: UICollectionViewFlowLayout = {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        return layout
    }()

    private lazy var collectionView: UICollectionView = {
        let view = UICollectionView(frame: .zero, collectionViewLayout: layout)
        view.isPagingEnabled = true
        view.showsHorizontalScrollIndicator = false
        view.contentInsetAdjustmentBehavior = .never
        view.dataSource = self
        view.delegate = self
        view.register(AwardDetailPageCell.self, forCellWithReuseIdentifier: AwardDetailPageCell.reuseIdentifier)
        return view
    }()

    private let pageControl = UIPageControl()
    private lazy var pageIndicator: UIView = {
        if #available(iOS 26.0, *) {
            let glass = UIGlassEffect(style: .regular)
            glass.isInteractive = true
            let view = UIVisualEffectView(effect: glass)
            view.cornerConfiguration = .capsule()
            return view
        }
        return UIView()
    }()

    init(subject: AwardsSubject, awards: [UserAward], selectedAwardId: UserAward.ID) {
        self.subject = subject
        awardIds = awards.map(\.id)
        awardsById = Dictionary(uniqueKeysWithValues: awards.map { ($0.id, $0) })
        currentIndex = awards.firstIndex { $0.id == selectedAwardId } ?? 0
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func embeddedInSheet() -> UINavigationController {
        let navigation = UINavigationController(rootViewController: self)
        if #unavailable(iOS 26.0) {
            let appearance = UINavigationBarAppearance()
            appearance.configureWithTransparentBackground()
            navigation.navigationBar.standardAppearance = appearance
            navigation.navigationBar.scrollEdgeAppearance = appearance
            navigation.navigationBar.compactAppearance = appearance
        }

        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [
                .custom(identifier: Self.contentDetent) { [weak self] context in
                    self?.preferredSheetHeight(maximum: context.maximumDetentValue)
                },
            ]
            sheet.prefersGrabberVisible = true
        }
        return navigation
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if #available(iOS 26.0, *) {
            collectionView.backgroundColor = Self.opaqueSheetBackground
        } else {
            collectionView.backgroundColor = .systemGroupedBackground
        }
        navigationItem.rightBarButtonItem = .dismissItem(.close) { [weak self] in
            self?.dismiss(animated: true)
        }

        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)

        pageControl.translatesAutoresizingMaskIntoConstraints = false
        pageControl.numberOfPages = awardIds.count
        pageControl.currentPage = currentIndex
        pageControl.currentPageIndicatorTintColor = .label
        pageControl.pageIndicatorTintColor = .secondaryLabel.withAlphaComponent(0.4)
        pageControl.addTarget(self, action: #selector(pageControlChanged), for: .valueChanged)

        let indicatorContent: UIView
        if let glass = pageIndicator as? UIVisualEffectView {
            pageControl.backgroundStyle = .minimal
            indicatorContent = glass.contentView
        } else {
            pageControl.backgroundStyle = .prominent
            indicatorContent = pageIndicator
        }
        pageIndicator.translatesAutoresizingMaskIntoConstraints = false
        pageIndicator.isHidden = awardIds.count < 2
        indicatorContent.addSubview(pageControl)
        view.addSubview(pageIndicator)
        let glassPadding: CGFloat = pageIndicator is UIVisualEffectView ? 4 : 0

        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            pageIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            pageIndicator.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -4),
            pageControl.topAnchor.constraint(equalTo: indicatorContent.topAnchor),
            pageControl.bottomAnchor.constraint(equalTo: indicatorContent.bottomAnchor),
            pageControl.leadingAnchor.constraint(equalTo: indicatorContent.leadingAnchor, constant: glassPadding),
            pageControl.trailingAnchor.constraint(equalTo: indicatorContent.trailingAnchor, constant: -glassPadding),
            pageIndicator.heightAnchor.constraint(equalToConstant: Self.pageIndicatorHeight),
        ])

        storeSubscription = AwardsStore.shared.$awardsByUser
            .map { [subject] in ($0[subject.userId] ?? []).visible(to: subject.audience) }
            .removeDuplicates()
            .sink { [weak self] awards in
                self?.apply(awards)
            }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = collectionView.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        if layout.itemSize != size {
            layout.itemSize = size
            layout.invalidateLayout()
            collectionView.layoutIfNeeded()
            scrollToPage(currentIndex, animated: false)
        }
        if !didScrollToInitialPage {
            didScrollToInitialPage = true
            scrollToPage(currentIndex, animated: false)
            updateActivePage()
        }
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        for cell in collectionView.visibleCells.compactMap({ $0 as? AwardDetailPageCell }) {
            cell.bottomInset = pageAreaBottomInset
        }
    }

    private static let opaqueSheetBackground = UIColor { traits in
        let sheetTraits = UITraitCollection { mutable in
            mutable.userInterfaceStyle = traits.userInterfaceStyle
            mutable.accessibilityContrast = traits.accessibilityContrast
            mutable.userInterfaceLevel = .elevated
        }
        return UIColor.systemBackground.resolvedColor(with: sheetTraits)
    }

    private static let contentDetent = UISheetPresentationController.Detent.Identifier("awardContent")
    private static let pageIndicatorArea: CGFloat = 40
    private static let pageIndicatorHeight: CGFloat = 28

    private var pageAreaBottomInset: CGFloat {
        let dots: CGFloat = awardIds.count > 1 ? Self.pageIndicatorArea : 12
        return dots + view.safeAreaInsets.bottom
    }

    private func preferredSheetHeight(maximum: CGFloat) -> CGFloat {
        let width = view.bounds.width > 0
            ? view.bounds.width
            : (view.window?.bounds.width ?? navigationController?.view.bounds.width ?? 390)
        let content: CGFloat
        if let cached = measuredHeights[width] {
            content = cached
        } else {
            let measuringPage = AwardDetailPageView()
            content = awardIds.compactMap { awardsById[$0] }.map { award in
                measuringPage.configure(award, copyCount: copyCount(of: award), subject: subject, canPin: true)
                return measuringPage.fittingHeight(forWidth: width)
            }.max() ?? 0
            measuredHeights[width] = content
        }
        let dots: CGFloat = awardIds.count > 1 ? Self.pageIndicatorArea : 12
        return min(content + dots, maximum)
    }

    private func apply(_ awards: [UserAward]) {
        for award in awards where awardsById[award.id] != nil {
            awardsById[award.id] = award
        }
        for case let cell as AwardDetailPageCell in collectionView.visibleCells {
            guard let indexPath = collectionView.indexPath(for: cell) else { continue }
            configure(cell, at: indexPath)
        }
    }

    private func configure(_ cell: AwardDetailPageCell, at indexPath: IndexPath) {
        guard let award = awardsById[awardIds[indexPath.item]] else { return }
        cell.bottomInset = pageAreaBottomInset
        cell.pageView.configure(
            award,
            copyCount: copyCount(of: award),
            subject: subject,
            canPin: AwardsStore.shared.canPin(ownerId: subject.userId)
        )
        cell.pageView.isActive = indexPath.item == currentIndex
    }

    private func copyCount(of userAward: UserAward) -> Int {
        awardIds.compactMap { awardsById[$0] }.copyCount(of: userAward.award.id)
    }

    private func scrollToPage(_ index: Int, animated: Bool) {
        guard awardIds.indices.contains(index), collectionView.bounds.width > 0 else { return }
        collectionView.setContentOffset(
            CGPoint(x: CGFloat(index) * collectionView.bounds.width, y: 0),
            animated: animated
        )
    }

    private func updateActivePage() {
        for case let cell as AwardDetailPageCell in collectionView.visibleCells {
            guard let indexPath = collectionView.indexPath(for: cell) else { continue }
            cell.pageView.isActive = indexPath.item == currentIndex
        }
    }

    @objc private func pageControlChanged() {
        scrollToPage(pageControl.currentPage, animated: true)
    }

    private func nearestPage(in scrollView: UIScrollView) -> Int {
        let index = Int((scrollView.contentOffset.x / scrollView.bounds.width).rounded())
        return min(max(index, 0), awardIds.count - 1)
    }

    private func pagesDidSettle() {
        guard didScrollToInitialPage, collectionView.bounds.width > 0 else { return }
        let index = nearestPage(in: collectionView)
        guard index != currentIndex else { return }
        currentIndex = index
        updateActivePage()
    }
}

extension AwardDetailViewController: UICollectionViewDataSource, UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        awardIds.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: AwardDetailPageCell.reuseIdentifier,
            for: indexPath
        ) as! AwardDetailPageCell
        configure(cell, at: indexPath)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        (cell as? AwardDetailPageCell)?.pageView.isActive = false
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === collectionView, scrollView.bounds.width > 0, didScrollToInitialPage else { return }
        let index = nearestPage(in: scrollView)
        guard index != pageControl.currentPage else { return }
        pageControl.currentPage = index
        HapticManager.shared.selection()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView === collectionView else { return }
        pagesDidSettle()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard scrollView === collectionView, !decelerate else { return }
        pagesDidSettle()
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        guard scrollView === collectionView else { return }
        pagesDidSettle()
    }
}

private final class AwardDetailPageCell: UICollectionViewCell {
    static let reuseIdentifier = "AwardDetailPageCell"

    let pageView = AwardDetailPageView()
    private let scrollView = UIScrollView()

    var bottomInset: CGFloat = 0 {
        didSet {
            scrollView.contentInset.bottom = bottomInset
            scrollView.verticalScrollIndicatorInsets.bottom = bottomInset
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.alwaysBounceVertical = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(scrollView)

        pageView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(pageView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: contentView.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            pageView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            pageView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            pageView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            pageView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            pageView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        scrollView.contentOffset = .zero
        pageView.isActive = false
    }
}

final class AwardDetailPageView: UIView {
    static let headerHeight: CGFloat = 250
    private static let stickerSide: CGFloat = 164

    var isActive = false {
        didSet {
            guard isActive != oldValue else { return }
            stickerView.isPlaybackActive = isActive
            backdropView.areEffectsActive = isActive
        }
    }

    private let backdropView = AwardBackdropView()
    private let stickerView = AwardStickerView()
    private let titleLabel = UILabel()
    private let summaryLabel = UILabel()
    private let contentStack = UIStackView()
    private let factsCard = AwardDetailCard()
    private let reasonsHeader = AwardDetailCaption(isHeader: true)
    private let reasonsCard = AwardDetailCard()
    private let cardActionView = AwardDetailActionButtons()
    private let actionsView = AwardDetailActionButtons()
    private let actionsFooter = AwardDetailCaption(isHeader: false)

    private var userAward: UserAward?
    private var subject: AwardsSubject?

    override init(frame: CGRect) {
        super.init(frame: frame)
        stickerView.playback = .loop
        stickerView.isPlaybackActive = false
        backdropView.areEffectsActive = false

        backdropView.translatesAutoresizingMaskIntoConstraints = false
        stickerView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(backdropView)
        addSubview(stickerView)

        titleLabel.font = .preferredFont(forTextStyle: .title2).bold()
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0

        summaryLabel.font = .preferredFont(forTextStyle: .body)
        summaryLabel.adjustsFontForContentSizeCategory = true
        summaryLabel.textColor = .secondaryLabel
        summaryLabel.textAlignment = .center
        summaryLabel.numberOfLines = 0

        contentStack.axis = .vertical
        contentStack.spacing = 8
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(titleLabel)
        contentStack.addArrangedSubview(summaryLabel)
        contentStack.setCustomSpacing(24, after: summaryLabel)
        contentStack.addArrangedSubview(factsCard)
        contentStack.setCustomSpacing(24, after: factsCard)
        contentStack.addArrangedSubview(reasonsHeader)
        contentStack.setCustomSpacing(6, after: reasonsHeader)
        contentStack.addArrangedSubview(reasonsCard)
        contentStack.setCustomSpacing(24, after: reasonsCard)
        contentStack.addArrangedSubview(cardActionView)
        contentStack.setCustomSpacing(10, after: cardActionView)
        contentStack.addArrangedSubview(actionsView)
        contentStack.setCustomSpacing(10, after: actionsView)
        contentStack.addArrangedSubview(actionsFooter)
        addSubview(contentStack)

        NSLayoutConstraint.activate([
            backdropView.topAnchor.constraint(equalTo: topAnchor),
            backdropView.leadingAnchor.constraint(equalTo: leadingAnchor),
            backdropView.trailingAnchor.constraint(equalTo: trailingAnchor),
            backdropView.heightAnchor.constraint(equalToConstant: Self.headerHeight),

            stickerView.centerXAnchor.constraint(equalTo: backdropView.centerXAnchor),
            stickerView.centerYAnchor.constraint(equalTo: backdropView.centerYAnchor, constant: 10),
            stickerView.widthAnchor.constraint(equalToConstant: Self.stickerSide),
            stickerView.heightAnchor.constraint(equalToConstant: Self.stickerSide),

            contentStack.topAnchor.constraint(equalTo: backdropView.bottomAnchor, constant: 20),
            contentStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            contentStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
            contentStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(_ userAward: UserAward, copyCount: Int, subject: AwardsSubject, canPin: Bool) {
        self.userAward = userAward
        self.subject = subject
        let award = userAward.award

        backdropView.configure(tier: award.tier, backdrop: userAward.backdrop, placement: .header)
        stickerView.setSticker(award.sticker)
        titleLabel.text = award.title
        summaryLabel.text = award.summary

        factsCard.setRows(Self.facts(for: userAward, copyCount: copyCount, audience: subject.audience).map { fact in
            AwardDetailFactRow(title: fact.title, value: fact.value, valueColor: fact.valueColor)
        })

        let reasonRows = userAward.grants.compactMap { grant -> UIView? in
            guard let reason = grant.reason else { return nil }
            return AwardDetailReasonRow(reason: reason, date: grant.date)
        }
        reasonsHeader.text = "За что"
        reasonsHeader.isHidden = reasonRows.isEmpty
        reasonsCard.isHidden = reasonRows.isEmpty
        reasonsCard.setRows(reasonRows)

        configureOwnerActions(for: userAward, subject: subject, canPin: canPin)

        accessibilityElements = [titleLabel, summaryLabel, factsCard, reasonsHeader, reasonsCard, cardActionView, actionsView, actionsFooter]
    }

    func fittingHeight(forWidth width: CGFloat) -> CGFloat {
        let size = systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        return ceil(size.height)
    }

    private func configureOwnerActions(for userAward: UserAward, subject: AwardsSubject, canPin: Bool) {
        guard subject.audience == .owner else {
            actionsView.isHidden = true
            actionsFooter.isHidden = true
            actionsView.setActions([])
            cardActionView.isHidden = true
            cardActionView.setActions([])
            return
        }
        actionsView.isHidden = false
        actionsFooter.isHidden = false
        cardActionView.isHidden = false

        let pinAction = AwardDetailActionButtons.Action(
            title: userAward.isPinned ? "Открепить" : "Закрепить",
            accessibilityLabel: userAward.isPinned ? "Открепить" : "Закрепить в профиле",
            symbol: userAward.isPinned ? "pin.slash" : "pin",
            isEnabled: userAward.isPinned || canPin
        ) { [weak self] in
            self?.perform { try await AwardsStore.shared.setPinned(!userAward.isPinned, userAwardId: userAward.id, ownerId: subject.userId) }
        }
        let hideAction = AwardDetailActionButtons.Action(
            title: userAward.isHidden ? "Показать" : "Скрыть",
            accessibilityLabel: userAward.isHidden ? "Показать в профиле" : "Скрыть из профиля",
            symbol: userAward.isHidden ? "eye" : "eye.slash",
            isEnabled: true
        ) { [weak self] in
            self?.perform { try await AwardsStore.shared.setHidden(!userAward.isHidden, userAwardId: userAward.id, ownerId: subject.userId) }
        }
        let cardAction = AwardDetailActionButtons.Action(
            title: userAward.cardSticker != nil ? "Изменить на карточке" : "Наклеить на карточку",
            accessibilityLabel: userAward.cardSticker != nil ? "Изменить на карточке" : "Наклеить на карточку",
            symbol: "rectangle.on.rectangle.angled",
            isEnabled: !userAward.isHidden
        ) { [weak self] in
            HapticManager.shared.impact(.light)
            CardStickerEditorPresenter.present(adding: userAward.id, from: self)
        }
        cardActionView.setActions([cardAction])
        actionsView.setActions([pinAction, hideAction])

        if userAward.isHidden {
            actionsFooter.text = "Награда скрыта: её видите только вы, и на карточку её не наклеить."
        } else if !userAward.isPinned, !canPin {
            actionsFooter.text = "Закреплено уже \(AwardsStore.shared.pinLimit) — столько видно в профиле. Открепите одну, чтобы закрепить эту."
        }
    }

    private func perform(_ action: @escaping () async throws -> Void) {
        HapticManager.shared.impact(.light)
        Task { [weak self] in
            do {
                try await action()
            } catch {
                AwardsPresenter.showError(error, from: self)
            }
        }
    }

    private struct Fact {
        let title: String
        let value: String
        var valueColor: UIColor = .secondaryLabel
    }

    private static func facts(for userAward: UserAward, copyCount: Int, audience: AwardsSubject.Audience) -> [Fact] {
        let award = userAward.award
        var facts: [Fact] = []

        let tierColor = userAward.backdrop.map { UIColor(rgb: $0.edgeColor) } ?? .secondaryLabel
        facts.append(Fact(title: "Редкость", value: award.tier.title, valueColor: award.tier == .common ? .secondaryLabel : tierColor))

        if let serial = userAward.serialNumber {
            let value = award.editionSize.map { "\(serial) из \($0)" } ?? "\(serial)"
            facts.append(Fact(title: "Номер", value: value))
        }
        if copyCount > 1 {
            let owner = audience == .owner ? "у вас" : "у этого человека"
            facts.append(Fact(title: "Экземпляров", value: "\(copyCount) \(owner)"))
        }

        if userAward.grantCount > 1 {
            facts.append(Fact(title: "Получена", value: RussianPlural.counted(userAward.grantCount, "раз", "раза", "раз")))
            facts.append(Fact(title: "Последний раз", value: dateFormatter.string(from: userAward.lastGrantedAt)))
        } else {
            facts.append(Fact(title: "Получена", value: dateFormatter.string(from: userAward.lastGrantedAt)))
        }

        let holders = award.holdersCount
        if holders <= 1 {
            facts.append(Fact(title: "Есть у", value: audience == .owner ? "Только у вас" : "Только у этого человека"))
        } else {
            facts.append(Fact(title: "Есть у", value: RussianPlural.counted(holders, "человека", "человек", "человек")))
        }
        return facts
    }

    static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Formatters.ruLocale
        formatter.dateFormat = "d MMMM yyyy"
        return formatter
    }()
}

private final class AwardDetailCard: UIView {
    private let stack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        if #available(iOS 26.0, *) {
            backgroundColor = .tertiarySystemFill
            layer.cornerRadius = 26
        } else {
            backgroundColor = .secondarySystemGroupedBackground
            layer.cornerRadius = 16
        }
        layer.cornerCurve = .continuous
        clipsToBounds = true
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setRows(_ rows: [UIView]) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, row) in rows.enumerated() {
            stack.addArrangedSubview(row)
            if index < rows.count - 1 {
                stack.addArrangedSubview(AwardDetailSeparator())
            }
        }
        accessibilityElements = rows
    }
}

private final class AwardDetailSeparator: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        let line = UIView()
        line.backgroundColor = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: topAnchor),
            line.bottomAnchor.constraint(equalTo: bottomAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private final class AwardDetailFactRow: UIView {
    init(title: String, value: String, valueColor: UIColor) {
        super.init(frame: .zero)
        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = .preferredFont(forTextStyle: .body)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        let valueLabel = UILabel()
        valueLabel.text = value
        valueLabel.font = .preferredFont(forTextStyle: .body)
        valueLabel.adjustsFontForContentSizeCategory = true
        valueLabel.textColor = valueColor
        valueLabel.textAlignment = .right
        valueLabel.numberOfLines = 0

        let row = UIStackView(arrangedSubviews: [titleLabel, valueLabel])
        row.spacing = 12
        row.alignment = .firstBaseline
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
        ])

        isAccessibilityElement = true
        accessibilityLabel = title
        accessibilityValue = value
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private final class AwardDetailReasonRow: UIView {
    init(reason: AwardReason, date: Date) {
        super.init(frame: .zero)
        let style = Self.style(for: reason.kind)

        let iconBackground = UIView()
        iconBackground.backgroundColor = style.color
        iconBackground.layer.cornerRadius = 7
        iconBackground.layer.cornerCurve = .continuous
        iconBackground.translatesAutoresizingMaskIntoConstraints = false

        let icon = UIImageView(image: UIImage(systemName: style.symbol))
        icon.tintColor = .white
        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        icon.translatesAutoresizingMaskIntoConstraints = false
        iconBackground.addSubview(icon)

        let titleLabel = UILabel()
        titleLabel.text = reason.title
        titleLabel.font = .preferredFont(forTextStyle: .body)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0

        let subtitleLabel = UILabel()
        subtitleLabel.text = "\(style.caption) · \(AwardDetailPageView.dateFormatter.string(from: date))"
        subtitleLabel.font = .preferredFont(forTextStyle: .subheadline)
        subtitleLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.numberOfLines = 0

        let texts = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        texts.axis = .vertical
        texts.spacing = 2
        texts.translatesAutoresizingMaskIntoConstraints = false

        addSubview(iconBackground)
        addSubview(texts)
        NSLayoutConstraint.activate([
            iconBackground.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            iconBackground.topAnchor.constraint(equalTo: texts.topAnchor, constant: 1),
            iconBackground.widthAnchor.constraint(equalToConstant: 29),
            iconBackground.heightAnchor.constraint(equalToConstant: 29),
            icon.centerXAnchor.constraint(equalTo: iconBackground.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: iconBackground.centerYAnchor),

            texts.leadingAnchor.constraint(equalTo: iconBackground.trailingAnchor, constant: 12),
            texts.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            texts.topAnchor.constraint(equalTo: topAnchor, constant: 11),
            texts.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -11),
        ])

        isAccessibilityElement = true
        accessibilityLabel = "\(style.caption): \(reason.title)"
        accessibilityValue = AwardDetailPageView.dateFormatter.string(from: date)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static func style(for kind: AwardReason.Kind) -> (symbol: String, color: UIColor, caption: String) {
        switch kind {
        case .suggestion: ("lightbulb.fill", .systemYellow, "Идея реализована")
        case .bugReport: ("ladybug.fill", .systemGreen, "Баг исправлен")
        case .season: ("trophy.fill", .systemOrange, "Итоги сезона")
        case .event: ("star.fill", .systemBlue, "Событие")
        }
    }
}

private final class AwardDetailActionButtons: UIView {
    struct Action {
        let title: String
        let accessibilityLabel: String
        let symbol: String
        let isEnabled: Bool
        let handler: () -> Void
    }

    private let stack = UIStackView()
    private var buttons: [UIButton] = []
    private var actions: [Action] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setActions(_ actions: [Action]) {
        self.actions = actions
        while buttons.count < actions.count {
            let index = buttons.count
            let button = UIButton(configuration: Self.baseConfiguration(), primaryAction: UIAction { [weak self] _ in
                guard let self, self.actions.indices.contains(index) else { return }
                self.actions[index].handler()
            })
            buttons.append(button)
            stack.addArrangedSubview(button)
        }
        for (index, button) in buttons.enumerated() {
            guard actions.indices.contains(index) else {
                button.isHidden = true
                continue
            }
            let action = actions[index]
            button.isHidden = false
            var configuration = button.configuration ?? Self.baseConfiguration()
            configuration.title = action.title
            configuration.image = UIImage(systemName: action.symbol)
            button.configuration = configuration
            button.isEnabled = action.isEnabled
            button.accessibilityLabel = action.accessibilityLabel
        }
    }

    private static func baseConfiguration() -> UIButton.Configuration {
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) {
            configuration = .glass()
            configuration.symbolContentTransition = UISymbolContentTransition(.replace)
        } else {
            configuration = .gray()
            configuration.cornerStyle = .capsule
        }
        configuration.imagePadding = 6
        configuration.buttonSize = .large
        configuration.titleLineBreakMode = .byTruncatingTail
        return configuration
    }
}

private final class AwardDetailCaption: UIView {
    private let label = UILabel()

    var text: String? {
        get { label.text }
        set { label.text = newValue }
    }

    init(isHeader: Bool) {
        super.init(frame: .zero)
        label.font = .preferredFont(forTextStyle: .footnote)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor),
            label.bottomAnchor.constraint(equalTo: bottomAnchor),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
        ])
        isAccessibilityElement = true
        accessibilityTraits = isHeader ? .header : .staticText
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var accessibilityLabel: String? {
        get { label.text }
        set {}
    }
}

private extension UIFont {
    func bold() -> UIFont {
        guard let descriptor = fontDescriptor.withSymbolicTraits(.traitBold) else { return self }
        return UIFont(descriptor: descriptor, size: 0)
    }
}
