import AVFoundation
import UIKit

@MainActor
final class ChatPhotoSendPreviewController: UIViewController {
    private enum Layout {
        static let barButtonSide: CGFloat = 44
        static let sideInset: CGFloat = 16
        static let tileSide: CGFloat = 52
        static let tileSpacing: CGFloat = 6
        static let tileCornerRadius: CGFloat = 8
        static let selectedBorderWidth: CGFloat = 2
        static let stripBottomSpacing: CGFloat = 10
        static let composerKeyboardGap: CGFloat = 8
    }

    fileprivate enum ItemState {
        case preparing
        case ready(PreparedPhoto)
    }

    fileprivate struct Item {
        let id = UUID()
        var state: ItemState

        var photo: PreparedPhoto? {
            if case let .ready(photo) = state { return photo }
            return nil
        }
    }

    nonisolated private enum Section { case main }

    var onSend: (([PreparedPhoto], String) -> Void)?
    var onCancel: ((String) -> Void)?

    private let maximumCount: Int
    private let initialCaption: String
    private var items: [Item] = []
    private var selectedID: UUID?
    private var sendsWhenReady = false
    private var needsStripReloadAfterDrag = false
    private var hasFinished = false

    private let pagerLayout = UICollectionViewFlowLayout()
    private let pager: UICollectionView
    private var pagerDataSource: UICollectionViewDiffableDataSource<Section, UUID>!
    private let stripLayout = UICollectionViewFlowLayout()
    private let strip: UICollectionView
    private var stripDataSource: UICollectionViewDiffableDataSource<Section, UUID>!
    private let composerView = TelegramTextInputComposerView()
    private let titleLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private let removeButton = UIButton(type: .system)
    private let picker = PhotoAttachmentPicker()

    init(maximumCount: Int = UserMessagePhotoText.maximumPhotos, caption: String) {
        self.maximumCount = maximumCount
        self.initialCaption = caption
        pagerLayout.scrollDirection = .horizontal
        pagerLayout.minimumLineSpacing = 0
        pagerLayout.minimumInteritemSpacing = 0
        pager = UICollectionView(frame: .zero, collectionViewLayout: pagerLayout)
        stripLayout.scrollDirection = .horizontal
        stripLayout.itemSize = CGSize(width: Layout.tileSide, height: Layout.tileSide)
        stripLayout.minimumLineSpacing = Layout.tileSpacing
        stripLayout.sectionInset = UIEdgeInsets(top: 0, left: Layout.sideInset, bottom: 0, right: Layout.sideInset)
        strip = UICollectionView(frame: .zero, collectionViewLayout: stripLayout)
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        overrideUserInterfaceStyle = .dark
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    func expect(_ count: Int) {
        let room = maximumCount - items.count
        guard count > 0, room > 0 else { return }
        let added = (0..<min(count, room)).map { _ in Item(state: .preparing) }
        items.append(contentsOf: added)
        select(added[0].id, animated: false)
        reloadData()
    }

    func deliver(_ photo: PreparedPhoto) {
        guard let index = items.firstIndex(where: { $0.photo == nil }) else { return }
        items[index].state = .ready(photo)
        reloadData()
        sendIfReady()
    }

    func fail(_ message: String) {
        guard let index = items.firstIndex(where: { $0.photo == nil }) else { return }
        let removedID = items.remove(at: index).id
        if items.isEmpty {
            finish(sending: false)
            return
        }
        if selectedID == removedID {
            select(items[min(index, items.count - 1)].id, animated: false)
        }
        reloadData()
        presentAlert(message)
        sendIfReady()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configurePager()
        configureStrip()
        configureBar()
        configureComposer()
        configurePicker()
        layout()
        reloadData()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let pageSize = pager.bounds.size
        guard pageSize.width > 0, pageSize.height > 0, pagerLayout.itemSize != pageSize else { return }
        pagerLayout.itemSize = pageSize
        pagerLayout.invalidateLayout()
        pager.layoutIfNeeded()
        scrollPagerToSelected(animated: false)
    }

    private func configurePager() {
        pager.backgroundColor = .clear
        pager.isPagingEnabled = true
        pager.showsHorizontalScrollIndicator = false
        pager.contentInsetAdjustmentBehavior = .never
        pager.delegate = self
        let registration = UICollectionView.CellRegistration<PageCell, UUID> { [weak self] cell, indexPath, id in
            guard let self, let item = self.items.first(where: { $0.id == id }) else { return }
            cell.configure(photo: item.photo, index: indexPath.item, count: self.items.count)
        }
        pagerDataSource = UICollectionViewDiffableDataSource(collectionView: pager) { collectionView, indexPath, id in
            collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: id)
        }
    }

    private func configureStrip() {
        strip.backgroundColor = .clear
        strip.showsHorizontalScrollIndicator = false
        strip.clipsToBounds = false
        strip.delegate = self
        strip.dragDelegate = self
        strip.dropDelegate = self
        strip.dragInteractionEnabled = true
        strip.reorderingCadence = .immediate
        let registration = UICollectionView.CellRegistration<TileCell, UUID> { [weak self] cell, indexPath, id in
            guard let self, let item = self.items.first(where: { $0.id == id }) else { return }
            cell.configure(
                photo: item.photo,
                isSelected: id == self.selectedID,
                index: indexPath.item,
                count: self.items.count
            )
            cell.accessibilityCustomActions = self.tileAccessibilityActions(for: id)
        }
        stripDataSource = UICollectionViewDiffableDataSource(collectionView: strip) { collectionView, indexPath, id in
            collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: id)
        }
        stripDataSource.reorderingHandlers.canReorderItem = { [weak self] _ in
            (self?.items.count ?? 0) > 1
        }
        stripDataSource.reorderingHandlers.didReorder = { [weak self] transaction in
            guard let self else { return }
            let order = transaction.finalSnapshot.itemIdentifiers
            self.items = order.compactMap { id in self.items.first { $0.id == id } }
            self.reloadPager()
            self.updateBar()
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    private func configureBar() {
        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.textColor = .white
        titleLabel.textAlignment = .center
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.accessibilityTraits = .header

        configureBarButton(closeButton, systemImage: "xmark", label: "Отмена")
        closeButton.addAction(UIAction { [weak self] _ in
            self?.finish(sending: false)
        }, for: .touchUpInside)

        configureBarButton(removeButton, systemImage: "trash", label: "Убрать фото")
        removeButton.addAction(UIAction { [weak self] _ in
            self?.removeSelected()
        }, for: .touchUpInside)
    }

    private func configureBarButton(_ button: UIButton, systemImage: String, label: String) {
        var configuration = GlassStyling.floatingButtonConfiguration()
        if #unavailable(iOS 26.0) {
            configuration = .filled()
            configuration.baseBackgroundColor = UIColor(white: 1, alpha: 0.16)
        }
        configuration.image = UIImage(
            systemName: systemImage,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        )
        configuration.baseForegroundColor = .white
        configuration.cornerStyle = .capsule
        button.configuration = configuration
        button.accessibilityLabel = label
    }

    private func configureComposer() {
        composerView.hasAttachment = true
        composerView.leadingControl = TelegramTextInputComposerView.LeadingControl(
            image: UIImage(named: "TelegramInputAttachment"),
            accessibilityLabel: "Добавить фото",
            isOn: false
        )
        composerView.leadingControlMenu = addPhotoMenu()
        composerView.onLeadingControlTap = { [weak self] in
            self?.presentAlert("В одном сообщении — не больше \(self?.maximumCount ?? 10) фото.")
        }
        composerView.onSend = { [weak self] in
            self?.send()
        }
        composerView.apply(text: initialCaption, placeholder: "Подпись", isEditing: false)
    }

    private func configurePicker() {
        picker.allowsVideos = true
        picker.onPreparing = { [weak self] count in
            self?.expect(count)
        }
        picker.onPicked = { [weak self] photo in
            self?.deliver(photo)
        }
        picker.onFailure = { [weak self] message in
            self?.fail(message)
        }
    }

    private func layout() {
        let bar = UIView()
        for subview in [pager, strip, composerView, bar] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        for subview in [removeButton, titleLabel, closeButton] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            bar.addSubview(subview)
        }
        view.keyboardLayoutGuide.followsUndockedKeyboard = true

        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
            bar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: Layout.sideInset),
            bar.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -Layout.sideInset),
            bar.heightAnchor.constraint(equalToConstant: Layout.barButtonSide),

            removeButton.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            removeButton.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            removeButton.widthAnchor.constraint(equalToConstant: Layout.barButtonSide),
            removeButton.heightAnchor.constraint(equalToConstant: Layout.barButtonSide),

            closeButton.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            closeButton.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: Layout.barButtonSide),
            closeButton.heightAnchor.constraint(equalToConstant: Layout.barButtonSide),

            titleLabel.centerXAnchor.constraint(equalTo: bar.centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: removeButton.trailingAnchor, constant: 8),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: closeButton.leadingAnchor, constant: -8),

            pager.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 8),
            pager.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pager.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pager.bottomAnchor.constraint(equalTo: strip.topAnchor, constant: -Layout.stripBottomSpacing),

            strip.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            strip.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            strip.heightAnchor.constraint(equalToConstant: Layout.tileSide),
            strip.bottomAnchor.constraint(equalTo: composerView.topAnchor, constant: -Layout.stripBottomSpacing),

            composerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            composerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            composerView.bottomAnchor.constraint(
                equalTo: view.keyboardLayoutGuide.topAnchor,
                constant: -Layout.composerKeyboardGap
            )
        ])
    }

    private func reloadData() {
        guard isViewLoaded else { return }
        reloadPager()
        updateBar()

        guard !strip.hasActiveDrag else {
            needsStripReloadAfterDrag = true
            return
        }
        needsStripReloadAfterDrag = false
        let ids = items.map(\.id)
        var stripSnapshot = NSDiffableDataSourceSnapshot<Section, UUID>()
        stripSnapshot.appendSections([.main])
        stripSnapshot.appendItems(ids)
        stripSnapshot.reconfigureItems(ids)
        stripDataSource.apply(stripSnapshot, animatingDifferences: true)
    }

    private func reloadPager() {
        guard isViewLoaded else { return }
        let ids = items.map(\.id)
        var pagerSnapshot = NSDiffableDataSourceSnapshot<Section, UUID>()
        pagerSnapshot.appendSections([.main])
        pagerSnapshot.appendItems(ids)
        pagerSnapshot.reconfigureItems(ids)
        pagerDataSource.apply(pagerSnapshot, animatingDifferences: false) { [weak self] in
            self?.scrollPagerToSelected(animated: false)
        }
    }

    private func reconfigureStrip() {
        guard !strip.hasActiveDrag else { return }
        var snapshot = stripDataSource.snapshot()
        snapshot.reconfigureItems(snapshot.itemIdentifiers)
        stripDataSource.apply(snapshot, animatingDifferences: false)
    }

    private func updateBar() {
        let preparing = items.filter { $0.photo == nil }.count
        if sendsWhenReady, preparing > 0 {
            titleLabel.text = "Подготовка…"
        } else if items.count > 1, let index = selectedIndex {
            titleLabel.text = "\(index + 1) из \(items.count)"
        } else {
            titleLabel.text = items.first?.photo?.video == nil ? "Фото" : "Видео"
        }
        composerView.leadingControlMenu = items.count < maximumCount ? addPhotoMenu() : nil
        removeButton.isEnabled = !sendsWhenReady
    }

    private var selectedIndex: Int? {
        items.firstIndex { $0.id == selectedID }
    }

    private func select(_ id: UUID, animated: Bool) {
        guard selectedID != id else { return }
        selectedID = id
        guard isViewLoaded else { return }
        stopVideos()
        reconfigureStrip()
        if let indexPath = stripDataSource.indexPath(for: id) {
            strip.scrollToItem(at: indexPath, at: .centeredHorizontally, animated: animated)
        }
        updateBar()
    }

    private func scrollPagerToSelected(animated: Bool) {
        guard let index = selectedIndex, pager.bounds.width > 0,
              index < pager.numberOfItems(inSection: 0) else { return }
        pager.setContentOffset(CGPoint(x: CGFloat(index) * pager.bounds.width, y: 0), animated: animated)
    }

    private func removeSelected() {
        guard let index = selectedIndex else { return }
        let removed = items.remove(at: index).photo
        Self.discardVideoSource(of: removed)
        guard !items.isEmpty else {
            finish(sending: false)
            return
        }
        selectedID = items[min(index, items.count - 1)].id
        reloadData()
        UIAccessibility.post(notification: .announcement, argument: removed?.video == nil ? "Фото убрано" : "Видео убрано")
    }

    private func move(_ id: UUID, by offset: Int) {
        guard let source = items.firstIndex(where: { $0.id == id }) else { return }
        let destination = source + offset
        guard items.indices.contains(destination) else { return }
        items.swapAt(source, destination)
        reloadData()
    }

    private func tileAccessibilityActions(for id: UUID) -> [UIAccessibilityCustomAction] {
        var actions: [UIAccessibilityCustomAction] = []
        if items.first?.id != id {
            actions.append(UIAccessibilityCustomAction(name: "Переместить раньше") { [weak self] _ in
                self?.move(id, by: -1)
                return true
            })
        }
        if items.last?.id != id {
            actions.append(UIAccessibilityCustomAction(name: "Переместить позже") { [weak self] _ in
                self?.move(id, by: 1)
                return true
            })
        }
        actions.append(UIAccessibilityCustomAction(name: "Убрать") { [weak self] _ in
            guard let self else { return false }
            self.selectedID = id
            self.removeSelected()
            return true
        })
        return actions
    }

    private func addPhotoMenu() -> UIMenu {
        var actions: [UIMenuElement] = [
            UIAction(title: "Фото или видео", image: UIImage(systemName: "photo.on.rectangle")) { [weak self] _ in
                guard let self else { return }
                self.picker.selectionLimit = max(1, self.maximumCount - self.items.count)
                self.picker.presentLibrary(from: self)
            }.keepingVisibleImage()
        ]
        if PhotoAttachmentPicker.isCameraAvailable {
            actions.append(
                UIAction(title: "Снять фото или видео", image: UIImage(systemName: "camera")) { [weak self] _ in
                    guard let self else { return }
                    self.picker.presentCamera(from: self)
                }.keepingVisibleImage()
            )
        }
        return UIMenu(children: actions)
    }

    private func send() {
        guard !items.isEmpty else { return }
        sendsWhenReady = true
        composerView.textView.resignFirstResponder()
        updateBar()
        sendIfReady()
    }

    private func sendIfReady() {
        guard sendsWhenReady, !items.isEmpty, items.allSatisfy({ $0.photo != nil }) else { return }
        finish(sending: true)
    }

    private func stopVideos() {
        for case let cell as PageCell in pager.visibleCells {
            cell.stopVideo()
        }
    }

    private func finish(sending: Bool) {
        guard !hasFinished else { return }
        hasFinished = true
        stopVideos()
        GalleryVideoPlaybackScope.deactivateSound()
        let caption = composerView.textView.text ?? ""
        let photos = items.compactMap(\.photo)
        view.endEditing(true)
        dismiss(animated: true)
        if sending, !photos.isEmpty {
            onSend?(photos, caption)
        } else {
            photos.forEach(Self.discardVideoSource(of:))
            onCancel?(caption)
        }
    }

    private static func discardVideoSource(of photo: PreparedPhoto?) {
        guard let source = photo?.video?.sourceURL else { return }
        try? FileManager.default.removeItem(at: source)
    }

    private func presentAlert(_ message: String) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}

extension ChatPhotoSendPreviewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard collectionView === strip, let id = stripDataSource.itemIdentifier(for: indexPath) else { return }
        select(id, animated: true)
        scrollPagerToSelected(animated: true)
    }

    func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        (cell as? PageCell)?.stopVideo()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView === pager else { return }
        syncSelectionWithPager()
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        guard scrollView === pager else { return }
        syncSelectionWithPager()
    }

    private func syncSelectionWithPager() {
        guard pager.bounds.width > 0 else { return }
        let page = Int((pager.contentOffset.x / pager.bounds.width).rounded())
        guard items.indices.contains(page) else { return }
        select(items[page].id, animated: true)
    }
}

extension ChatPhotoSendPreviewController: UICollectionViewDragDelegate {
    func collectionView(
        _ collectionView: UICollectionView,
        itemsForBeginning session: UIDragSession,
        at indexPath: IndexPath
    ) -> [UIDragItem] {
        guard collectionView === strip, items.count > 1,
              let id = stripDataSource.itemIdentifier(for: indexPath) else {
            return []
        }
        let item = UIDragItem(itemProvider: NSItemProvider())
        item.localObject = id
        return [item]
    }

    func collectionView(_ collectionView: UICollectionView, dragSessionIsRestrictedToDraggingApplication session: UIDragSession) -> Bool {
        true
    }

    func collectionView(_ collectionView: UICollectionView, dragPreviewParametersForItemAt indexPath: IndexPath) -> UIDragPreviewParameters? {
        tilePreviewParameters(at: indexPath)
    }

    func collectionView(_ collectionView: UICollectionView, dragSessionDidEnd session: UIDragSession) {
        guard collectionView === strip else { return }
        if needsStripReloadAfterDrag {
            reloadData()
        } else {
            reconfigureStrip()
        }
    }
}

extension ChatPhotoSendPreviewController: UICollectionViewDropDelegate {
    func collectionView(
        _ collectionView: UICollectionView,
        dropSessionDidUpdate session: UIDropSession,
        withDestinationIndexPath destinationIndexPath: IndexPath?
    ) -> UICollectionViewDropProposal {
        guard session.localDragSession != nil, destinationIndexPath != nil else {
            return UICollectionViewDropProposal(operation: .forbidden)
        }
        return UICollectionViewDropProposal(operation: .move, intent: .insertAtDestinationIndexPath)
    }

    func collectionView(_ collectionView: UICollectionView, performDropWith coordinator: UICollectionViewDropCoordinator) {
    }

    func collectionView(_ collectionView: UICollectionView, dropPreviewParametersForItemAt indexPath: IndexPath) -> UIDragPreviewParameters? {
        tilePreviewParameters(at: indexPath)
    }

    private func tilePreviewParameters(at indexPath: IndexPath) -> UIDragPreviewParameters? {
        guard let cell = strip.cellForItem(at: indexPath) else { return nil }
        let parameters = UIDragPreviewParameters()
        parameters.visiblePath = UIBezierPath(roundedRect: cell.bounds, cornerRadius: Layout.tileCornerRadius)
        parameters.backgroundColor = .clear
        return parameters
    }
}

private final class PageCell: UICollectionViewCell {
    private let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private let videoView = ChatInlineVideoLayerView()
    private let playButton = UIButton(type: .custom)
    private let videoBadge = ChatVideoDurationBadge()
    private var video: PreparedVideoAttachment?
    private var player: AVPlayer?
    private var endObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        spinner.color = .white
        videoView.playerLayer.videoGravity = .resizeAspect
        contentView.addSubview(imageView)
        contentView.addSubview(videoView)
        contentView.addSubview(spinner)
        videoBadge.isHidden = true
        contentView.addSubview(videoBadge)

        var playConfiguration = GlassStyling.floatingButtonConfiguration()
        playConfiguration.image = UIImage(systemName: "play.fill")
        playConfiguration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 26, weight: .semibold)
        playConfiguration.baseForegroundColor = .white
        playConfiguration.cornerStyle = .capsule
        playButton.configuration = playConfiguration
        if GlassStyling.needsManualShadow {
            playButton.backgroundColor = UIColor(white: 0, alpha: 0.45)
            playButton.layer.cornerRadius = 32
        }
        playButton.alpha = 0
        playButton.isAccessibilityElement = false
        playButton.addTarget(self, action: #selector(togglePlayback), for: .touchUpInside)
        contentView.addSubview(playButton)
        contentView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(togglePlayback)))

        isAccessibilityElement = true
        accessibilityTraits = .image
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(photo: PreparedPhoto?, index: Int, count: Int) {
        imageView.image = photo?.displayImage
        if photo == nil {
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
        }
        if photo?.video?.sourceURL != video?.sourceURL {
            stopVideo()
        }
        video = photo?.video
        if let video {
            videoBadge.isHidden = false
            videoBadge.configure(text: ChatBubbleVideo.durationText(milliseconds: video.durationMs), isMuted: false)
        } else {
            videoBadge.isHidden = true
        }
        updatePlayButton()
        let kind = photo?.video == nil ? "Фото" : "Видео"
        let position = count > 1 ? "\(kind) \(index + 1) из \(count)" : kind
        accessibilityLabel = photo == nil ? "\(position), готовится" : position
        setNeedsLayout()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        stopVideo()
    }

    func stopVideo() {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        statusObservation = nil
        player?.pause()
        player = nil
        videoView.attach(nil, animated: false)
        updatePlayButton(animated: false)
    }

    private var isPlaying: Bool { player.map { $0.timeControlStatus != .paused } ?? false }

    @objc
    private func togglePlayback() {
        guard let video else { return }
        if let player {
            if isPlaying {
                player.pause()
            } else {
                if let item = player.currentItem, item.currentTime() >= item.duration {
                    player.seek(to: .zero)
                }
                player.play()
            }
        } else {
            GalleryVideoPlaybackScope.activateSound()
            let item = AVPlayerItem(url: video.sourceURL)
            let player = AVPlayer(playerItem: item)
            player.actionAtItemEnd = .pause
            endObserver = NotificationCenter.default.addObserver(
                forName: AVPlayerItem.didPlayToEndTimeNotification,
                object: item,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.updatePlayButton() }
            }
            statusObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] observed, _ in
                Task { @MainActor [weak self] in
                    guard let self, self.player === observed else { return }
                    self.updatePlayButton()
                }
            }
            self.player = player
            videoView.attach(player)
            player.play()
        }
        updatePlayButton()
    }

    private func updatePlayButton(animated: Bool = true) {
        let hidesControls = video == nil || isPlaying
        let alpha: CGFloat = hidesControls ? 0 : 1
        if playButton.alpha != alpha {
            UIView.animate(withDuration: animated ? 0.2 : 0, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.playButton.alpha = alpha
                self.playButton.transform = hidesControls ? CGAffineTransform(scaleX: 0.85, y: 0.85) : .identity
            }
        }
        playButton.isUserInteractionEnabled = !hidesControls
        videoBadge.isHidden = hidesControls
        accessibilityTraits = video == nil ? .image : [.button, .startsMediaSession]
        accessibilityHint = video == nil ? nil : (isPlaying ? "Остановить" : "Воспроизвести")
    }

    override func accessibilityActivate() -> Bool {
        guard video != nil else { return false }
        togglePlayback()
        return true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = contentView.bounds
        videoView.frame = contentView.bounds
        spinner.center = CGPoint(x: contentView.bounds.midX, y: contentView.bounds.midY)
        playButton.bounds = CGRect(x: 0, y: 0, width: 64, height: 64)
        playButton.center = spinner.center
        let picture = imageView.image.map { AVMakeRect(aspectRatio: $0.size, insideRect: contentView.bounds) }
            ?? contentView.bounds
        let badge = videoBadge.sizeThatFits(contentView.bounds.size)
        videoBadge.frame = CGRect(
            x: picture.minX + 8,
            y: picture.maxY - badge.height - 8,
            width: badge.width,
            height: badge.height
        )
    }
}

private final class TileCell: UICollectionViewCell {
    private let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let borderLayer = CAShapeLayer()
    private let videoGlyph = UIImageView(image: UIImage(
        systemName: "video.fill",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
    ))

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.layer.cornerRadius = 8
        contentView.layer.cornerCurve = .continuous
        contentView.clipsToBounds = true
        contentView.backgroundColor = UIColor(white: 1, alpha: 0.12)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        spinner.color = .white
        contentView.addSubview(imageView)
        contentView.addSubview(spinner)
        videoGlyph.tintColor = .white
        videoGlyph.layer.shadowColor = UIColor.black.cgColor
        videoGlyph.layer.shadowOpacity = 0.6
        videoGlyph.layer.shadowRadius = 2
        videoGlyph.layer.shadowOffset = .zero
        videoGlyph.isHidden = true
        contentView.addSubview(videoGlyph)
        borderLayer.fillColor = UIColor.clear.cgColor
        borderLayer.strokeColor = UIColor.white.cgColor
        borderLayer.lineWidth = 2
        layer.addSublayer(borderLayer)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(photo: PreparedPhoto?, isSelected: Bool, index: Int, count: Int) {
        imageView.image = photo?.displayImage
        if photo == nil {
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
        }
        borderLayer.isHidden = !isSelected
        videoGlyph.isHidden = photo?.video == nil
        accessibilityLabel = "\(photo?.video == nil ? "Фото" : "Видео") \(index + 1) из \(count)"
        accessibilityTraits = isSelected ? [.button, .selected] : .button
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = contentView.bounds
        spinner.center = CGPoint(x: contentView.bounds.midX, y: contentView.bounds.midY)
        let glyph = videoGlyph.intrinsicContentSize
        videoGlyph.frame = CGRect(x: 5, y: contentView.bounds.height - glyph.height - 4, width: glyph.width, height: glyph.height)
        borderLayer.frame = bounds
        borderLayer.path = UIBezierPath(
            roundedRect: bounds.insetBy(dx: 1, dy: 1),
            cornerRadius: 7
        ).cgPath
    }
}
