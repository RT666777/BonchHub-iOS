import UIKit

final class AwardStickerView: UIView {
    enum Playback {
        case still
        case once
        case loop
    }

    var playback: Playback = .still {
        didSet {
            guard playback != oldValue else { return }
            updatePlayback()
        }
    }

    var isPlaybackActive = true {
        didSet {
            guard isPlaybackActive != oldValue else { return }
            updatePlayback()
        }
    }

    private(set) var sticker: AwardSticker?
    var isAnimating: Bool { player != nil }
    var isPlayingFromCache: Bool { player?.isCached ?? false }
    private(set) var deliveredFrameCount = 0

    private let frameLayer = CALayer()
    private var pixelSide = 0
    private var stillTask: Task<Void, Never>?

    private var player: Player?
    private var playerTask: Task<Void, Never>?
    private var playerMode: Playback?
    private var hasPlayedOnce = false
    private var slotLease: AwardStickerPlaybackSlots.Lease?

    private var canMove: Bool {
        isPlaybackActive
            && window != nil
            && pixelSide > 0
            && !UIAccessibility.isReduceMotionEnabled
            && UIApplication.shared.applicationState != .background
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        frameLayer.contentsGravity = .resizeAspect
        frameLayer.minificationFilter = .trilinear
        layer.addSublayer(frameLayer)
        observeSystemState()
        registerForTraitChanges([UITraitDisplayScale.self]) { (view: AwardStickerView, _) in
            view.updatePixelSide()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setSticker(_ sticker: AwardSticker?) {
        guard sticker?.id != self.sticker?.id else { return }
        self.sticker = sticker
        hasPlayedOnce = false
        stopPlayer()
        setFrame(nil)
        showStill()
        updatePlayback()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        frameLayer.frame = bounds
        CATransaction.commit()
        updatePixelSide()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updatePixelSide()
        updatePlayback()
    }

    private func updatePixelSide() {
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : (window?.screen.scale ?? 0)
        frameLayer.contentsScale = max(scale, 1)
        let side = Int((min(bounds.width, bounds.height) * scale).rounded())
        let clamped = side <= AwardStickerFrame.maximumPixelSide ? side : 0
        guard clamped != pixelSide else { return }
        pixelSide = clamped
        stopPlayer()
        showStill()
        updatePlayback()
    }

    private func showStill() {
        stillTask?.cancel()
        stillTask = nil
        guard let sticker, pixelSide > 0 else { return }
        let library = AwardStickerLibrary.shared
        if let exact = library.cachedFirstFrame(for: sticker, pixelSide: pixelSide) {
            setFrame(exact)
            return
        }
        let side = pixelSide
        stillTask = Task { [weak self] in
            let exact = await library.firstFrame(for: sticker, pixelSide: side)
            guard let self, let exact, !Task.isCancelled,
                  self.sticker?.id == sticker.id, self.pixelSide == side, self.player == nil
            else { return }
            self.setFrame(exact)
        }
    }

    private func setFrame(_ image: CGImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        frameLayer.contents = image
        CATransaction.commit()
    }

    private func updatePlayback() {
        switch playback {
        case .still:
            stopPlayer()
        case .once:
            guard canMove, !ProcessInfo.processInfo.isLowPowerModeEnabled else {
                stopPlayer()
                return
            }
            guard playerMode != .once else { return }
            stopPlayer()
            guard !hasPlayedOnce else { return }
            startPlayer(.once)
        case .loop:
            guard canMove else {
                stopPlayer()
                return
            }
            guard playerMode != .loop else { return }
            stopPlayer()
            startPlayer(.loop)
        }
    }

    private func startPlayer(_ mode: Playback) {
        guard let sticker, pixelSide > 0 else { return }
        let side = pixelSide
        playerMode = mode
        playerTask = Task { [weak self] in
            var lease: AwardStickerPlaybackSlots.Lease?
            if mode == .once {
                lease = await AwardStickerPlaybackSlots.shared.acquire()
                guard lease != nil else { return }
            }
            let source = await AwardStickerLibrary.shared.frameSource(for: sticker, pixelSide: side, isUrgent: mode == .loop)
            guard let self, !Task.isCancelled,
                  self.sticker?.id == sticker.id, self.pixelSide == side, self.playerMode == mode
            else { return }
            self.playerTask = nil
            guard let source else {
                self.playerMode = nil
                return
            }
            if mode == .once {
                self.slotLease = lease
                self.hasPlayedOnce = true
            }
            self.player = Player(view: self, source: source, loops: mode == .loop)
        }
    }

    private func stopPlayer() {
        playerTask?.cancel()
        playerTask = nil
        playerMode = nil
        slotLease = nil
        guard let player else { return }
        player.stop()
        self.player = nil
        showStill()
    }

    fileprivate func playerDidRender(_ image: CGImage, index: Int, player: Player) {
        guard player === self.player else { return }
        setFrame(image)
        deliveredFrameCount += 1
        if index == 0, let sticker {
            AwardStickerLibrary.shared.storeFirstFrame(image, for: sticker, pixelSide: pixelSide)
        }
    }

    fileprivate func playerDidFinish(_ player: Player) {
        guard player === self.player else { return }
        stopPlayer()
    }

    @objc private func frameCacheDidFill(_ notification: Notification) {
        guard let key = notification.userInfo?[AwardStickerLibrary.filledKey] as? AwardStickerFrameCache.Key,
              key.stickerID == sticker?.id, key.pixelSide == pixelSide,
              let player, !player.isCached
        else { return }
        Task { [weak self] in
            guard let reader = await AwardStickerLibrary.shared.cachedFrameSource(for: key),
                  let self, player === self.player
            else { return }
            player.replaceSource(with: reader)
        }
    }

    fileprivate final class Player {
        private weak var view: AwardStickerView?
        private var source: AwardStickerFrameSource
        private let loops: Bool
        var isCached: Bool { source is AwardStickerFrameCache.Reader }
        private let queue = DispatchQueue(label: "award-sticker-frames", qos: .userInitiated, target: .global(qos: .userInitiated))
        private var displayLink: CADisplayLink?
        private var startTime: CFTimeInterval?
        private var requestedIndex: Int?
        private var isRendering = false

        init(view: AwardStickerView, source: AwardStickerFrameSource, loops: Bool) {
            self.view = view
            self.source = source
            self.loops = loops
            let link = CADisplayLink(target: DisplayLinkTarget(player: self), selector: #selector(DisplayLinkTarget.tick(_:)))
            let rate = Float(source.frameRate)
            link.preferredFrameRateRange = CAFrameRateRange(minimum: min(30, rate), maximum: rate, preferred: rate)
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        func stop() {
            displayLink?.invalidate()
            displayLink = nil
        }

        func replaceSource(with newSource: AwardStickerFrameSource) {
            guard newSource.frameCount == source.frameCount,
                  newSource.frameRate == source.frameRate,
                  newSource.pixelSide == source.pixelSide
            else { return }
            source = newSource
        }

        fileprivate func tick(_ link: CADisplayLink) {
            let start = startTime ?? link.timestamp
            startTime = start
            let position = (link.targetTimestamp - start) * Double(source.frameRate)
            var index = max(0, Int(position))
            if index >= source.frameCount {
                guard loops else {
                    stop()
                    view?.playerDidFinish(self)
                    return
                }
                index %= source.frameCount
            }
            guard index != requestedIndex, !isRendering else { return }
            requestedIndex = index
            isRendering = true

            let source = source
            queue.async { [weak self] in
                let image = AwardStickerFrame.image(index, from: source)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.isRendering = false
                        guard self.displayLink != nil, let image else { return }
                        self.view?.playerDidRender(image, index: index, player: self)
                    }
                }
            }
        }
    }

    private final class DisplayLinkTarget: NSObject {
        weak var player: Player?

        init(player: Player) {
            self.player = player
        }

        @objc func tick(_ link: CADisplayLink) {
            guard let player else {
                link.invalidate()
                return
            }
            player.tick(link)
        }
    }

    private func observeSystemState() {
        let center = NotificationCenter.default
        for name in [
            UIApplication.didEnterBackgroundNotification,
            UIApplication.willEnterForegroundNotification,
            UIAccessibility.reduceMotionStatusDidChangeNotification,
        ] {
            center.addObserver(self, selector: #selector(systemStateDidChange), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(powerStateDidChange), name: .NSProcessInfoPowerStateDidChange, object: nil)
        center.addObserver(self, selector: #selector(frameCacheDidFill(_:)), name: AwardStickerLibrary.frameCacheDidFill, object: nil)
    }

    @objc private func systemStateDidChange() {
        updatePlayback()
    }

    @objc private nonisolated func powerStateDidChange() {
        Task { @MainActor [weak self] in self?.updatePlayback() }
    }
}
