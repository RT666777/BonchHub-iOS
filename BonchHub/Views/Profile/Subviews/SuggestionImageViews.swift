import SwiftUI
import UIKit
import Combine

final class ImageCache {
    static let shared = ImageCache()
    private var cache: [String: Data] = [:]
    private let lock = NSLock()

    func get(_ key: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return cache[key]
    }

    func set(_ key: String, data: Data) {
        lock.lock()
        defer { lock.unlock() }
        cache[key] = data
    }
}

@MainActor
final class ImageLoader: ObservableObject {
    @Published var image: UIImage?
    @Published var isLoading = false

    private let userService = UserService()

    func load(path: String, owned: Bool) async {
        guard !path.isEmpty else { return }

        let cacheKey = path
        if let data = ImageCache.shared.get(cacheKey), let uiImage = UIImage(data: data) {
            self.image = uiImage
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            let data = try await userService.fetchMedia(path: path, owned: owned)
            ImageCache.shared.set(cacheKey, data: data)
            if let uiImage = UIImage(data: data) {
                self.image = uiImage
            }
        } catch {
        }
    }
}

struct SecureImageView: View {
    let imagePath: String
    var contentMode: ContentMode = .fill
    var owned: Bool = false

    @StateObject private var loader = ImageLoader()

    var body: some View {
        ZStack {
            if let image = loader.image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if loader.isLoading {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .gray))
            } else {
                Color(.systemGray6)
            }
        }
        .task {
            await loader.load(path: imagePath, owned: owned)
        }
    }
}

struct GalleryConfig: Identifiable {
    let id = UUID()
    let images: [String]
    let initialIndex: Int
    var owned: Bool = false
}

struct FullScreenGalleryView: View {
    let config: GalleryConfig
    @Binding var isPresented: GalleryConfig?
    @State private var selectedIndex: Int
    @State private var dragOffset: CGSize = .zero
    @State private var chrome = PhotoViewerChromeState()
    @State private var isAppeared = false
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled

    init(config: GalleryConfig, isPresented: Binding<GalleryConfig?>) {
        self.config = config
        self._isPresented = isPresented
        self._selectedIndex = State(initialValue: config.initialIndex)
    }

    var body: some View {
        PhotoViewerScaffold(
            index: selectedIndex,
            count: config.images.count,
            chrome: chrome,
            onClose: { _ in close() }
        ) {
            pager
                .opacity(isAppeared ? 1 : 0)
                .accessibilityAction(.escape, close)
        }
        .onAppear {
            withAnimation(Self.fade) {
                isAppeared = true
                chrome.isSuppressed = false
            }
        }
    }

    private var pager: some View {
        ZStack {
            Color.black
                .opacity(max(0, 1 - Double(abs(dragOffset.height)) / 300.0))
                .ignoresSafeArea()

            PhotoPager(
                count: config.images.count,
                selectedIndex: $selectedIndex,
                pageSize: PhotoTransitionCoordinator.hostBounds.size
            ) { index in
                SecureImageView(imagePath: config.images[index], contentMode: .fit, owned: config.owned)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: toggleChrome)
            }
            .offset(y: dragOffset.height)
            .animation(.interactiveSpring(), value: dragOffset)
        }
        .simultaneousGesture(
            DragGesture()
                .onChanged { value in
                    guard abs(value.translation.height) > abs(value.translation.width) else { return }
                    if dragOffset == .zero {
                        chrome.isSuppressed = true
                    }
                    dragOffset = value.translation
                }
                .onEnded { value in
                    if abs(value.translation.height) > 100 {
                        close()
                    } else {
                        withAnimation(.spring()) {
                            dragOffset = .zero
                        }
                        withAnimation(PhotoViewerChromeState.animation) { chrome.isSuppressed = false }
                    }
                }
        )
        .ignoresSafeArea()
    }

    private func toggleChrome() {
        guard !isVoiceOverEnabled else { return }
        withAnimation(PhotoViewerChromeState.animation) { chrome.toggle() }
    }

    private static let fade: Animation = .easeInOut(duration: 0.22)

    private func close() {
        withAnimation(Self.fade) {
            isAppeared = false
            chrome.isSuppressed = true
        } completion: {
            isPresented = nil
        }
    }
}

extension View {
    func suggestionGallery(_ config: Binding<GalleryConfig?>) -> some View {
        transparentFullScreenOverlay(isPresented: Binding(
            get: { config.wrappedValue != nil },
            set: { if !$0 { config.wrappedValue = nil } }
        )) { isShowing in
            if let value = config.wrappedValue {
                FullScreenGalleryView(config: value, isPresented: Binding(
                    get: { config.wrappedValue },
                    set: { newValue in
                        if newValue == nil { isShowing.wrappedValue = false } else { config.wrappedValue = newValue }
                    }
                ))
            }
        }
    }
}
