import AVFoundation
import CoreImage
import Observation
import SwiftUI
import UIKit

struct GalleryVideoPage: View {
    let photoID: String
    let video: GalleryVideo
    let poster: UIImage?
    let playback: GalleryVideoPlayback
    let controlsVisible: Bool
    let onSingleTap: () -> Void

    private var isActive: Bool { playback.photoID == photoID }

    var body: some View {
        ZStack {
            Color.black
            if let poster {
                Image(uiImage: poster)
                    .resizable()
                    .scaledToFit()
            }
            if isActive, let player = playback.player {
                GalleryPlayerLayer(player: player)
            }
            centerControl
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onSingleTap)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Видео, \(ChatBubbleVideo.durationText(milliseconds: video.durationMs))")
        .accessibilityValue(accessibilityValue)
        .accessibilityAddTraits(.startsMediaSession)
        .accessibilityAction { playback.togglePlay() }
        .accessibilityAction(.magicTap) { playback.togglePlay() }
    }

    private enum Center: Equatable {
        case hidden
        case button(GalleryVideoCenterButton.Glyph)
        case retry
    }

    private var center: Center {
        guard isActive else { return .button(.play) }
        if playback.status == .failed { return .retry }
        if playback.isWaiting { return .button(.waiting) }
        if playback.isPlaying, !controlsVisible { return .hidden }
        return .button(playback.isPlaying ? .pause : .play)
    }

    @ViewBuilder
    private var centerControl: some View {
        ZStack {
            switch center {
            case .hidden:
                EmptyView()
            case let .button(glyph):
                GalleryVideoCenterButton(glyph: glyph) { playback.togglePlay() }
                    .allowsHitTesting(isActive)
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
            case .retry:
                Button {
                    playback.retry()
                } label: {
                    Label("Видео не загрузилось. Повторить", systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                }
                .galleryVideoGlassButton(shape: .capsule)
                .controlSize(.large)
                .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.22), value: center)
    }

    private var accessibilityValue: String {
        guard isActive else { return "" }
        switch playback.status {
        case .failed: return "Не загрузилось"
        case .loading: return "Загружается"
        default: return playback.isPlaying ? "Воспроизводится" : "На паузе"
        }
    }
}

private struct GalleryVideoCenterButton: View {
    enum Glyph: Equatable {
        case play
        case pause
        case waiting
    }

    let glyph: Glyph
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Image(systemName: glyph == .pause ? "pause.fill" : "play.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .opacity(glyph == .waiting ? 0 : 1)
                if glyph == .waiting {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                }
            }
            .foregroundStyle(.white)
            .frame(width: 56, height: 56)
            .contentShape(Circle())
        }
        .galleryVideoGlassButton(shape: .circle)
        .accessibilityHidden(true)
    }
}

struct GalleryVideoControls: View {
    let playback: GalleryVideoPlayback

    var body: some View {
        HStack(spacing: 12) {
            Button {
                playback.togglePlay()
            } label: {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playback.isPlaying ? "Пауза" : "Воспроизвести")

            Text(ChatBubbleVideo.durationText(seconds: elapsed))
                .accessibilityHidden(true)
            Slider(
                value: Binding(
                    get: { min(playback.currentTime, playback.duration) },
                    set: { playback.scrub(to: $0) }
                ),
                in: 0...max(playback.duration, 0.1),
                onEditingChanged: { editing in
                    if editing { playback.beginScrubbing() } else { playback.endScrubbing() }
                }
            )
            .allowsHitTesting(playback.status == .ready)
            .accessibilityLabel("Позиция")
            .accessibilityValue(
                "\(ChatBubbleVideo.durationText(seconds: elapsed)) из \(ChatBubbleVideo.durationText(seconds: playback.duration))"
            )
            Text("-" + ChatBubbleVideo.durationText(seconds: remaining))
                .accessibilityHidden(true)
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.white)
        .tint(.white)
        .padding(.leading, 10)
        .padding(.trailing, 18)
        .padding(.vertical, 6)
        .galleryVideoGlass(in: Capsule())
        .padding(.horizontal, 16)
    }

    private var elapsed: Double { floor(min(playback.currentTime, playback.duration)) }
    private var remaining: Double { ceil(max(0, playback.duration - playback.currentTime)) }
}

private enum GalleryVideoButtonShape {
    case circle
    case capsule
}

private extension View {
    @ViewBuilder
    func galleryVideoGlassButton(shape: GalleryVideoButtonShape) -> some View {
        if #available(iOS 26.0, *) {
            switch shape {
            case .circle: buttonStyle(.glass).buttonBorderShape(.circle)
            case .capsule: buttonStyle(.glass).buttonBorderShape(.capsule)
            }
        } else {
            switch shape {
            case .circle:
                buttonStyle(.plain).background(.ultraThinMaterial, in: Circle())
            case .capsule:
                buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
            }
        }
    }

    @ViewBuilder
    func galleryVideoGlass(in shape: some Shape) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
        }
    }
}

private struct GalleryPlayerLayer: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> ChatInlineVideoLayerView {
        let view = ChatInlineVideoLayerView()
        view.playerLayer.videoGravity = .resizeAspect
        view.attach(player)
        return view
    }

    func updateUIView(_ view: ChatInlineVideoLayerView, context: Context) {
        guard view.playerLayer.player !== player else { return }
        view.attach(player)
    }
}

@MainActor
@Observable
final class GalleryVideoPlayback {
    enum Status {
        case idle
        case loading
        case ready
        case failed
    }

    private(set) var photoID: String?
    private(set) var player: AVPlayer?
    private(set) var status: Status = .idle
    private(set) var isPlaying = false
    private(set) var isWaiting = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0

    @ObservationIgnored private var video: GalleryVideo?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var waitingTask: Task<Void, Never>?
    @ObservationIgnored private var orientationTask: Task<Void, Never>?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var notificationObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var isScrubbing = false
    @ObservationIgnored private var wasPlayingBeforeScrubbing = false
    @ObservationIgnored private var didReachEnd = false
    @ObservationIgnored private var isPausedForGesture = false
    @ObservationIgnored private var wasPlayingBeforeGesture = false
    @ObservationIgnored private var isSeeking = false
    @ObservationIgnored private var pendingSeek: CMTime?
    @ObservationIgnored private var videoOutput: AVPlayerItemVideoOutput?
    @ObservationIgnored private var frameOrientation: CGImagePropertyOrientation = .up
    @ObservationIgnored private var lastFrame: (time: CMTime, image: UIImage)?

    @ObservationIgnored private static let frameContext = CIContext(options: [.cacheIntermediates: false])

    func show(_ photo: GalleryPhoto?) {
        guard let photo, let video = photo.video else {
            reset()
            return
        }
        guard photoID != photo.id else { return }
        reset()
        photoID = photo.id
        self.video = video
        duration = Double(video.durationMs) / 1000
        isPlaying = true
        load()
    }

    func retry() {
        guard photoID != nil, status == .failed else { return }
        teardownPlayer()
        isPlaying = true
        load()
    }

    func togglePlay() {
        guard let player, status == .ready else { return }
        if isPlaying {
            isPlaying = false
            player.pause()
        } else {
            if didReachEnd || currentTime >= duration - 0.05 {
                didReachEnd = false
                currentTime = 0
                seek(to: .zero)
            }
            isPlaying = true
            player.play()
        }
    }

    func pause() {
        isPlaying = false
        wasPlayingBeforeGesture = false
        wasPlayingBeforeScrubbing = false
        player?.pause()
        setWaiting(false)
    }

    func beginScrubbing() {
        guard !isScrubbing, player != nil else { return }
        isScrubbing = true
        wasPlayingBeforeScrubbing = isPlaying
        player?.pause()
        setWaiting(false)
    }

    func scrub(to seconds: Double) {
        guard player != nil else { return }
        currentTime = seconds
        didReachEnd = false
        seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
    }

    func endScrubbing() {
        guard isScrubbing else { return }
        isScrubbing = false
        if wasPlayingBeforeScrubbing, currentTime < duration - 0.05 {
            isPlaying = true
            player?.play()
        } else {
            isPlaying = false
        }
    }

    func pauseForGesture() {
        guard let player, !isPausedForGesture else { return }
        isPausedForGesture = true
        wasPlayingBeforeGesture = isPlaying
        player.pause()
    }

    func resumeAfterGesture() {
        guard isPausedForGesture else { return }
        isPausedForGesture = false
        guard wasPlayingBeforeGesture, UIApplication.shared.applicationState == .active else {
            isPlaying = false
            return
        }
        player?.play()
    }

    func currentFrame() -> UIImage? {
        guard let videoOutput, let item = player?.currentItem, status == .ready else { return nil }
        let time = item.currentTime()
        if let lastFrame, lastFrame.time == time { return lastFrame.image }
        guard let buffer = videoOutput.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else {
            return lastFrame?.image
        }
        let image = CIImage(cvPixelBuffer: buffer).oriented(frameOrientation)
        guard let cgImage = Self.frameContext.createCGImage(image, from: image.extent) else { return nil }
        let frame = UIImage(cgImage: cgImage)
        lastFrame = (time, frame)
        return frame
    }

    func reset() {
        loadTask?.cancel()
        loadTask = nil
        teardownPlayer()
        photoID = nil
        video = nil
        status = .idle
        isPlaying = false
        currentTime = 0
        duration = 0
    }

    private func load() {
        guard let video, let photoID else { return }
        status = .loading
        setWaiting(true)
        loadTask = Task { [weak self] in
            let url = await GalleryVideoPlaybackScope.url(for: video.source)
            guard !Task.isCancelled, let self, self.photoID == photoID else { return }
            guard let url else {
                self.fail()
                return
            }
            self.start(url)
        }
    }

    private func fail() {
        status = .failed
        isPlaying = false
        setWaiting(false)
    }

    private func start(_ url: URL) {
        GalleryVideoPlaybackScope.activateSound()
        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        item.add(output)
        videoOutput = output
        orientationTask = Task { [weak self] in
            guard let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let transform = try? await track.load(.preferredTransform),
                  let self, self.player?.currentItem === item else { return }
            self.frameOrientation = Self.orientation(of: transform)
        }

        let player = AVPlayer(playerItem: item)
        player.actionAtItemEnd = .pause

        observations = [
            player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
                Task { @MainActor [weak self] in
                    guard let self, self.player === player else { return }
                    self.playerStatusDidChange(player.timeControlStatus)
                }
            },
            item.observe(\.status, options: [.new]) { [weak self] item, _ in
                Task { @MainActor [weak self] in
                    guard let self, self.player?.currentItem === item else { return }
                    switch item.status {
                    case .failed:
                        self.fail()
                    case .readyToPlay:
                        let duration = item.duration.seconds
                        if duration.isFinite, duration > 0 { self.duration = duration }
                    default:
                        break
                    }
                }
            },
        ]
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 30),
            queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, !self.isScrubbing, !self.isSeeking else { return }
                self.currentTime = time.seconds.isFinite ? time.seconds : 0
            }
        }
        let center = NotificationCenter.default
        notificationObservers = [
            center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.didReachEnd = true
                    self.isPlaying = false
                    self.currentTime = self.duration
                }
            },
            center.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.fail() }
            },
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.pause() }
            },
        ]

        self.player = player
        status = .ready
        if isPlaying {
            player.play()
        } else {
            setWaiting(false)
        }
    }

    private func playerStatusDidChange(_ status: AVPlayer.TimeControlStatus) {
        guard !isScrubbing, !isPausedForGesture else { return }
        switch status {
        case .paused:
            isPlaying = false
            setWaiting(false)
        case .waitingToPlayAtSpecifiedRate:
            isPlaying = true
            setWaiting(true)
        case .playing:
            isPlaying = true
            setWaiting(false)
        @unknown default:
            break
        }
    }

    private func setWaiting(_ waiting: Bool) {
        guard waiting else {
            waitingTask?.cancel()
            waitingTask = nil
            isWaiting = false
            return
        }
        guard !isWaiting, waitingTask == nil else { return }
        waitingTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self else { return }
            self.waitingTask = nil
            self.isWaiting = true
        }
    }

    private func seek(to time: CMTime) {
        pendingSeek = time
        guard !isSeeking else { return }
        performPendingSeek()
    }

    private func performPendingSeek() {
        guard let player, let target = pendingSeek else {
            isSeeking = false
            return
        }
        pendingSeek = nil
        isSeeking = true
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.player === player else { return }
                if self.pendingSeek != nil {
                    self.performPendingSeek()
                } else {
                    self.isSeeking = false
                }
            }
        }
    }

    private func teardownPlayer() {
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        observations.forEach { $0.invalidate() }
        observations = []
        notificationObservers.forEach(NotificationCenter.default.removeObserver)
        notificationObservers = []
        orientationTask?.cancel()
        orientationTask = nil
        player?.pause()
        player = nil
        videoOutput = nil
        frameOrientation = .up
        lastFrame = nil
        setWaiting(false)
        isScrubbing = false
        isSeeking = false
        pendingSeek = nil
        isPausedForGesture = false
        didReachEnd = false
    }

    private static func orientation(of transform: CGAffineTransform) -> CGImagePropertyOrientation {
        switch (transform.a, transform.b, transform.c, transform.d) {
        case (0, 1, -1, 0): return .right
        case (0, -1, 1, 0): return .left
        case (-1, 0, 0, -1): return .down
        default: return .up
        }
    }
}

@MainActor
enum GalleryVideoPlaybackScope {
    private static var active = 0
    private static var didActivateSound = false
    private nonisolated static let audioQueue = DispatchQueue(label: "BonchHub.gallery-video.audio", qos: .userInitiated)

    static func enter() {
        active += 1
        ChatInlineVideoAutoplay.shared.isSuspended = true
    }

    static func leave() {
        active = max(0, active - 1)
        guard active == 0 else { return }
        ChatInlineVideoAutoplay.shared.isSuspended = false
        deactivateSound()
    }

    static func deactivateSound() {
        guard didActivateSound, active == 0 else { return }
        didActivateSound = false
        audioQueue.async {
            let session = AVAudioSession.sharedInstance()
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            try? session.setCategory(.ambient, options: [.mixWithOthers])
        }
    }

    nonisolated static func prepareAmbientSound() {
        audioQueue.async {
            let session = AVAudioSession.sharedInstance()
            guard session.category != .playback else { return }
            try? session.setCategory(.ambient, options: [.mixWithOthers])
        }
    }

    static func activateSound() {
        didActivateSound = true
        audioQueue.async {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .moviePlayback)
            try? session.setActive(true)
        }
    }

    static func url(for source: ChatVideoSource) async -> URL? {
        switch source {
        case let .file(url), let .remote(url):
            return url
        case .messaging:
            return await ChatInlineVideoAutoplay.shared.resolver?(source)
        }
    }
}
