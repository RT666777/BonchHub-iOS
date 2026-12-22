import SwiftUI
import UIKit

@MainActor
enum ChatAlbumViewer {
    static func present(
        photos: [GalleryPhoto],
        startIndex: Int,
        header: PhotoViewerHeader,
        caption: String?,
        thumbnail: @escaping (Int) -> ChatBubbleMediaView?,
        actions: [GalleryAction],
        from presenter: UIViewController
    ) {
        guard photos.indices.contains(startIndex) else { return }
        let coordinator = PhotoTransitionCoordinator()
        let hiding = ThumbnailHiding(thumbnail: thumbnail)

        var initiallyHidden: Int?
        if let source = thumbnail(startIndex),
           let window = source.window,
           let image = source.displayedImage,
           image.size.width > 0, image.size.height > 0 {
            let radii = source.currentCornerRadii
            coordinator.animateOpen(
                image: image,
                fromFrame: source.convert(source.bounds, to: window),
                toFrame: FullScreenImageGeometry.fullscreenFrame(for: image.size),
                fromCornerRadius: max(radii.topLeft, radii.topRight, radii.bottomLeft, radii.bottomRight)
            ) {}
            initiallyHidden = startIndex
            hiding.hide(startIndex)
        }

        var host: UIViewController?
        let root = ChatAlbumViewerRoot(
            photos: photos,
            startIndex: startIndex,
            initiallyHiddenIndex: initiallyHidden,
            coordinator: coordinator,
            header: header,
            caption: caption,
            actions: actions,
            thumbnailFrame: { index in
                guard let view = thumbnail(index), let window = view.window else { return nil }
                return view.convert(view.bounds, to: window)
            },
            setHiddenIndex: { hiding.hide($0) },
            onClose: {
                hiding.hide(nil)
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

@MainActor
private final class ThumbnailHiding {
    private let thumbnail: (Int) -> ChatBubbleMediaView?
    private weak var hiddenView: ChatBubbleMediaView?

    init(thumbnail: @escaping (Int) -> ChatBubbleMediaView?) {
        self.thumbnail = thumbnail
    }

    func hide(_ index: Int?) {
        hiddenView?.alpha = 1
        hiddenView = nil
        guard let index, let view = thumbnail(index) else { return }
        view.alpha = 0.01
        hiddenView = view
    }
}

struct ChatAlbumViewerRoot: View {
    let photos: [GalleryPhoto]
    let coordinator: PhotoTransitionCoordinator
    let header: PhotoViewerHeader
    let caption: String?
    let actions: [GalleryAction]
    let thumbnailFrame: (Int) -> CGRect?
    let setHiddenIndex: (Int?) -> Void
    let onClose: () -> Void

    @State private var selectedIndex: Int
    @State private var isShowing = true
    @State private var hiddenIndex: Int?
    @Environment(\.scenePhase) private var scenePhase

    init(
        photos: [GalleryPhoto],
        startIndex: Int,
        initiallyHiddenIndex: Int?,
        coordinator: PhotoTransitionCoordinator,
        header: PhotoViewerHeader,
        caption: String?,
        actions: [GalleryAction],
        thumbnailFrame: @escaping (Int) -> CGRect?,
        setHiddenIndex: @escaping (Int?) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.photos = photos
        self.coordinator = coordinator
        self.header = header
        self.caption = caption
        self.actions = actions
        self.thumbnailFrame = thumbnailFrame
        self.setHiddenIndex = setHiddenIndex
        self.onClose = onClose
        _selectedIndex = State(initialValue: startIndex)
        _hiddenIndex = State(initialValue: initiallyHiddenIndex)
    }

    var body: some View {
        FullScreenPhotoGallery(
            photos: photos,
            selectedIndex: $selectedIndex,
            isShowing: $isShowing,
            hiddenPhotoIndex: $hiddenIndex,
            thumbnailFrame: thumbnailFrame,
            transitionCoordinator: coordinator,
            actions: actions,
            header: header,
            caption: caption
        )
        .onChange(of: hiddenIndex) { _, index in
            setHiddenIndex(index)
        }
        .onChange(of: selectedIndex) { _, index in
            guard isShowing, hiddenIndex != nil else { return }
            hiddenIndex = index
        }
        .onChange(of: isShowing) { _, showing in
            if !showing { onClose() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { isShowing = false }
        }
    }
}
