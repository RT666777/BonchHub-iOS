import AVFoundation
import UIKit

@MainActor
final class ChatInlineVideoAutoplay {
    static let shared = ChatInlineVideoAutoplay()

    var resolver: ((ChatVideoSource) async -> URL?)?

    var isSuspended = false {
        didSet {
            guard isSuspended != oldValue else { return }
            if isSuspended { stop() } else { scheduleEvaluation() }
        }
    }

    private let candidates = NSHashTable<ChatBubbleMediaView>.weakObjects()
    private weak var current: ChatBubbleMediaView?
    private var currentSource: ChatVideoSource?
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var timeObserver: Any?
    private var resolveTask: Task<Void, Never>?
    private var parkTask: Task<Void, Never>?
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    private init() {
        let center = NotificationCenter.default
        let reevaluate: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleEvaluation() }
        }
        for name in [
            UIApplication.didBecomeActiveNotification,
            UIAccessibility.reduceMotionStatusDidChangeNotification,
            Notification.Name.NSProcessInfoPowerStateDidChange,
        ] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main, using: reevaluate))
        }
        observers.append(center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.player?.pause() }
        })
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        })
    }

    static var isAllowed: Bool {
        !UIAccessibility.isReduceMotionEnabled && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    func register(_ view: ChatBubbleMediaView) {
        candidates.add(view)
        scheduleEvaluation()
        startTimerIfNeeded()
    }

    func unregister(_ view: ChatBubbleMediaView) {
        candidates.remove(view)
        if current === view { park() }
        if candidates.count == 0 {
            timer?.invalidate()
            timer = nil
        } else {
            scheduleEvaluation()
        }
    }

    func scheduleEvaluation() {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.evaluate() }
        }
    }

    private func startTimerIfNeeded() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluate() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func evaluate() {
        guard !isSuspended, Self.isAllowed else {
            stop()
            return
        }
        guard UIApplication.shared.applicationState == .active else { return }
        var best: (view: ChatBubbleMediaView, distance: CGFloat)?
        for view in candidates.allObjects {
            guard let window = view.window, !view.isHidden, view.alpha > 0.05,
                  view.inlineVideo?.autoplays == true else { continue }
            let frame = view.convert(view.bounds, to: window)
            let area = frame.width * frame.height
            guard area > 0 else { continue }
            let visible = frame.intersection(window.bounds)
            let isCurrent = view === current
            let threshold: CGFloat = isCurrent ? 0.35 : 0.6
            guard !visible.isNull, visible.width * visible.height >= area * threshold else { continue }
            let distance = abs(frame.midY - window.bounds.midY) - (isCurrent ? 80 : 0)
            if best == nil || distance < best!.distance {
                best = (view, distance)
            }
        }
        guard let chosen = best?.view, let video = chosen.inlineVideo else {
            park()
            return
        }
        if chosen === current, video.source == currentSource {
            if let player, player.rate == 0 { player.play() }
            return
        }
        play(video.source, in: chosen)
    }

    private func play(_ source: ChatVideoSource, in view: ChatBubbleMediaView) {
        if current !== view {
            current?.attachInlinePlayer(nil)
        }
        current = view
        parkTask?.cancel()
        parkTask = nil

        if source == currentSource {
            if let player {
                view.attachInlinePlayer(player)
                player.play()
            }
            return
        }
        resolveTask?.cancel()
        teardownPlayer()
        currentSource = source
        resolveTask = Task { [weak self] in
            let url = await self?.url(for: source)
            guard !Task.isCancelled, let self, self.currentSource == source, let url else { return }
            self.startPlayer(url: url)
        }
    }

    private func url(for source: ChatVideoSource) async -> URL? {
        switch source {
        case let .file(url), let .remote(url):
            return url
        case .messaging:
            return await resolver?(source)
        }
    }

    private func startPlayer(url: URL) {
        GalleryVideoPlaybackScope.prepareAmbientSound()
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 4
        let player = AVQueuePlayer()
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        looper = AVPlayerLooper(player: player, templateItem: item)
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 2),
            queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, self.player === player else { return }
                self.current?.showInlinePlaybackTime(time.seconds)
            }
        }
        self.player = player
        guard let current else { return }
        current.attachInlinePlayer(player)
        player.play()
    }

    private func park() {
        guard current != nil || player != nil else { return }
        current?.attachInlinePlayer(nil)
        current = nil
        player?.pause()
        guard parkTask == nil else { return }
        parkTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, let self, self.current == nil else { return }
            self.parkTask = nil
            self.stop()
        }
    }

    private func stop() {
        resolveTask?.cancel()
        resolveTask = nil
        parkTask?.cancel()
        parkTask = nil
        current?.attachInlinePlayer(nil)
        current = nil
        teardownPlayer()
    }

    private func teardownPlayer() {
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        player?.pause()
        looper?.disableLooping()
        looper = nil
        player = nil
        currentSource = nil
    }
}

final class ChatInlineVideoLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    private var readyObservation: NSKeyValueObservation?
    private var attachment = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        playerLayer.videoGravity = .resizeAspectFill
        alpha = 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func attach(_ player: AVPlayer?, animated: Bool = true) {
        readyObservation = nil
        attachment += 1
        let attachment = attachment
        guard let player else {
            guard playerLayer.player != nil else { return }
            UIView.animate(withDuration: animated ? 0.15 : 0) { self.alpha = 0 } completion: { _ in
                guard self.attachment == attachment else { return }
                self.playerLayer.player = nil
            }
            return
        }
        playerLayer.player = player
        if playerLayer.isReadyForDisplay {
            guard alpha < 1 else { return }
            UIView.animate(withDuration: animated ? 0.15 : 0, delay: 0, options: [.beginFromCurrentState]) {
                self.alpha = 1
            }
            return
        }
        readyObservation = playerLayer.observe(\.isReadyForDisplay, options: [.new]) { [weak self] layer, _ in
            guard layer.isReadyForDisplay else { return }
            DispatchQueue.main.async {
                guard let self, self.playerLayer.player === player else { return }
                UIView.animate(withDuration: 0.2) { self.alpha = 1 }
            }
        }
    }
}
