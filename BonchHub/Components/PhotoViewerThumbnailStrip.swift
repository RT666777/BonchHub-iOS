import SwiftUI
import UIKit

struct PhotoViewerThumbnailStrip: UIViewRepresentable {
    static let height: CGFloat = 44

    let photos: [GalleryPhoto]
    @Binding var selectedIndex: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(selectedIndex: $selectedIndex)
    }

    func makeUIView(context: Context) -> PhotoThumbnailStripView {
        let view = PhotoThumbnailStripView()
        view.onSelect = { [coordinator = context.coordinator] index in
            coordinator.selectedIndex.wrappedValue = index
        }
        return view
    }

    func updateUIView(_ view: PhotoThumbnailStripView, context: Context) {
        context.coordinator.selectedIndex = $selectedIndex
        view.update(photos: photos, selectedIndex: selectedIndex)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PhotoThumbnailStripView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? UIView.layoutFittingExpandedSize.width, height: Self.height)
    }

    final class Coordinator {
        var selectedIndex: Binding<Int>

        init(selectedIndex: Binding<Int>) {
            self.selectedIndex = selectedIndex
        }
    }
}

final class PhotoThumbnailStripView: UIView, UICollectionViewDataSource, UICollectionViewDelegate {
    var onSelect: ((Int) -> Void)?

    private let layout = PhotoThumbnailStripLayout()
    private lazy var collectionView: UICollectionView = {
        let view = UICollectionView(frame: .zero, collectionViewLayout: layout)
        view.backgroundColor = .clear
        view.showsHorizontalScrollIndicator = false
        view.contentInsetAdjustmentBehavior = .never
        view.decelerationRate = .fast
        view.dataSource = self
        view.delegate = self
        view.register(PhotoThumbnailStripCell.self, forCellWithReuseIdentifier: PhotoThumbnailStripCell.reuseIdentifier)
        return view
    }()

    private var photos: [GalleryPhoto] = []
    private var focusedIndex = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(collectionView)
        isAccessibilityElement = true
        accessibilityTraits = .adjustable
        accessibilityLabel = "Альбом"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(photos: [GalleryPhoto], selectedIndex: Int) {
        if photos.map(\.id) != self.photos.map(\.id) {
            self.photos = photos
            layout.aspectRatios = Array(repeating: 1, count: photos.count)
            collectionView.reloadData()
        }
        let isVideo = photos.indices.contains(selectedIndex) && photos[selectedIndex].video != nil
        accessibilityValue = "\(isVideo ? "Видео" : "Фото") \(selectedIndex + 1) из \(photos.count)"
        guard photos.indices.contains(selectedIndex), selectedIndex != focusedIndex else { return }
        focusedIndex = selectedIndex
        guard !collectionView.isTracking, !collectionView.isDecelerating else { return }
        scroll(to: selectedIndex, animated: window != nil)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard collectionView.frame != bounds else { return }
        collectionView.frame = bounds
        let inset = bounds.width / 2
        collectionView.contentInset = UIEdgeInsets(top: 0, left: inset, bottom: 0, right: inset)
        collectionView.layoutIfNeeded()
        scroll(to: focusedIndex, animated: false)
    }

    private func scroll(to index: Int, animated: Bool) {
        let offset = CGPoint(x: layout.contentOffsetX(focusing: index, boundsWidth: bounds.width), y: 0)
        collectionView.setContentOffset(offset, animated: animated)
    }

    override func accessibilityIncrement() {
        select(focusedIndex + 1)
    }

    override func accessibilityDecrement() {
        select(focusedIndex - 1)
    }

    private func select(_ index: Int) {
        guard photos.indices.contains(index) else { return }
        focusedIndex = index
        scroll(to: index, animated: true)
        onSelect?(index)
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        photos.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: PhotoThumbnailStripCell.reuseIdentifier,
            for: indexPath
        ) as! PhotoThumbnailStripCell
        let index = indexPath.item
        cell.show(url: photos[index].stripURL, isVideo: photos[index].video != nil) { [weak self] image in
            self?.didLoad(image, at: index)
        }
        return cell
    }

    private func didLoad(_ image: UIImage, at index: Int) {
        guard layout.aspectRatios.indices.contains(index), image.size.height > 0 else { return }
        let ratio = image.size.width / image.size.height
        guard layout.aspectRatios[index] != ratio else { return }
        layout.aspectRatios[index] = ratio
        layout.invalidateLayout()
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        select(indexPath.item)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView.isTracking || scrollView.isDecelerating else { return }
        let index = layout.nearestIndex(toContentOffsetX: scrollView.contentOffset.x, boundsWidth: scrollView.bounds.width)
        guard index != focusedIndex else { return }
        focusedIndex = index
        onSelect?(index)
    }
}

final class PhotoThumbnailStripLayout: UICollectionViewLayout {
    var aspectRatios: [CGFloat] = []

    private let collapsedWidth: CGFloat = 30
    private let spacing: CGFloat = 2
    private let focusGap: CGFloat = 6
    private let maxExpandedAspect: CGFloat = 2

    private var step: CGFloat { collapsedWidth + spacing }
    private var cache: [UICollectionViewLayoutAttributes] = []

    override var collectionViewContentSize: CGSize {
        let count = aspectRatios.count
        return CGSize(width: CGFloat(max(count - 1, 0)) * step, height: collectionView?.bounds.height ?? 0)
    }

    func contentOffsetX(focusing index: Int, boundsWidth: CGFloat) -> CGFloat {
        CGFloat(index) * step - boundsWidth / 2
    }

    func nearestIndex(toContentOffsetX offsetX: CGFloat, boundsWidth: CGFloat) -> Int {
        let position = (offsetX + boundsWidth / 2) / step
        return min(max(Int(position.rounded()), 0), max(aspectRatios.count - 1, 0))
    }

    override func prepare() {
        super.prepare()
        guard let collectionView else { cache = []; return }
        let count = aspectRatios.count
        let height = collectionView.bounds.height
        let position = (collectionView.contentOffset.x + collectionView.bounds.width / 2) / step

        var widths: [CGFloat] = []
        var origins: [CGFloat] = []
        var centers: [CGFloat] = []
        var cursor: CGFloat = 0
        for index in 0..<count {
            let focus = max(0, 1 - abs(position - CGFloat(index)))
            let expanded = min(max(height * aspectRatios[index], collapsedWidth), height * maxExpandedAspect)
            let width = collapsedWidth + focus * (expanded - collapsedWidth)
            let origin = cursor + focus * focusGap
            widths.append(width)
            origins.append(origin)
            centers.append(origin + width / 2)
            cursor = origin + width + focus * focusGap + spacing
        }

        var shift: CGFloat = 0
        if count > 0 {
            let lower = min(max(Int(position.rounded(.down)), 0), count - 1)
            let fraction = position - CGFloat(lower)
            let focusPoint: CGFloat
            if lower + 1 < count, fraction >= 0 {
                focusPoint = centers[lower] + fraction * (centers[lower + 1] - centers[lower])
            } else {
                focusPoint = centers[lower] + fraction * step
            }
            shift = position * step - focusPoint
        }

        cache = (0..<count).map { index in
            let attributes = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: index, section: 0))
            attributes.frame = CGRect(x: origins[index] + shift, y: 0, width: widths[index], height: height)
            return attributes
        }
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        cache.filter { $0.frame.intersects(rect) }
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        cache.indices.contains(indexPath.item) ? cache[indexPath.item] : nil
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        true
    }

    override func targetContentOffset(
        forProposedContentOffset proposedContentOffset: CGPoint,
        withScrollingVelocity velocity: CGPoint
    ) -> CGPoint {
        guard let collectionView else { return proposedContentOffset }
        let width = collectionView.bounds.width
        let index = nearestIndex(toContentOffsetX: proposedContentOffset.x, boundsWidth: width)
        return CGPoint(x: contentOffsetX(focusing: index, boundsWidth: width), y: proposedContentOffset.y)
    }
}

private final class PhotoThumbnailStripCell: UICollectionViewCell {
    static let reuseIdentifier = "PhotoThumbnailStripCell"

    private let imageView = UIImageView()
    private let videoGlyph = UIImageView(image: UIImage(
        systemName: "video.fill",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 8, weight: .semibold)
    ))
    private var loadTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.backgroundColor = UIColor(white: 1, alpha: 0.12)
        contentView.addSubview(imageView)
        videoGlyph.tintColor = .white
        videoGlyph.layer.shadowColor = UIColor.black.cgColor
        videoGlyph.layer.shadowOpacity = 0.6
        videoGlyph.layer.shadowRadius = 2
        videoGlyph.layer.shadowOffset = .zero
        videoGlyph.isHidden = true
        contentView.addSubview(videoGlyph)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = contentView.bounds
        let glyph = videoGlyph.intrinsicContentSize
        videoGlyph.frame = CGRect(x: 3, y: contentView.bounds.height - glyph.height - 3, width: glyph.width, height: glyph.height)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        loadTask?.cancel()
        loadTask = nil
        imageView.image = nil
    }

    func show(url: URL, isVideo: Bool, onLoad: @escaping (UIImage) -> Void) {
        loadTask?.cancel()
        videoGlyph.isHidden = !isVideo
        if let image = ImageCacheService.shared.memoryImage(for: url) {
            imageView.image = image
            onLoad(image)
            return
        }
        loadTask = Task { @MainActor [weak self] in
            guard let image = await ImageCacheService.shared.image(for: url), !Task.isCancelled else { return }
            self?.imageView.image = image
            onLoad(image)
        }
    }
}
