import SwiftUI
import Combine

enum CachedImagePhase {
    case empty
    case success(Image, CGSize)
    case failure(Error)
}

struct CachedAsyncImage<Content: View>: View {
    let url: URL?
    let pixelSize: CGSize?
    let content: (CachedImagePhase) -> Content
    
    @State private var phase: CachedImagePhase = .empty
    @State private var shownURL: URL?
    
    init(
        url: URL?,
        pixelSize: CGSize? = nil,
        @ViewBuilder content: @escaping (CachedImagePhase) -> Content
    ) {
        self.url = url
        self.pixelSize = pixelSize
        self.content = content
        
        if let url = url, let uiImage = Self.memoryImage(for: url, pixelSize: pixelSize) {
            _phase = State(initialValue: .success(Image(uiImage: uiImage), uiImage.size))
            _shownURL = State(initialValue: url)
        }
    }
    
    var body: some View {
        content(phase)
            .task(id: LoadKey(url: url, pixelSize: pixelSize)) {
                await load(url: url)
            }
            .onReceive(
                NotificationCenter.default
                    .publisher(for: ImageCacheService.imageDidRefreshNotification)
                    .receive(on: RunLoop.main)
            ) { notification in
                guard let refreshedURL = notification.userInfo?["url"] as? URL,
                      refreshedURL == url,
                      let refreshedImage = Self.memoryImage(for: refreshedURL, pixelSize: pixelSize) else {
                    return
                }

                phase = .success(Image(uiImage: refreshedImage), refreshedImage.size)
                shownURL = refreshedURL
            }
    }

    @MainActor
    private func load(url: URL?) async {
        guard let url else {
            phase = .empty
            shownURL = nil
            return
        }

        if shownURL == url, case .success = phase {
            await ImageCacheService.shared.refreshInBackground(for: url)
            return
        }

        if let uiImage = Self.memoryImage(for: url, pixelSize: pixelSize) {
            phase = .success(Image(uiImage: uiImage), uiImage.size)
            shownURL = url
            await ImageCacheService.shared.refreshInBackground(for: url)
            return
        }

        phase = .empty
        shownURL = nil

        let uiImage = if let pixelSize {
            await ImageCacheService.shared.image(for: url, filling: pixelSize)
        } else {
            await ImageCacheService.shared.image(for: url)
        }
        guard !Task.isCancelled else { return }
        if let uiImage {
            phase = .success(Image(uiImage: uiImage), uiImage.size)
            shownURL = url
        } else {
            phase = .failure(URLError(.badServerResponse))
        }
    }

    private static func memoryImage(for url: URL, pixelSize: CGSize?) -> UIImage? {
        if let pixelSize {
            return ImageCacheService.shared.memoryImage(for: url, filling: pixelSize)
        }
        return ImageCacheService.shared.memoryImage(for: url)
    }

    private struct LoadKey: Equatable {
        let url: URL?
        let pixelSize: CGSize?
    }
}
