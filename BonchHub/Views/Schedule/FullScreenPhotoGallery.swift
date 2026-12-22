import SwiftUI

struct GalleryPhoto: Identifiable, Equatable {
    let id: String
    let url: URL
    var thumbnailURL: URL? = nil
    var smallURL: URL? = nil
    var video: GalleryVideo? = nil

    var stripURL: URL { smallURL ?? thumbnailURL ?? url }
}

struct GalleryVideo: Equatable {
    let source: ChatVideoSource
    let durationMs: Int
}

struct FullScreenPhotoGallery: View {
    let photos: [GalleryPhoto]
    @Binding var selectedIndex: Int
    @Binding var isShowing: Bool
    @Binding var hiddenPhotoIndex: Int?
    let thumbnailFrame: (Int) -> CGRect?
    let transitionCoordinator: PhotoTransitionCoordinator
    var makeReportContext: ((GalleryPhoto) -> ReportContext?)? = nil
    var actions: [GalleryAction] = []
    var header = PhotoViewerHeader()
    var caption: String? = nil

    @State private var isDragging: Bool = false
    @State private var presentationState: Int = 0
    
    @State private var initialDragDirectionVertical = false
    @State private var dragStartOffset: CGSize = .zero
    @State private var hasInterruptedOpening: Bool = false
    @State private var zoomedIndices: Set<Int> = []
    @State private var displayedImages = DisplayedGalleryImages()
    @State private var activeReportContext: ReportContext?
    @State private var reportSuccessMessage = ""
    @State private var showReportSuccess = false
    @State private var chrome = PhotoViewerChromeState()
    @State private var afterClose = PhotoViewerAfterClose()
    @State private var videoPlayback = GalleryVideoPlayback()
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled

    var body: some View {
        PhotoViewerScaffold(
            header: header,
            index: selectedIndex,
            count: photos.count,
            chrome: chrome,
            actions: allActions,
            currentPhoto: currentPhoto,
            onClose: { then in dismissAnimated(then: then) }
        ) {
            photoPager
                .accessibilityAction(.escape) { dismissAnimated() }
        } accessory: {
            if hasAccessory {
                VStack(spacing: 10) {
                    if let caption {
                        PhotoViewerCaption(text: caption)
                    }
                    if currentPhoto?.video != nil {
                        GalleryVideoControls(playback: videoPlayback)
                    }
                    if photos.count > 1 {
                        PhotoViewerThumbnailStrip(photos: photos, selectedIndex: $selectedIndex)
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 8)
            }
        }
        .onAppear {
            GalleryVideoPlaybackScope.enter()
            startOpenAnimation()
        }
        .onChange(of: selectedIndex, initial: true) {
            videoPlayback.show(currentPhoto)
        }
        .onDisappear {
            videoPlayback.reset()
            GalleryVideoPlaybackScope.leave()
            let action = afterClose.action
            afterClose.action = nil
            action?()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            if isDragging {
                isDragging = false
                snapBack()
            }
        }
        .sheet(item: $activeReportContext) { context in
            ReportSheet(context: context) { _ in
                reportSuccessMessage = context.successMessage
                showReportSuccess = true
            }
        }
        .alert("Жалоба отправлена", isPresented: $showReportSuccess) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(reportSuccessMessage)
        }
    }

    private var hasAccessory: Bool {
        caption != nil || photos.count > 1 || currentPhoto?.video != nil
    }

    private var allActions: [GalleryAction] {
        guard let makeReportContext else { return actions }
        return actions + [
            GalleryAction(
                id: "report",
                systemImage: "exclamationmark.bubble",
                title: "Пожаловаться на фото",
                placement: .trailing,
                perform: { photo in
                    activeReportContext = makeReportContext(photo)
                    return .none
                }
            )
        ]
    }

    private var photoPager: some View {
        ZStack {
            PhotoPager(count: photos.count, selectedIndex: $selectedIndex, pageSize: hostBounds.size) { index in
                GalleryPhotoPage(
                    photo: photos[index],
                    isZoomed: zoomBinding(for: index),
                    displayedImages: displayedImages,
                    index: index,
                    videoPlayback: videoPlayback,
                    controlsVisible: chrome.isVisible,
                    onSingleTap: toggleChrome
                )
            }
            .background(Color.black)
            .opacity(presentationState == 2 ? 1 : 0)
            .allowsHitTesting(presentationState == 2)

        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { value in
                    if isZoomed { return }
                    if !isDragging && (abs(value.translation.height) > 4 || abs(value.translation.width) > 4) {
                        isDragging = true
                        let image = displayedImage(for: selectedIndex)
                        initialDragDirectionVertical = image != nil
                            && abs(value.translation.height) > abs(value.translation.width)

                        if initialDragDirectionVertical, let image {
                            dragStartOffset = value.translation
                            setChromeSuppressed(true)
                            videoPlayback.pauseForGesture()

                            if presentationState == 1 {
                                hasInterruptedOpening = true
                            }
                            transitionCoordinator.beginDrag(image: image, currentFrame: fullscreenFrame(for: image))
                            presentationState = 1
                        }
                    }
                    
                    if isDragging && initialDragDirectionVertical {
                        let safeTranslation = CGSize(
                            width: value.translation.width - dragStartOffset.width,
                            height: value.translation.height - dragStartOffset.height
                        )
                        
                        let distance = abs(safeTranslation.height)
                        let progress = min(1.0, distance / 600.0)
                        let scale = max(0.85, 1.0 - progress * 0.15)
                        
                        transitionCoordinator.updateDrag(
                            translation: safeTranslation,
                            scale: scale,
                            backgroundAlpha: max(0, 1.0 - progress * 1.5)
                        )
                    }
                }
                .onEnded { value in
                    if isZoomed { return }
                    if !isDragging { return }
                    guard initialDragDirectionVertical else {
                        isDragging = false
                        return
                    }
                    
                    let safeTranslation = CGSize(
                        width: value.translation.width - dragStartOffset.width,
                        height: value.translation.height - dragStartOffset.height
                    )
                    
                    let shouldDismiss = abs(safeTranslation.height) > 120 || abs(value.velocity.height) > 500
                    
                    if shouldDismiss {
                        dismissToThumbnail()
                    } else {
                        snapBack()
                    }
                    
                    isDragging = false
                }
        )
        .ignoresSafeArea(.all, edges: .all)
    }

    private func toggleChrome() {
        guard !isVoiceOverEnabled else { return }
        withAnimation(PhotoViewerChromeState.animation) { chrome.toggle() }
    }

    private func setChromeSuppressed(_ suppressed: Bool) {
        withAnimation(PhotoViewerChromeState.animation(suppressing: suppressed)) { chrome.isSuppressed = suppressed }
    }

    private func snapBack() {
        setChromeSuppressed(false)
        transitionCoordinator.animateSnapBack {
            transitionCoordinator.hideTransitionViews()
            presentationState = 2
            videoPlayback.resumeAfterGesture()
        }
    }
    
    private func dismissAnimated(then: (() -> Void)? = nil) {
        afterClose.action = then
        setChromeSuppressed(true)
        guard let image = displayedImage(for: selectedIndex) else {
            hiddenPhotoIndex = nil
            isShowing = false
            return
        }
        transitionCoordinator.beginDrag(image: image, currentFrame: fullscreenFrame(for: image))
        videoPlayback.pauseForGesture()
        presentationState = 1
        dismissToThumbnail()
    }

    private func dismissToThumbnail() {
        let finish = {
            hiddenPhotoIndex = nil
            isShowing = false
        }
        if let frame = thumbnailFrame(selectedIndex) {
            transitionCoordinator.animateDismiss(toFrame: frame, completion: finish)
        } else {
            transitionCoordinator.animateFadeOut(completion: finish)
        }
    }

    private func startOpenAnimation() {
        withAnimation(.easeOut(duration: 0.3)) { chrome.isSuppressed = false }
        if transitionCoordinator.isAnimatingOpen {
            presentationState = 1
            transitionCoordinator.onOpenComplete = { [self] in
                guard !hasInterruptedOpening else { return }
                transitionCoordinator.hideTransitionViews()
                presentationState = 2
            }
        } else {
            transitionCoordinator.hideTransitionViews()
            presentationState = 2
        }
    }

    private var hostBounds: CGRect { PhotoTransitionCoordinator.hostBounds }

    private var currentPhoto: GalleryPhoto? {
        guard photos.indices.contains(selectedIndex) else { return nil }
        return photos[selectedIndex]
    }

    private var isZoomed: Bool { zoomedIndices.contains(selectedIndex) }

    private func zoomBinding(for index: Int) -> Binding<Bool> {
        Binding(
            get: { zoomedIndices.contains(index) },
            set: { zoomed in
                if zoomed { zoomedIndices.insert(index) } else { zoomedIndices.remove(index) }
            }
        )
    }

    private func displayedImage(for index: Int) -> UIImage? {
        guard photos.indices.contains(index) else { return nil }
        let photo = photos[index]
        if photo.video != nil, videoPlayback.photoID == photo.id, let frame = videoPlayback.currentFrame() {
            return frame
        }
        if let image = displayedImages.image(at: index) { return image }
        return ImageCacheService.shared.memoryImage(for: photo.url)
            ?? photo.thumbnailURL.flatMap { ImageCacheService.shared.memoryImage(for: $0) }
    }

    private func fullscreenFrame(for image: UIImage) -> CGRect {
        FullScreenImageGeometry.fullscreenFrame(for: image.size)
    }
}

private struct GalleryPhotoPage: View {
    let photo: GalleryPhoto
    @Binding var isZoomed: Bool
    let displayedImages: DisplayedGalleryImages
    let index: Int
    let videoPlayback: GalleryVideoPlayback
    let controlsVisible: Bool
    let onSingleTap: () -> Void

    @State private var fullImage: UIImage?
    @State private var preview: UIImage?
    @State private var didFail = false

    init(
        photo: GalleryPhoto,
        isZoomed: Binding<Bool>,
        displayedImages: DisplayedGalleryImages,
        index: Int,
        videoPlayback: GalleryVideoPlayback,
        controlsVisible: Bool,
        onSingleTap: @escaping () -> Void
    ) {
        self.photo = photo
        _isZoomed = isZoomed
        self.displayedImages = displayedImages
        self.index = index
        self.videoPlayback = videoPlayback
        self.controlsVisible = controlsVisible
        self.onSingleTap = onSingleTap
        _fullImage = State(initialValue: ImageCacheService.shared.memoryImage(for: photo.url))
        _preview = State(initialValue: photo.thumbnailURL.flatMap { ImageCacheService.shared.memoryImage(for: $0) })
    }

    var body: some View {
        content
            .task(id: photo.url) {
                guard fullImage == nil else { return }
                if let image = await ImageCacheService.shared.image(for: photo.url) {
                    fullImage = image
                } else {
                    didFail = true
                }
            }
            .onAppear { displayedImages.set(fullImage ?? preview, at: index) }
            .onChange(of: fullImage) { _, image in displayedImages.set(image ?? preview, at: index) }
            .onDisappear {
                displayedImages.remove(fullImage ?? preview, at: index)
            }
    }

    @ViewBuilder
    private var content: some View {
        if let video = photo.video {
            GalleryVideoPage(
                photoID: photo.id,
                video: video,
                poster: fullImage ?? preview,
                playback: videoPlayback,
                controlsVisible: controlsVisible,
                onSingleTap: onSingleTap
            )
        } else if let image = fullImage ?? preview {
            ZoomableImageScrollView(image: image, isZoomed: $isZoomed, onSingleTap: onSingleTap)
        } else {
            ZStack {
                if didFail {
                    Image(systemName: "photo.fill")
                        .foregroundColor(.white)
                        .font(.system(size: 60))
                } else {
                    ProgressView()
                        .tint(.white)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture(perform: onSingleTap)
        }
    }
}

@MainActor
final class DisplayedGalleryImages {
    private var images: [Int: UIImage] = [:]

    func set(_ image: UIImage?, at index: Int) {
        images[index] = image
    }

    func remove(_ image: UIImage?, at index: Int) {
        guard images[index] === image else { return }
        images[index] = nil
    }

    func image(at index: Int) -> UIImage? {
        images[index]
    }
}
