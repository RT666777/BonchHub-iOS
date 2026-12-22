import AVKit
import SwiftUI
import UIKit

struct SuggestionVideoThumbnail: View {
    let video: SuggestionVideo
    var side: CGFloat = 88

    @State private var image: UIImage?
    @State private var didFail = false

    var body: some View {
        Color(.systemGray5)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                } else if didFail {
                    Image(systemName: "video.slash")
                        .foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }
            .overlay {
                Image(systemName: "play.fill")
                    .font(.system(size: side * 0.2, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: side * 0.42, height: side * 0.42)
                    .background(.black.opacity(0.4), in: Circle())
            }
            .overlay(alignment: .bottomLeading) {
                SuggestionDurationBadge(durationMs: video.durationMs)
                    .padding(5)
            }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Видео, \(ChatBubbleVideo.durationText(milliseconds: video.durationMs))")
        .accessibilityAddTraits(.isButton)
        .task(id: video.id) { await load() }
    }

    private func load() async {
        let key = "suggestion-video-thumb:\(video.id)"
        if let data = ImageCache.shared.get(key), let cached = UIImage(data: data) {
            image = cached
            return
        }
        do {
            let data = try await UserService().fetchSuggestionVideoImage(videoID: video.id, variant: "thumbnail")
            guard let loaded = UIImage(data: data) else {
                didFail = true
                return
            }
            ImageCache.shared.set(key, data: data)
            withAnimation(.easeOut(duration: 0.2)) { image = loaded }
        } catch {
            if !error.isCancellation { didFail = true }
        }
    }
}

@MainActor
enum SuggestionVideoPlayer {
    static func play(_ video: SuggestionVideo) async throws {
        let url = try await UserService().suggestionVideoPlaybackURL(videoID: video.id)
        guard let presenter = UserProfilePresenter.topViewController() else { return }
        let controller = SuggestionPlayerViewController()
        controller.player = AVPlayer(url: url)
        controller.allowsPictureInPicturePlayback = true
        controller.modalPresentationStyle = .fullScreen
        GalleryVideoPlaybackScope.enter()
        GalleryVideoPlaybackScope.activateSound()
        presenter.present(controller, animated: true) {
            controller.player?.play()
        }
    }
}

private final class SuggestionPlayerViewController: AVPlayerViewController {
    private var didLeave = false

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard presentingViewController == nil, !didLeave else { return }
        didLeave = true
        GalleryVideoPlaybackScope.leave()
    }
}

struct SuggestionVideoButton: View {
    let video: SuggestionVideo
    var side: CGFloat = 88

    @State private var isOpening = false
    @State private var error: String?

    var body: some View {
        Button {
            guard !isOpening else { return }
            isOpening = true
            Task {
                defer { isOpening = false }
                do {
                    try await SuggestionVideoPlayer.play(video)
                } catch {
                    if !error.isCancellation {
                        self.error = "Видео не открылось. Проверьте подключение и попробуйте ещё раз."
                    }
                }
            }
        } label: {
            SuggestionVideoThumbnail(video: video, side: side)
                .overlay {
                    if isOpening {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(.black.opacity(0.35))
                            .overlay { ProgressView().tint(.white) }
                    }
                }
        }
        .buttonStyle(.plain)
        .alert("Не удалось открыть видео", isPresented: Binding(
            get: { error != nil },
            set: { if !$0 { error = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }
}
