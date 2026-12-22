import SwiftUI
import UIKit

enum PhotoThumbnailShape: Equatable {
    case circle
    case roundedRect(CGFloat)

    func cornerRadius(for frame: CGRect) -> CGFloat {
        switch self {
        case .circle:
            return min(frame.width, frame.height) / 2
        case .roundedRect(let radius):
            return radius
        }
    }
}

struct FullScreenImageViewer: View {
    let image: UIImage
    let thumbnailFrame: CGRect
    let thumbnailCornerRadius: CGFloat
    var liveThumbnailFrame: (() -> CGRect?)? = nil
    @Binding var isShowing: Bool
    @Binding var isThumbnailHidden: Bool
    let transitionCoordinator: PhotoTransitionCoordinator
    var fullImageLoader: (() async -> UIImage?)? = nil

    @State private var loadedFullImage: UIImage?
    private var currentImage: UIImage { loadedFullImage ?? image }

    @State private var presentationState: Int = 0
    @State private var isDragging = false
    @State private var initialDragDirectionVertical = false
    @State private var dragStartOffset: CGSize = .zero
    @State private var hasInterruptedOpening = false
    @State private var isZoomed = false
    @State private var chrome = PhotoViewerChromeState()
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled

    var body: some View {
        PhotoViewerScaffold(chrome: chrome, onClose: { _ in dismissAnimated() }) {
            ZStack {
                ZoomableImageScrollView(
                    image: currentImage,
                    isZoomed: $isZoomed,
                    onSingleTap: toggleChrome
                )
                .frame(
                    width: PhotoTransitionCoordinator.hostBounds.width,
                    height: PhotoTransitionCoordinator.hostBounds.height
                )
                .ignoresSafeArea()
                .background(Color.black)
                .opacity(presentationState == 2 ? 1 : 0)
                .allowsHitTesting(presentationState == 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .simultaneousGesture(dragGesture)
            .ignoresSafeArea(.all, edges: .all)
            .accessibilityAction(.escape, dismissAnimated)
        }
        .onAppear { startOpenAnimation() }
        .task {
            guard let fullImageLoader, let full = await fullImageLoader() else { return }
            loadedFullImage = full
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            if isDragging {
                isDragging = false
                snapBack()
            }
        }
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
        }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                if isZoomed { return }
                if !isDragging && (abs(value.translation.height) > 4 || abs(value.translation.width) > 4) {
                    isDragging = true
                    initialDragDirectionVertical = abs(value.translation.height) > abs(value.translation.width)

                    if initialDragDirectionVertical {
                        dragStartOffset = value.translation
                        setChromeSuppressed(true)

                        if presentationState == 1 {
                            hasInterruptedOpening = true
                            transitionCoordinator.beginDrag(image: currentImage, currentFrame: fullscreenFrame)
                        } else if presentationState == 2 {
                            transitionCoordinator.beginDrag(image: currentImage, currentFrame: fullscreenFrame)
                            presentationState = 1
                        }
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
                    transitionCoordinator.animateDismiss(toFrame: dismissFrame) {
                        isThumbnailHidden = false
                        isShowing = false
                    }
                } else {
                    snapBack()
                }

                isDragging = false
            }
    }

    private func dismissAnimated() {
        setChromeSuppressed(true)
        transitionCoordinator.beginDrag(image: currentImage, currentFrame: fullscreenFrame)
        presentationState = 1
        transitionCoordinator.animateDismiss(toFrame: dismissFrame) {
            isThumbnailHidden = false
            isShowing = false
        }
    }

    private func startOpenAnimation() {
        withAnimation(.easeOut(duration: 0.3)) { chrome.isSuppressed = false }
        if transitionCoordinator.isAnimatingOpen {
            presentationState = 1
            transitionCoordinator.onOpenComplete = {
                guard !hasInterruptedOpening else { return }
                transitionCoordinator.hideTransitionViews()
                presentationState = 2
            }
        } else {
            transitionCoordinator.hideTransitionViews()
            presentationState = 2
        }
    }

    private var fullscreenFrame: CGRect {
        FullScreenImageGeometry.fullscreenFrame(for: currentImage.size)
    }

    private var dismissFrame: CGRect {
        if let live = liveThumbnailFrame?(), !live.isEmpty { return live }
        return thumbnailFrame
    }
}

enum FullScreenImageGeometry {
    static func fitSize(for imageSize: CGSize, in container: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0,
              container.width > 0, container.height > 0 else {
            return container
        }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        return CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    }

    static func fitFrame(for imageSize: CGSize, in container: CGSize) -> CGRect {
        let size = fitSize(for: imageSize, in: container)
        return CGRect(
            x: (container.width - size.width) / 2,
            y: (container.height - size.height) / 2,
            width: size.width,
            height: size.height
        )
    }

    static func fullscreenFrame(for imageSize: CGSize) -> CGRect {
        fitFrame(for: imageSize, in: PhotoTransitionCoordinator.hostBounds.size)
    }
}

final class WindowFrameProbeView: UIView {
    var onResolve: ((CGRect) -> Void)?

    var windowFrame: CGRect? {
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        return Self.flatWindowRect(bounds, in: self)
    }

    var windowTilt: PhotoThumbnailTilt? {
        var view: UIView = self
        while let parent = view.superview {
            if !CATransform3DIsAffine(view.layer.transform) {
                let position = view.layer.position
                guard let anchor = Self.flatWindowRect(CGRect(origin: position, size: .zero), in: parent)?.origin else { return nil }
                return PhotoThumbnailTilt(transform: view.layer.transform, anchor: anchor)
            }
            view = parent
        }
        return nil
    }

    static func flatWindowRect(_ rect: CGRect, in view: UIView) -> CGRect? {
        guard let window = view.window else { return nil }
        if view === window { return rect }
        var rect = rect
        var view = view
        while let parent = view.superview {
            if CATransform3DIsAffine(view.layer.transform) {
                rect = view.convert(rect, to: parent)
            } else {
                let layer = view.layer
                rect = rect.offsetBy(
                    dx: layer.position.x - view.bounds.width * layer.anchorPoint.x - view.bounds.minX,
                    dy: layer.position.y - view.bounds.height * layer.anchorPoint.y - view.bounds.minY
                )
            }
            if parent === window { return rect }
            view = parent
        }
        return nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        report()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        report()
    }

    private func report() {
        if let frame = windowFrame { onResolve?(frame) }
    }
}

struct PhotoThumbnailTilt {
    var transform: CATransform3D
    var anchor: CGPoint
}

final class WindowFrameProbeHolder {
    var view: WindowFrameProbeView?
}

private struct WindowFrameProbe: UIViewRepresentable {
    let holder: WindowFrameProbeHolder
    @Binding var reportedFrame: CGRect

    func makeUIView(context: Context) -> WindowFrameProbeView {
        let view = WindowFrameProbeView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.onResolve = { frame in
            DispatchQueue.main.async {
                if reportedFrame != frame { reportedFrame = frame }
            }
        }
        holder.view = view
        return view
    }

    func updateUIView(_ uiView: WindowFrameProbeView, context: Context) {
        holder.view = uiView
    }
}

private struct FullScreenPhotoModifier: ViewModifier {
    let imageURL: String?
    let shape: PhotoThumbnailShape

    @State private var probeHolder = WindowFrameProbeHolder()
    @State private var reportedFrame: CGRect = .zero
    @State private var capturedFrame: CGRect = .zero
    @State private var capturedTilt: PhotoThumbnailTilt?
    @State private var isShowing = false
    @State private var isThumbnailHidden = false
    @State private var loadedImage: UIImage?
    @StateObject private var coordinator = PhotoTransitionCoordinator()

    private var isEnabled: Bool {
        guard let imageURL, !imageURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        return URL(string: imageURL) != nil
    }

    func body(content: Content) -> some View {
        content
            .opacity(isThumbnailHidden ? 0.01 : 1)
            .background(WindowFrameProbe(holder: probeHolder, reportedFrame: $reportedFrame))
            .contentShape(Rectangle())
            .modifier(TapWhenEnabled(isEnabled: isEnabled, action: startOpen))
            .transparentFullScreenOverlay(isPresented: $isShowing) { isShowing in
                if let loadedImage {
                    FullScreenImageViewer(
                        image: loadedImage,
                        thumbnailFrame: capturedFrame,
                        thumbnailCornerRadius: shape.cornerRadius(for: capturedFrame),
                        liveThumbnailFrame: { [probeHolder] in probeHolder.view?.windowFrame },
                        isShowing: isShowing,
                        isThumbnailHidden: $isThumbnailHidden,
                        transitionCoordinator: coordinator
                    )
                }
            }
            .onChange(of: isShowing) { _, newValue in
                if !newValue {
                    isThumbnailHidden = false
                    coordinator.cleanup()
                }
            }
    }

    private func startOpen() {
        guard let imageURL, let url = URL(string: imageURL) else { return }

        capturedTilt = probeHolder.view?.windowTilt
        if let live = probeHolder.view?.windowFrame {
            capturedFrame = live
        } else if !reportedFrame.isEmpty {
            capturedFrame = reportedFrame
        } else {
            capturedFrame = fallbackFrame()
        }

        if let image = ImageCacheService.shared.memoryImage(for: url) {
            trigger(with: image)
        } else {
            Task {
                if let restored = await ImageCacheService.shared.image(for: url) {
                    await MainActor.run { trigger(with: restored) }
                }
            }
        }
    }

    private func trigger(with image: UIImage) {
        loadedImage = image
        isThumbnailHidden = true

        let toFrame = FullScreenImageGeometry.fullscreenFrame(for: image.size)

        coordinator.animateOpen(
            image: image,
            fromFrame: capturedFrame,
            fromTilt: capturedTilt,
            toFrame: toFrame,
            fromCornerRadius: shape.cornerRadius(for: capturedFrame)
        ) {}

        isShowing = true
    }

    private func fallbackFrame() -> CGRect {
        CGRect(x: UIScreen.main.bounds.midX - 50, y: UIScreen.main.bounds.midY - 50, width: 100, height: 100)
    }
}

private struct TapWhenEnabled: ViewModifier {
    let isEnabled: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        if isEnabled {
            content.onTapGesture(perform: action)
        } else {
            content
        }
    }
}

extension View {
    func fullScreenPhoto(url: String?, shape: PhotoThumbnailShape) -> some View {
        modifier(FullScreenPhotoModifier(imageURL: url, shape: shape))
    }
}
