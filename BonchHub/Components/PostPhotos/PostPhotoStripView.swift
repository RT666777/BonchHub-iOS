import Combine
import SwiftUI
import UIKit

final class PostPhotoStripView: UIView {
    var onOpen: ((Int, ChatBubbleMediaView) -> Void)?
    var onPickLibrary: ((UIViewController) -> Void)?
    var onPickCamera: ((UIViewController) -> Void)?

    static let spacing: CGFloat = 8
    static let columns = PostPhoto.maxCount
    static let tileCornerRadius: CGFloat = 10

    nonisolated private enum Section { case main }
    nonisolated private enum Row: Hashable {
        case photo(UUID)
        case add
    }

    private var attachments: PostPhotoAttachments?
    private var subscription: AnyCancellable?
    private weak var frameRegistry: ThumbnailFrameRegistry?
    private var hiddenItemID: UUID?

    private let collectionView: UICollectionView
    private let layout = UICollectionViewFlowLayout()
    private var dataSource: UICollectionViewDiffableDataSource<Section, Row>!

    override init(frame: CGRect) {
        layout.minimumInteritemSpacing = Self.spacing
        layout.minimumLineSpacing = Self.spacing
        layout.sectionInset = .zero
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: frame)

        collectionView.backgroundColor = .clear
        collectionView.isScrollEnabled = false
        collectionView.clipsToBounds = false
        collectionView.delegate = self
        collectionView.dragDelegate = self
        collectionView.dropDelegate = self
        collectionView.dragInteractionEnabled = true
        collectionView.reorderingCadence = .immediate
        addSubview(collectionView)

        let photoRegistration = UICollectionView.CellRegistration<PhotoCell, UUID> { [weak self] cell, indexPath, id in
            guard let self, let item = self.attachments?.items.first(where: { $0.id == id }) else { return }
            self.configure(cell, item: item, index: indexPath.item)
        }
        let addRegistration = UICollectionView.CellRegistration<AddCell, Row> { [weak self] cell, _, _ in
            self?.configure(cell)
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, row in
            switch row {
            case let .photo(id):
                return collectionView.dequeueConfiguredReusableCell(using: photoRegistration, for: indexPath, item: id)
            case .add:
                return collectionView.dequeueConfiguredReusableCell(using: addRegistration, for: indexPath, item: row)
            }
        }
        dataSource.reorderingHandlers.canReorderItem = { [weak self] row in
            guard case let .photo(id) = row else { return false }
            return self?.attachments?.items.first(where: { $0.id == id })?.state != .preparing
        }
        dataSource.reorderingHandlers.didReorder = { [weak self] transaction in
            guard let self, let attachments = self.attachments else { return }
            let order = transaction.finalSnapshot.itemIdentifiers.compactMap { row -> UUID? in
                guard case let .photo(id) = row else { return nil }
                return id
            }
            for (destination, id) in order.enumerated() {
                guard let source = attachments.items.firstIndex(where: { $0.id == id }), source != destination else { continue }
                attachments.move(from: source, to: destination)
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func bind(to attachments: PostPhotoAttachments, frameRegistry: ThumbnailFrameRegistry) {
        self.frameRegistry = frameRegistry
        guard self.attachments !== attachments else { return }
        self.attachments = attachments
        subscription = attachments.$items
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, let attachments = self.attachments else { return }
                self.apply(attachments.items)
            }
        apply(attachments.items, animated: false)
    }

    func setHiddenItem(_ id: UUID?) {
        guard hiddenItemID != id else { return }
        hiddenItemID = id
        for case let cell as PhotoCell in collectionView.visibleCells {
            cell.mediaView.alpha = cell.itemID == id ? 0.01 : 1
        }
    }

    private func apply(_ items: [PostPhotoAttachments.Item], animated: Bool = true) {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()
        snapshot.appendSections([.main])
        snapshot.appendItems(items.map { .photo($0.id) })
        if items.count < PostPhoto.maxCount {
            snapshot.appendItems([.add])
        }
        let existing = Set(dataSource.snapshot().itemIdentifiers)
        snapshot.reconfigureItems(snapshot.itemIdentifiers.filter { existing.contains($0) })
        dataSource.apply(snapshot, animatingDifferences: animated && window != nil)
        registerThumbnailFrames()
    }

    private func registerThumbnailFrames() {
        guard let frameRegistry, let attachments else { return }
        for case let cell as PhotoCell in collectionView.visibleCells {
            guard let index = attachments.items.firstIndex(where: { $0.id == cell.itemID }) else { continue }
            frameRegistry.register(cell.mediaView, at: index)
        }
    }

    private func configure(_ cell: PhotoCell, item: PostPhotoAttachments.Item, index: Int) {
        let count = attachments?.items.count ?? 0
        cell.configure(item: item, index: index, count: count)
        cell.mediaView.alpha = item.id == hiddenItemID ? 0.01 : 1
        frameRegistry?.register(cell.mediaView, at: index)

        cell.onRemove = { [weak self] in
            guard let self else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            self.attachments?.remove(item.id)
            UIAccessibility.post(notification: .announcement, argument: "Фото убрано")
        }
        cell.onRetry = { [weak self] in
            self?.attachments?.retry(item.id)
        }
        cell.onOpen = { [weak self, weak cell] in
            guard let self, let cell,
                  let index = self.attachments?.items.firstIndex(where: { $0.id == item.id }) else { return }
            self.onOpen?(index, cell.mediaView)
        }
        cell.accessibilityCustomActions = accessibilityActions(for: item.id)
    }

    private func configure(_ cell: AddCell) {
        let remaining = attachments?.remainingSlots ?? PostPhoto.maxCount
        cell.configure(
            remaining: remaining,
            acceptsVideos: attachments?.acceptsVideos == true,
            menu: pickMenu(),
            primaryAction: PhotoAttachmentPicker.isCameraAvailable
                ? nil
                : UIAction { [weak self] _ in self?.pick(camera: false) }
        )
    }

    private func pickMenu() -> UIMenu? {
        guard PhotoAttachmentPicker.isCameraAvailable else { return nil }
        let videos = attachments?.acceptsVideos == true
        return UIMenu(children: [
            UIAction(title: videos ? "Фото или видео" : "Выбрать фото", image: UIImage(systemName: "photo.on.rectangle")) { [weak self] _ in
                self?.pick(camera: false)
            }.keepingVisibleImage(),
            UIAction(title: videos ? "Снять фото или видео" : "Снять фото", image: UIImage(systemName: "camera")) { [weak self] _ in
                self?.pick(camera: true)
            }.keepingVisibleImage()
        ])
    }

    private func pick(camera: Bool) {
        let presenter = sequence(first: self as UIResponder, next: \.next)
            .first { $0 is UIViewController } as? UIViewController
        guard let presenter else { return }
        if camera {
            onPickCamera?(presenter)
        } else {
            onPickLibrary?(presenter)
        }
    }

    private func accessibilityActions(for id: UUID) -> [UIAccessibilityCustomAction] {
        guard let attachments, let index = attachments.items.firstIndex(where: { $0.id == id }) else { return [] }
        var actions: [UIAccessibilityCustomAction] = []
        if index > 0 {
            actions.append(UIAccessibilityCustomAction(name: "Переместить раньше") { [weak self] _ in
                self?.attachments?.move(from: index, to: index - 1)
                return true
            })
        }
        if index < attachments.items.count - 1 {
            actions.append(UIAccessibilityCustomAction(name: "Переместить позже") { [weak self] _ in
                self?.attachments?.move(from: index, to: index + 1)
                return true
            })
        }
        actions.append(UIAccessibilityCustomAction(name: "Убрать") { [weak self] _ in
            self?.attachments?.remove(id)
            return true
        })
        return actions
    }

    static func tileSide(for width: CGFloat) -> CGFloat {
        floor((width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        collectionView.frame = bounds
        let side = Self.tileSide(for: bounds.width)
        if layout.itemSize.width != side {
            layout.itemSize = CGSize(width: side, height: side)
            layout.invalidateLayout()
        }
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: Self.tileSide(for: size.width))
    }
}

extension PostPhotoStripView: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        false
    }
}

extension PostPhotoStripView: UICollectionViewDragDelegate {
    func collectionView(
        _ collectionView: UICollectionView,
        itemsForBeginning session: UIDragSession,
        at indexPath: IndexPath
    ) -> [UIDragItem] {
        guard let row = dataSource.itemIdentifier(for: indexPath),
              dataSource.reorderingHandlers.canReorderItem?(row) == true else {
            return []
        }
        let item = UIDragItem(itemProvider: NSItemProvider())
        item.localObject = row
        return [item]
    }

    func collectionView(_ collectionView: UICollectionView, dragSessionIsRestrictedToDraggingApplication session: UIDragSession) -> Bool {
        true
    }

    func collectionView(_ collectionView: UICollectionView, dragPreviewParametersForItemAt indexPath: IndexPath) -> UIDragPreviewParameters? {
        previewParameters(at: indexPath)
    }
}

extension PostPhotoStripView: UICollectionViewDropDelegate {
    func collectionView(
        _ collectionView: UICollectionView,
        dropSessionDidUpdate session: UIDropSession,
        withDestinationIndexPath destinationIndexPath: IndexPath?
    ) -> UICollectionViewDropProposal {
        let placedCount = attachments?.items.filter { $0.state != .preparing }.count ?? 0
        guard session.localDragSession != nil,
              let destinationIndexPath, destinationIndexPath.item < placedCount else {
            return UICollectionViewDropProposal(operation: .forbidden)
        }
        return UICollectionViewDropProposal(operation: .move, intent: .insertAtDestinationIndexPath)
    }

    func collectionView(_ collectionView: UICollectionView, performDropWith coordinator: UICollectionViewDropCoordinator) {
    }

    func collectionView(_ collectionView: UICollectionView, dropPreviewParametersForItemAt indexPath: IndexPath) -> UIDragPreviewParameters? {
        previewParameters(at: indexPath)
    }

    private func previewParameters(at indexPath: IndexPath) -> UIDragPreviewParameters? {
        guard let cell = collectionView.cellForItem(at: indexPath) else { return nil }
        let parameters = UIDragPreviewParameters()
        parameters.visiblePath = UIBezierPath(
            roundedRect: cell.bounds,
            cornerRadius: Self.tileCornerRadius
        )
        parameters.backgroundColor = .clear
        return parameters
    }
}

private final class PhotoCell: UICollectionViewCell {
    let mediaView = ChatBubbleMediaView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let failedButton = UIButton(type: .system)
    private let removeButton = UIButton(type: .system)

    private(set) var itemID: UUID?
    var onRemove: (() -> Void)?
    var onRetry: (() -> Void)?
    var onOpen: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = .tertiarySystemFill
        contentView.layer.cornerRadius = PostPhotoStripView.tileCornerRadius
        contentView.layer.cornerCurve = .continuous
        contentView.clipsToBounds = true

        mediaView.onTap = { [weak self] in self?.onOpen?() }
        mediaView.isAccessibilityElement = false
        contentView.addSubview(mediaView)

        spinner.hidesWhenStopped = true
        contentView.addSubview(spinner)

        var failed = UIButton.Configuration.plain()
        failed.image = UIImage(
            systemName: "arrow.clockwise",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        )
        failed.baseForegroundColor = .white
        failed.background.backgroundColor = UIColor(white: 0, alpha: 0.45)
        failed.background.cornerRadius = 0
        failedButton.configuration = failed
        failedButton.addAction(UIAction { [weak self] _ in self?.onRetry?() }, for: .primaryActionTriggered)
        failedButton.isAccessibilityElement = false
        contentView.addSubview(failedButton)

        var remove = UIButton.Configuration.plain()
        remove.image = UIImage(
            systemName: "xmark.circle.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .regular)
                .applying(UIImage.SymbolConfiguration(paletteColors: [.white, UIColor(white: 0, alpha: 0.55)]))
        )
        remove.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 0, bottom: 0, trailing: 4)
        removeButton.configuration = remove
        removeButton.contentHorizontalAlignment = .trailing
        removeButton.contentVerticalAlignment = .top
        removeButton.addAction(UIAction { [weak self] _ in self?.onRemove?() }, for: .primaryActionTriggered)
        removeButton.isAccessibilityElement = false
        contentView.addSubview(removeButton)

        isAccessibilityElement = true
        accessibilityTraits = [.image, .button]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(item: PostPhotoAttachments.Item, index: Int, count: Int) {
        itemID = item.id
        let radius = PostPhotoStripView.tileCornerRadius
        if let media = item.media {
            mediaView.isHidden = false
            mediaView.configure(
                media: media,
                cornerRadii: ChatCornerRadii(topLeft: radius, topRight: radius, bottomLeft: radius, bottomRight: radius),
                imageProvider: ImageCacheService.shared
            )
        } else {
            mediaView.isHidden = true
        }

        let kind = item.media?.video == nil ? "Фото" : "Видео"
        let position = count > 1 ? "\(kind) \(index + 1) из \(count)" : kind
        switch item.state {
        case .preparing:
            spinner.startAnimating()
            failedButton.isHidden = true
            accessibilityLabel = "\(position), готовится"
            accessibilityHint = nil
        case .uploading:
            spinner.stopAnimating()
            failedButton.isHidden = true
            accessibilityLabel = "\(position), загружается"
            accessibilityHint = "Открыть на весь экран"
        case let .failed(message):
            spinner.stopAnimating()
            failedButton.isHidden = false
            accessibilityLabel = "\(position), не загрузилось. \(message)"
            accessibilityHint = "Повторить загрузку"
        case .ready:
            spinner.stopAnimating()
            failedButton.isHidden = true
            accessibilityLabel = index == 0 && count > 1 ? "\(position), главное" : position
            accessibilityHint = "Открыть на весь экран"
        }
    }

    override func accessibilityActivate() -> Bool {
        if !failedButton.isHidden {
            onRetry?()
        } else if !mediaView.isHidden {
            onOpen?()
        }
        return true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bounds = contentView.bounds
        mediaView.frame = bounds
        spinner.center = CGPoint(x: bounds.midX, y: bounds.midY)
        failedButton.frame = bounds
        let hit = min(44, bounds.width / 2)
        removeButton.frame = CGRect(x: bounds.width - hit, y: 0, width: hit, height: hit)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        mediaView.prepareForReuse()
        mediaView.onTap = { [weak self] in self?.onOpen?() }
        itemID = nil
        onRemove = nil
        onRetry = nil
        onOpen = nil
    }
}

private final class AddCell: UICollectionViewCell {
    private let button = UIButton(type: .system)
    private var installedAction: UIAction?

    override init(frame: CGRect) {
        super.init(frame: frame)
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(
            systemName: "plus",
            withConfiguration: UIImage.SymbolConfiguration(textStyle: .title2, scale: .medium)
        )
        configuration.baseForegroundColor = .tintColor
        configuration.background.backgroundColor = .tertiarySystemFill
        configuration.background.cornerRadius = PostPhotoStripView.tileCornerRadius
        button.configuration = configuration
        button.accessibilityLabel = "Добавить фото"
        contentView.addSubview(button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(remaining: Int, acceptsVideos: Bool, menu: UIMenu?, primaryAction: UIAction?) {
        button.accessibilityLabel = acceptsVideos ? "Добавить фото или видео" : "Добавить фото"
        button.accessibilityValue = "Можно ещё \(remaining)"
        button.menu = menu
        button.showsMenuAsPrimaryAction = menu != nil
        if let installedAction {
            button.removeAction(installedAction, for: .primaryActionTriggered)
        }
        installedAction = primaryAction
        if let primaryAction {
            button.addAction(primaryAction, for: .primaryActionTriggered)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        button.frame = contentView.bounds
    }
}

struct PostPhotoStrip: UIViewRepresentable {
    @ObservedObject var attachments: PostPhotoAttachments
    @ObservedObject var gallery: PhotoGalleryPresentation
    let onPickLibrary: (UIViewController) -> Void
    let onPickCamera: (UIViewController) -> Void

    func makeUIView(context: Context) -> PostPhotoStripView {
        let view = PostPhotoStripView()
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ uiView: PostPhotoStripView, context: Context) {
        uiView.bind(to: attachments, frameRegistry: gallery.frames)
        uiView.onPickLibrary = onPickLibrary
        uiView.onPickCamera = onPickCamera
        let hiddenID = gallery.hiddenIndex.flatMap { index in
            attachments.items.indices.contains(index) ? attachments.items[index].id : nil
        }
        uiView.setHiddenItem(hiddenID)
        let gallery = gallery
        uiView.onOpen = { index, mediaView in
            gallery.open(
                at: index,
                image: mediaView.displayedImage,
                cornerRadius: PostPhotoStripView.tileCornerRadius
            )
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PostPhotoStripView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return CGSize(width: width, height: PostPhotoStripView.tileSide(for: width))
    }
}
