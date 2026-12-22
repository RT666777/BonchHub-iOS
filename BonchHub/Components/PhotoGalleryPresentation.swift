import Combine
import SwiftUI
import UIKit

@MainActor
final class PhotoGalleryPresentation: ObservableObject {
    @Published var isShowing = false
    @Published var selectedIndex = 0
    @Published var hiddenIndex: Int?

    let frames = ThumbnailFrameRegistry()
    let coordinator = PhotoTransitionCoordinator()

    func open(at index: Int, image: UIImage?, cornerRadius: CGFloat) {
        guard !isShowing else { return }
        selectedIndex = index

        guard let image, image.size.width > 0, image.size.height > 0,
              let fromFrame = frames.frame(at: index) else {
            hiddenIndex = nil
            isShowing = true
            return
        }

        let toFrame = FullScreenImageGeometry.fullscreenFrame(for: image.size)
        hiddenIndex = index
        coordinator.animateOpen(image: image, fromFrame: fromFrame, toFrame: toFrame, fromCornerRadius: cornerRadius) {
        }
        isShowing = true
    }

    fileprivate func didClose() {
        hiddenIndex = nil
        coordinator.cleanup()
    }

    func dismissImmediately() {
        guard isShowing else { return }
        isShowing = false
    }
}

private struct PhotoGalleryModifier: ViewModifier {
    @ObservedObject var presentation: PhotoGalleryPresentation
    let photos: [GalleryPhoto]
    let header: PhotoViewerHeader
    let makeReportContext: ((GalleryPhoto) -> ReportContext?)?

    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .transparentFullScreenOverlay(isPresented: $presentation.isShowing) { isShowing in
                FullScreenPhotoGallery(
                    photos: photos,
                    selectedIndex: $presentation.selectedIndex,
                    isShowing: isShowing,
                    hiddenPhotoIndex: $presentation.hiddenIndex,
                    thumbnailFrame: { [frames = presentation.frames] in frames.frame(at: $0) },
                    transitionCoordinator: presentation.coordinator,
                    makeReportContext: makeReportContext,
                    header: header
                )
            }
            .onChange(of: presentation.isShowing) { _, isShowing in
                if !isShowing { presentation.didClose() }
            }
            .onChange(of: presentation.selectedIndex) { _, index in
                guard presentation.isShowing, presentation.hiddenIndex != nil else { return }
                presentation.hiddenIndex = index
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { presentation.dismissImmediately() }
            }
    }
}

extension View {
    func photoGallery(
        _ presentation: PhotoGalleryPresentation,
        photos: [GalleryPhoto],
        header: PhotoViewerHeader = PhotoViewerHeader(),
        makeReportContext: ((GalleryPhoto) -> ReportContext?)? = nil
    ) -> some View {
        modifier(PhotoGalleryModifier(
            presentation: presentation,
            photos: photos,
            header: header,
            makeReportContext: makeReportContext
        ))
    }
}
