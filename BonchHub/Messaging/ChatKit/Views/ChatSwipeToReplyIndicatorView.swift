import UIKit

final class ChatSwipeToReplyIndicatorView: UIView {
    static let side: CGFloat = 33

    private static let dismissDuration: CFTimeInterval = 0.25
    private static let dismissedScale: CGFloat = 0.2
    private static let dismissAnimationKey = "chat.swipeIndicator.dismiss"
    private static let bounceAnimationKey = "chat.swipeIndicator.bounce"

    private let backgroundLayer = ChatStaticShapeLayer()
    private let maskLayer = ChatStaticLayer()
    private let progressLayer = ChatStaticShapeLayer()
    private let fillLayer = ChatStaticShapeLayer()
    private let semiFillLayer = ChatStaticShapeLayer()
    private let iconView = UIImageView()

    private var playedWave = false
    private var lastProgress: CGFloat = -1
    private var isDismissing = false

    override init(frame: CGRect) {
        super.init(frame: CGRect(origin: frame.origin, size: CGSize(width: Self.side, height: Self.side)))

        isUserInteractionEnabled = false
        layer.allowsGroupOpacity = true

        let circle = CGRect(origin: .zero, size: CGSize(width: Self.side, height: Self.side))
        backgroundLayer.path = UIBezierPath(ovalIn: circle).cgPath
        backgroundLayer.frame = circle
        backgroundLayer.fillColor = ChatPalette.dateChipFill.resolvedColor(with: traitCollection).cgColor
        layer.addSublayer(backgroundLayer)

        maskLayer.frame = circle
        progressLayer.frame = circle.insetBy(dx: -20, dy: -20)
        progressLayer.strokeColor = UIColor.white.cgColor
        progressLayer.fillColor = UIColor.clear.cgColor
        progressLayer.lineCap = .round
        progressLayer.lineWidth = 2 - 1 / UIScreen.main.scale
        maskLayer.addSublayer(progressLayer)

        fillLayer.frame = circle
        fillLayer.strokeColor = UIColor.white.cgColor
        fillLayer.fillColor = UIColor.clear.cgColor
        fillLayer.isHidden = true
        maskLayer.addSublayer(fillLayer)

        semiFillLayer.frame = circle
        semiFillLayer.path = UIBezierPath(ovalIn: circle).cgPath
        semiFillLayer.fillColor = UIColor(white: 1, alpha: 0.6).cgColor
        semiFillLayer.opacity = 0
        maskLayer.addSublayer(semiFillLayer)
        backgroundLayer.mask = maskLayer

        let configuration = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        iconView.image = UIImage(systemName: "arrowshape.turn.up.left.fill", withConfiguration: configuration)
        iconView.tintColor = ChatPalette.dateChipText
        iconView.contentMode = .center
        iconView.frame = circle
        iconView.alpha = 0
        addSubview(iconView)

        setProgressArc(0)

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.backgroundLayer.fillColor = ChatPalette.dateChipFill.resolvedColor(with: self.traitCollection).cgColor
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateProgress(_ rawProgress: CGFloat) {
        let progress = max(0, min(1, rawProgress))
        guard !isDismissing, progress != lastProgress else { return }
        lastProgress = progress
        var foregroundProgress = min(1, progress * 1.2)
        var scaleProgress = 0.65 + foregroundProgress * 0.35

        if !playedWave {
            setProgressArc(progress)
        } else {
            foregroundProgress = progress
            scaleProgress = progress
            maskLayer.opacity = Float(progress)
        }

        semiFillLayer.opacity = Float(progress)
        UIView.performWithoutAnimation {
            layer.sublayerTransform = CATransform3DMakeScale(scaleProgress, scaleProgress, 1)
            iconView.alpha = foregroundProgress
            iconView.transform = CGAffineTransform(scaleX: foregroundProgress, y: foregroundProgress)
        }

        if progress >= 1 {
            playWave()
        }
    }

    func dismiss() {
        guard !isDismissing else { return }
        isDismissing = true

        let presented = layer.presentation() ?? layer
        let fromOpacity = presented.opacity
        let fromScale = (presented.value(forKeyPath: "transform.scale") as? CGFloat) ?? 1
        layer.removeAnimation(forKey: Self.bounceAnimationKey)

        UIView.performWithoutAnimation {
            layer.opacity = 0
            layer.transform = CATransform3DMakeScale(Self.dismissedScale, Self.dismissedScale, 1)
        }

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = fromOpacity
        fade.toValue = 0

        let shrink = CABasicAnimation(keyPath: "transform.scale")
        shrink.fromValue = fromScale
        shrink.toValue = Self.dismissedScale

        let group = CAAnimationGroup()
        group.animations = [fade, shrink]
        group.duration = Self.dismissDuration
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        group.isRemovedOnCompletion = true
        group.delegate = ChatAnimationCompletion { [weak self] in
            self?.removeFromSuperview()
        }
        ChatAnimationFrameRate.request(group, for: self)
        layer.add(group, forKey: Self.dismissAnimationKey)
    }

    private func setProgressArc(_ progress: CGFloat) {
        let center = CGPoint(x: progressLayer.bounds.midX, y: progressLayer.bounds.midY)
        progressLayer.path = UIBezierPath(
            arcCenter: center,
            radius: Self.side / 2,
            startAngle: -.pi / 2,
            endAngle: -.pi / 2 + progress * 2 * .pi,
            clockwise: true
        ).cgPath
    }

    private func playWave() {
        guard !playedWave else { return }
        playedWave = true

        let bounce = CAKeyframeAnimation(keyPath: "transform.scale")
        bounce.values = [1, 1.1, 1]
        bounce.keyTimes = [0, NSNumber(value: 0.2 / 0.35), 1]
        bounce.timingFunctions = [
            CAMediaTimingFunction(name: .easeOut),
            CAMediaTimingFunction(name: .easeInEaseOut)
        ]
        bounce.duration = 0.35
        bounce.isRemovedOnCompletion = true
        ChatAnimationFrameRate.request(bounce, for: self)
        layer.add(bounce, forKey: Self.bounceAnimationKey)

        let center = CGPoint(x: progressLayer.bounds.midX, y: progressLayer.bounds.midY)
        let targetPath = UIBezierPath(
            arcCenter: center,
            radius: 35,
            startAngle: -.pi / 2,
            endAngle: -.pi / 2 + 2 * .pi,
            clockwise: true
        ).cgPath
        let previousPath = progressLayer.path
        let previousLineWidth = progressLayer.lineWidth

        progressLayer.path = targetPath
        progressLayer.lineWidth = 0
        progressLayer.opacity = 0

        let pathAnimation = CABasicAnimation(keyPath: "path")
        pathAnimation.fromValue = previousPath
        pathAnimation.toValue = targetPath
        pathAnimation.duration = 0.3
        pathAnimation.timingFunction = CAMediaTimingFunction(name: .easeOut)

        let widthAnimation = CABasicAnimation(keyPath: "lineWidth")
        widthAnimation.fromValue = previousLineWidth
        widthAnimation.toValue = 0
        widthAnimation.duration = 0.3

        let alphaAnimation = CABasicAnimation(keyPath: "opacity")
        alphaAnimation.fromValue = 1
        alphaAnimation.toValue = 0
        alphaAnimation.duration = 0.3

        for animation in [pathAnimation, widthAnimation, alphaAnimation] {
            ChatAnimationFrameRate.request(animation, for: self)
            progressLayer.add(animation, forKey: animation.keyPath)
        }

        let circle = CGRect(origin: .zero, size: CGSize(width: Self.side, height: Self.side))
        let fillFromPath = UIBezierPath(ovalIn: circle).cgPath
        let fillToPath = UIBezierPath(ovalIn: circle.insetBy(dx: 9, dy: 9)).cgPath

        fillLayer.isHidden = false
        fillLayer.path = fillToPath
        fillLayer.lineWidth = 18

        let fillWidth = CABasicAnimation(keyPath: "lineWidth")
        fillWidth.fromValue = 2 - 1 / UIScreen.main.scale
        fillWidth.toValue = 18
        fillWidth.duration = 0.3

        let fillPath = CABasicAnimation(keyPath: "path")
        fillPath.fromValue = fillFromPath
        fillPath.toValue = fillToPath
        fillPath.duration = 0.3

        for animation in [fillWidth, fillPath] {
            ChatAnimationFrameRate.request(animation, for: self)
            fillLayer.add(animation, forKey: animation.keyPath)
        }
    }
}
