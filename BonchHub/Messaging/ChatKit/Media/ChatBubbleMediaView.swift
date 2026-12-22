import AVFoundation
import CoreImage
import UIKit

@MainActor
protocol ChatMediaImageProviding: AnyObject {
    func memoryImage(for url: URL) -> UIImage?
    func image(for url: URL) async -> UIImage?
}

final class ChatBubbleMediaView: UIView {
    var onTap: (() -> Void)?

    private let placeholderView = UIImageView()
    private let imageView = UIImageView()
    private let inlineVideoView = ChatInlineVideoLayerView()
    private let durationBadge = ChatVideoDurationBadge()
    private let playGlyphView = UIImageView()
    private let progressView = ChatMediaProgressRingView()
    private let retryView = UIImageView()
    private let maskLayer = CAShapeLayer()
    private weak var imageProvider: ChatMediaImageProviding?
    private var didFailToLoad = false

    private var media: ChatBubbleMedia?
    private var cornerRadii = ChatCornerRadii(topLeft: 0, topRight: 0, bottomLeft: 0, bottomRight: 0)
    private var loadTask: Task<Void, Never>?
    private var progressToken: UUID?
    private var progressKey: String?

    override init(frame: CGRect) {
        super.init(frame: frame)

        backgroundColor = UIColor.tertiarySystemFill
        layer.mask = maskLayer

        placeholderView.contentMode = .scaleAspectFill
        placeholderView.clipsToBounds = true
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        progressView.isHidden = true

        retryView.image = UIImage(
            systemName: "arrow.clockwise",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        )
        retryView.tintColor = .white
        retryView.contentMode = .center
        retryView.backgroundColor = UIColor(white: 0, alpha: 0.45)
        retryView.layer.cornerRadius = ChatMediaProgressRingView.side / 2
        retryView.clipsToBounds = true
        retryView.isHidden = true

        playGlyphView.image = UIImage(
            systemName: "play.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        )
        playGlyphView.tintColor = .white
        playGlyphView.contentMode = .center
        playGlyphView.backgroundColor = UIColor(white: 0, alpha: 0.45)
        playGlyphView.layer.cornerRadius = ChatMediaProgressRingView.side / 2
        playGlyphView.clipsToBounds = true
        playGlyphView.isHidden = true
        durationBadge.isHidden = true

        addSubview(placeholderView)
        addSubview(imageView)
        addSubview(inlineVideoView)
        addSubview(playGlyphView)
        addSubview(durationBadge)
        addSubview(progressView)
        addSubview(retryView)

        isAccessibilityElement = true
        accessibilityLabel = "Фото"
        accessibilityTraits = [.image, .button]
        accessibilityHint = "Открыть на весь экран"

        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var displayedImage: UIImage? { imageView.image }

    var inlineVideo: ChatBubbleVideo? { media?.video }

    func attachInlinePlayer(_ player: AVPlayer?) {
        inlineVideoView.attach(player)
        if player == nil { showInlinePlaybackTime(nil) }
    }

    func showInlinePlaybackTime(_ seconds: Double?) {
        guard let video = media?.video else { return }
        let text: String
        if let seconds, seconds.isFinite {
            text = ChatBubbleVideo.durationText(seconds: ceil(max(0, Double(video.durationMs) / 1000 - seconds)))
        } else {
            text = video.durationText
        }
        durationBadge.configure(text: text, isMuted: video.autoplays && video.hasAudio)
        setNeedsLayout()
    }

    var currentCornerRadii: ChatCornerRadii { cornerRadii }

    func configure(media: ChatBubbleMedia, cornerRadii: ChatCornerRadii, imageProvider: ChatMediaImageProviding?) {
        self.cornerRadii = cornerRadii
        self.imageProvider = imageProvider
        setNeedsLayout()
        observeUploadProgress(key: media.uploadProgressKey)

        let isSameImage = media.displayURL == self.media?.displayURL
        if media.video?.source != self.media?.video?.source {
            inlineVideoView.attach(nil, animated: false)
        }
        self.media = media
        applyVideo(media.video)
        guard !isSameImage || (imageView.image == nil && loadTask == nil && !didFailToLoad) else {
            return
        }

        placeholderView.image = ChatMediaPlaceholderCache.blurredImage(from: media.placeholder)
        loadImage(animated: true)
    }

    private func loadImage(animated: Bool) {
        guard let media else { return }
        loadTask?.cancel()
        loadTask = nil
        setFailed(false)

        if let image = imageProvider?.memoryImage(for: media.displayURL) {
            imageView.image = image
            imageView.alpha = 1
            return
        }

        imageView.image = nil
        imageView.alpha = 0
        guard let imageProvider else { return }
        let url = media.displayURL
        loadTask = Task { [weak self] in
            let image = await imageProvider.image(for: url)
            guard !Task.isCancelled, let self, self.media?.displayURL == url else { return }
            self.loadTask = nil
            guard let image else {
                self.setFailed(true)
                return
            }
            self.imageView.image = image
            UIView.animate(withDuration: animated ? 0.2 : 0, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.imageView.alpha = 1
            }
        }
    }

    private func setFailed(_ failed: Bool) {
        didFailToLoad = failed
        retryView.isHidden = !failed
        updatePlayGlyph()
        let kind = media?.video == nil ? "Фото" : "Видео"
        accessibilityHint = failed ? "\(kind) не загрузилось. Нажмите, чтобы повторить" : "Открыть на весь экран"
    }

    private func applyVideo(_ video: ChatBubbleVideo?) {
        durationBadge.isHidden = video == nil
        updatePlayGlyph()
        if let video {
            durationBadge.configure(text: video.durationText, isMuted: video.autoplays && video.hasAudio)
            accessibilityLabel = video.autoplays && video.hasAudio
                ? "Видео, \(video.durationText), без звука"
                : "Видео, \(video.durationText)"
            accessibilityTraits = [.button, .startsMediaSession]
        } else {
            accessibilityLabel = "Фото"
            accessibilityTraits = [.image, .button]
        }
        setNeedsLayout()
        updateAutoplayRegistration()
    }

    private func updatePlayGlyph() {
        playGlyphView.isHidden = media?.video == nil
            || media?.video?.autoplays == true
            || !progressView.isHidden
            || didFailToLoad
    }

    private func updateAutoplayRegistration() {
        if window != nil, media?.video?.autoplays == true {
            ChatInlineVideoAutoplay.shared.register(self)
        } else {
            ChatInlineVideoAutoplay.shared.unregister(self)
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateAutoplayRegistration()
    }

    func prepareForReuse() {
        loadTask?.cancel()
        loadTask = nil
        setFailed(false)
        media = nil
        applyVideo(nil)
        imageView.image = nil
        placeholderView.image = nil
        observeUploadProgress(key: nil)
        onTap = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        placeholderView.frame = bounds
        imageView.frame = bounds
        inlineVideoView.frame = bounds
        let badgeSize = durationBadge.sizeThatFits(bounds.size)
        let badgeInset = max(6, cornerRadii.topLeft / 3)
        durationBadge.frame = CGRect(
            x: badgeInset,
            y: badgeInset,
            width: badgeSize.width,
            height: badgeSize.height
        )
        durationBadge.alpha = badgeSize.width + badgeInset * 2 <= bounds.width ? 1 : 0
        let ringSide = ChatMediaProgressRingView.side
        progressView.frame = CGRect(
            x: floor((bounds.width - ringSide) / 2),
            y: floor((bounds.height - ringSide) / 2),
            width: ringSide,
            height: ringSide
        )
        retryView.frame = progressView.frame
        let glyphSide = min(ringSide, floor(min(bounds.width, bounds.height) * 0.5))
        playGlyphView.frame = CGRect(
            x: floor((bounds.width - glyphSide) / 2),
            y: floor((bounds.height - glyphSide) / 2),
            width: glyphSide,
            height: glyphSide
        )
        playGlyphView.layer.cornerRadius = glyphSide / 2
        maskLayer.frame = bounds
        maskLayer.path = Self.path(in: bounds, radii: cornerRadii).cgPath
    }

    static func path(in rect: CGRect, radii: ChatCornerRadii) -> UIBezierPath {
        let maxRadius = min(rect.width, rect.height) / 2
        let tl = min(radii.topLeft, maxRadius)
        let tr = min(radii.topRight, maxRadius)
        let bl = min(radii.bottomLeft, maxRadius)
        let br = min(radii.bottomRight, maxRadius)

        let path = UIBezierPath()
        path.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
        path.addArc(withCenter: CGPoint(x: rect.maxX - tr, y: rect.minY + tr), radius: tr, startAngle: -.pi / 2, endAngle: 0, clockwise: true)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
        path.addArc(withCenter: CGPoint(x: rect.maxX - br, y: rect.maxY - br), radius: br, startAngle: 0, endAngle: .pi / 2, clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
        path.addArc(withCenter: CGPoint(x: rect.minX + bl, y: rect.maxY - bl), radius: bl, startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
        path.addArc(withCenter: CGPoint(x: rect.minX + tl, y: rect.minY + tl), radius: tl, startAngle: .pi, endAngle: 3 * .pi / 2, clockwise: true)
        path.close()
        return path
    }

    private func observeUploadProgress(key: String?) {
        guard key != progressKey else { return }
        if let progressToken, let progressKey {
            ChatMediaUploadProgressCenter.shared.removeObserver(progressToken, for: progressKey)
        }
        progressToken = nil
        progressKey = key

        guard let key else {
            progressView.isHidden = true
            updatePlayGlyph()
            return
        }
        progressToken = ChatMediaUploadProgressCenter.shared.observe(key) { [weak self] progress in
            self?.applyUploadProgress(progress)
        }
    }

    private func applyUploadProgress(_ progress: Double?) {
        guard let progress else {
            guard !progressView.isHidden else { return }
            UIView.animate(withDuration: 0.2, animations: {
                self.progressView.alpha = 0
            }, completion: { _ in
                guard self.progressKey.flatMap(ChatMediaUploadProgressCenter.shared.progress(for:)) == nil else { return }
                self.progressView.isHidden = true
                self.updatePlayGlyph()
            })
            return
        }
        progressView.isHidden = false
        updatePlayGlyph()
        progressView.alpha = 1
        progressView.setProgress(progress)
    }

    @objc
    private func handleTap() {
        if didFailToLoad {
            loadImage(animated: true)
            return
        }
        guard imageView.image != nil else { return }
        onTap?()
    }
}

final class ChatVideoDurationBadge: UIView {
    private let label = UILabel()
    private let iconView = UIImageView()
    private var showsIcon = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = UIColor(white: 0, alpha: 0.45)
        label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        label.textColor = .white
        iconView.image = UIImage(
            systemName: "speaker.slash.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        )
        iconView.tintColor = .white
        iconView.contentMode = .center
        addSubview(label)
        addSubview(iconView)
        accessibilityElementsHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(text: String, isMuted: Bool) {
        label.text = text
        showsIcon = isMuted
        iconView.isHidden = !isMuted
        setNeedsLayout()
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let text = label.sizeThatFits(size)
        let icon: CGFloat = showsIcon ? 16 : 0
        return CGSize(width: ceil(text.width) + 14 + icon, height: 20)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        let text = label.sizeThatFits(bounds.size)
        label.frame = CGRect(x: 7, y: (bounds.height - text.height) / 2, width: ceil(text.width), height: text.height)
        iconView.frame = CGRect(x: label.frame.maxX + 3, y: 0, width: 13, height: bounds.height)
    }
}

final class ChatMediaProgressRingView: UIView {
    static let side: CGFloat = 48

    private let arcLayer = CAShapeLayer()

    var lineWidth: CGFloat {
        get { arcLayer.lineWidth }
        set { arcLayer.lineWidth = newValue }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = UIColor(white: 0, alpha: 0.45)

        arcLayer.fillColor = UIColor.clear.cgColor
        arcLayer.strokeColor = UIColor.white.cgColor
        arcLayer.lineWidth = 2.5
        arcLayer.lineCap = .round
        arcLayer.strokeEnd = 0
        layer.addSublayer(arcLayer)

        accessibilityElementsHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = min(bounds.width, bounds.height) / 2
        arcLayer.frame = bounds
        let inset = min(bounds.width, bounds.height) / 6
        arcLayer.path = UIBezierPath(
            arcCenter: CGPoint(x: bounds.midX, y: bounds.midY),
            radius: bounds.width / 2 - inset,
            startAngle: -.pi / 2,
            endAngle: 3 * .pi / 2,
            clockwise: true
        ).cgPath
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, arcLayer.animation(forKey: "rotation") == nil else { return }
        let rotation = CABasicAnimation(keyPath: "transform.rotation.z")
        rotation.fromValue = 0
        rotation.toValue = 2 * Double.pi
        rotation.duration = 2
        rotation.repeatCount = .infinity
        rotation.isRemovedOnCompletion = false
        arcLayer.add(rotation, forKey: "rotation")
    }

    func setProgress(_ progress: Double) {
        let clamped = max(0.04, min(1, progress))
        let animation = CABasicAnimation(keyPath: "strokeEnd")
        animation.fromValue = arcLayer.presentation()?.strokeEnd ?? arcLayer.strokeEnd
        animation.toValue = clamped
        animation.duration = 0.2
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        arcLayer.strokeEnd = CGFloat(clamped)
        arcLayer.add(animation, forKey: "strokeEnd")
    }
}

@MainActor
enum ChatMediaPlaceholderCache {
    private static let cache = NSCache<NSData, UIImage>()
    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    static func blurredImage(from data: Data?) -> UIImage? {
        guard let data, !data.isEmpty else { return nil }
        if let cached = cache.object(forKey: data as NSData) {
            return cached
        }
        guard let tiny = UIImage(data: data), let cgImage = tiny.cgImage else { return nil }

        let input = CIImage(cgImage: cgImage)
        let scale = 64 / max(input.extent.width, input.extent.height)
        let scaled = input
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .clampedToExtent()
            .applyingGaussianBlur(sigma: 3)
            .cropped(to: CGRect(x: 0, y: 0, width: input.extent.width * scale, height: input.extent.height * scale))
        guard let output = context.createCGImage(scaled, from: scaled.extent) else { return nil }

        let image = UIImage(cgImage: output)
        cache.setObject(image, forKey: data as NSData)
        return image
    }
}
