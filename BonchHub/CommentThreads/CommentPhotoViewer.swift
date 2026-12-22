import SwiftUI
import UIKit

@MainActor
enum CommentPhotoViewer {
    static func present(
        image: UIImage,
        fullImageURL: URL,
        sourceView: ChatBubbleMediaView,
        from presenter: UIViewController
    ) {
        guard let window = sourceView.window else { return }
        let thumbnailFrame = sourceView.convert(sourceView.bounds, to: window)
        let radii = sourceView.currentCornerRadii
        let cornerRadius = max(radii.topLeft, radii.topRight, radii.bottomLeft, radii.bottomRight)

        let coordinator = PhotoTransitionCoordinator()
        let toFrame = FullScreenImageGeometry.fullscreenFrame(for: image.size)

        sourceView.alpha = 0.01
        coordinator.animateOpen(
            image: image,
            fromFrame: thumbnailFrame,
            toFrame: toFrame,
            fromCornerRadius: cornerRadius
        ) {}

        var host: UIViewController?
        let root = CommentPhotoViewerRoot(
            image: image,
            thumbnailFrame: thumbnailFrame,
            thumbnailCornerRadius: cornerRadius,
            coordinator: coordinator,
            fullImageURL: fullImageURL,
            setThumbnailHidden: { [weak sourceView] hidden in
                sourceView?.alpha = hidden ? 0.01 : 1
            },
            onClose: { [weak sourceView] in
                sourceView?.alpha = 1
                host?.dismiss(animated: false)
                coordinator.cleanup()
                host = nil
            }
        )
        let controller = PhotoViewerHost.makeController(rootView: root).container
        host = controller
        PhotoViewerHost.present(controller, from: presenter)
    }
}

struct CommentPhotoViewerRoot: View {
    let image: UIImage
    let thumbnailFrame: CGRect
    let thumbnailCornerRadius: CGFloat
    let coordinator: PhotoTransitionCoordinator
    let fullImageURL: URL
    let setThumbnailHidden: (Bool) -> Void
    let onClose: () -> Void

    @State private var isShowing = true
    @State private var isThumbnailHidden = true

    var body: some View {
        FullScreenImageViewer(
            image: image,
            thumbnailFrame: thumbnailFrame,
            thumbnailCornerRadius: thumbnailCornerRadius,
            isShowing: $isShowing,
            isThumbnailHidden: $isThumbnailHidden,
            transitionCoordinator: coordinator,
            fullImageLoader: { [fullImageURL] in
                await ImageCacheService.shared.image(for: fullImageURL)
            }
        )
        .onChange(of: isThumbnailHidden) { _, hidden in
            setThumbnailHidden(hidden)
        }
        .onChange(of: isShowing) { _, showing in
            if !showing { onClose() }
        }
    }
}
