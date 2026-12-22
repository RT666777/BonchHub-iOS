import SwiftUI
import UIKit

final class PostPhotoMosaicView: UIView {
    var onOpen: ((Int, ChatBubbleMediaView) -> Void)?

    private var tiles: [ChatBubbleMediaView] = []
    private var photos: [PostPhoto] = []
    private var hiddenIndex: Int?
    private weak var frameRegistry: ThumbnailFrameRegistry?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(photos: [PostPhoto], hiddenIndex: Int?, frameRegistry: ThumbnailFrameRegistry) {
        self.frameRegistry = frameRegistry
        self.hiddenIndex = hiddenIndex
        let photos = Array(photos.prefix(PostPhoto.maxCount))
        if photos != self.photos {
            self.photos = photos
            rebuildTiles()
            setNeedsLayout()
        }
        for (index, tile) in tiles.enumerated() {
            tile.alpha = index == hiddenIndex ? 0.01 : 1
            frameRegistry.register(tile, at: index)
        }
    }

    static func height(for photos: [PostPhoto], width: CGFloat) -> CGFloat {
        PostPhotoMosaicGeometry.layout(aspects: aspects(of: photos), width: width).height
    }

    private static func aspects(of photos: [PostPhoto]) -> [CGFloat] {
        photos.map { $0.pixelSize.width / $0.pixelSize.height }
    }

    private func rebuildTiles() {
        tiles.forEach { $0.removeFromSuperview() }
        tiles = photos.indices.map { index in
            let tile = ChatBubbleMediaView()
            let kind = photos[index].video == nil ? "Фото" : "Видео"
            tile.accessibilityLabel = photos.count > 1 ? "\(kind) \(index + 1) из \(photos.count)" : kind
            tile.onTap = { [weak self, weak tile] in
                guard let self, let tile else { return }
                self.onOpen?(index, tile)
            }
            addSubview(tile)
            return tile
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let layout = PostPhotoMosaicGeometry.layout(aspects: Self.aspects(of: photos), width: bounds.width)
        for (index, tile) in tiles.enumerated() where layout.frames.indices.contains(index) {
            let frame = layout.frames[index]
            tile.frame = frame
            let radii = PostPhotoMosaicGeometry.cornerRadii(for: frame, in: CGSize(width: bounds.width, height: layout.height))
            tile.configure(
                media: photos[index].media(autoplays: photos.count == 1),
                cornerRadii: ChatCornerRadii(
                    topLeft: radii.topLeft,
                    topRight: radii.topRight,
                    bottomLeft: radii.bottomLeft,
                    bottomRight: radii.bottomRight
                ),
                imageProvider: ImageCacheService.shared
            )
        }
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: Self.height(for: photos, width: size.width))
    }
}

struct PostPhotoMosaic: UIViewRepresentable {
    let photos: [PostPhoto]
    @ObservedObject var gallery: PhotoGalleryPresentation

    func makeUIView(context: Context) -> PostPhotoMosaicView {
        let view = PostPhotoMosaicView()
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ uiView: PostPhotoMosaicView, context: Context) {
        let gallery = gallery
        uiView.configure(photos: photos, hiddenIndex: gallery.hiddenIndex, frameRegistry: gallery.frames)
        uiView.onOpen = { index, tile in
            let radii = tile.currentCornerRadii
            gallery.open(
                at: index,
                image: tile.displayedImage,
                cornerRadius: max(radii.topLeft, radii.topRight, radii.bottomLeft, radii.bottomRight)
            )
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PostPhotoMosaicView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return CGSize(width: width, height: PostPhotoMosaicView.height(for: photos, width: width))
    }
}

extension PostPhoto {
    var galleryPhoto: GalleryPhoto {
        GalleryPhoto(
            id: mediaKey,
            url: fullURL,
            thumbnailURL: previewURL,
            video: video.flatMap { video in
                video.bubbleVideo(autoplays: false).map { GalleryVideo(source: $0.source, durationMs: video.durationMs) }
            }
        )
    }
}
