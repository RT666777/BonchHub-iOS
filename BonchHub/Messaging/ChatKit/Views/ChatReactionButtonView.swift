import UIKit

final class ChatReactionButtonView: UIControl {
    private let emojiLabel = UILabel()
    private let counterView = ChatReactionCounterView()
    private var avatarsView: ChatReactionAvatarsView?

    private(set) var reaction: ChatBubbleReaction?
    private var isIncoming = true

    weak var imageProvider: ChatMediaImageProviding?

    override init(frame: CGRect) {
        super.init(frame: frame)

        layer.cornerCurve = .continuous
        emojiLabel.font = ChatReactionLayout.emojiFont
        emojiLabel.textAlignment = .center
        emojiLabel.isUserInteractionEnabled = false
        counterView.isUserInteractionEnabled = false

        addSubview(emojiLabel)
        addSubview(counterView)

        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(reaction: ChatBubbleReaction, isIncoming: Bool, isInteractive: Bool, animated: Bool = false) {
        let previous = self.reaction
        self.reaction = reaction
        self.isIncoming = isIncoming

        emojiLabel.text = reaction.emoji
        let colorsChanged = previous?.isChosen != reaction.isChosen || self.isIncoming != isIncoming
        let chosen = reaction.isChosen
        let fill = isIncoming
            ? (chosen ? ChatPalette.incomingReactionChosenFill : ChatPalette.incomingReactionFill)
            : (chosen ? ChatPalette.outgoingReactionChosenFill : ChatPalette.outgoingReactionFill)
        let text = isIncoming
            ? (chosen ? ChatPalette.incomingReactionChosenText : ChatPalette.incomingReactionText)
            : (chosen ? ChatPalette.outgoingReactionChosenText : ChatPalette.outgoingReactionText)

        let animatesChange = animated && previous != nil && window != nil
        if animatesChange, colorsChanged {
            let fade = CABasicAnimation(keyPath: "backgroundColor")
            fade.fromValue = (layer.presentation() ?? layer).backgroundColor
            fade.duration = 0.15
            fade.timingFunction = CAMediaTimingFunction(name: .linear)
            layer.add(fade, forKey: "fill")
        }
        backgroundColor = fill

        let showsAvatars = ChatReactionLayout.showsAvatars(reaction)
        let showedAvatars = previous.map { ChatReactionLayout.showsAvatars($0) } ?? showsAvatars
        if showsAvatars {
            let avatarsView = avatarsView ?? makeAvatarsView()
            avatarsView.imageProvider = imageProvider
            avatarsView.set(peers: reaction.reactors, animated: animatesChange && showedAvatars)
        } else {
            counterView.set(
                text: ChatReactionLayout.countText(reaction.count),
                color: text,
                direction: animatesChange && !showedAvatars
                    ? ChatReactionCounterView.Direction(from: previous?.count, to: reaction.count)
                    : nil
            )
        }
        if animatesChange, showsAvatars != showedAvatars {
            for layer in [counterView.layer, avatarsView?.layer].compactMap({ $0 }) {
                let fade = CATransition()
                fade.type = .fade
                fade.duration = 0.15
                layer.add(fade, forKey: "mode")
            }
        }
        counterView.isHidden = showsAvatars
        avatarsView?.isHidden = !showsAvatars

        if animatesChange, chosen, previous?.isChosen == false {
            bumpEmoji()
        }

        isUserInteractionEnabled = isInteractive
        accessibilityLabel = showsAvatars
            ? "\(reaction.emoji), \(reaction.reactors.map(\.name).joined(separator: ", "))"
            : "\(reaction.emoji), \(Self.peopleText(reaction.count))"
        accessibilityValue = chosen ? "Ваша реакция" : nil
        accessibilityHint = isInteractive
            ? (chosen ? "Убрать свою реакцию" : "Поставить такую же реакцию")
            : nil
        accessibilityTraits = chosen ? [.button, .selected] : .button
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2

        emojiLabel.frame = Self.emojiFrame(in: bounds)
        let countX = ChatReactionLayout.countOrigin
        counterView.frame = CGRect(
            x: countX,
            y: 0,
            width: max(0, bounds.width - countX),
            height: bounds.height
        )
        avatarsView?.frame = bounds
    }

    private func makeAvatarsView() -> ChatReactionAvatarsView {
        let view = ChatReactionAvatarsView()
        view.isUserInteractionEnabled = false
        addSubview(view)
        avatarsView = view
        return view
    }

    private static func emojiFrame(in bounds: CGRect) -> CGRect {
        let box = ChatReactionLayout.emojiBoxSide
        return CGRect(
            x: ChatReactionLayout.sideInset - 2,
            y: floor((bounds.height - box) / 2) - 2,
            width: box + 4,
            height: box + 4
        )
    }

    func emojiLandingFrame(in view: UIView) -> CGRect {
        let frame = Self.emojiFrame(in: CGRect(origin: .zero, size: bounds.size))
        let local = CGRect(
            x: frame.minX - bounds.width / 2,
            y: frame.minY - bounds.height / 2,
            width: frame.width,
            height: frame.height
        )
        guard let superview else { return .zero }
        return superview.convert(local.offsetBy(dx: center.x, dy: center.y), to: view)
    }

    static func emojiCenter(inButtonOfSize size: CGSize) -> CGPoint {
        let frame = emojiFrame(in: CGRect(origin: .zero, size: size))
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    func setEmojiHidden(_ hidden: Bool) {
        emojiLabel.alpha = hidden ? 0 : 1
    }

    func bumpEmoji(peak: CGFloat = 1.25) {
        let bump = CAKeyframeAnimation(keyPath: "transform.scale")
        bump.values = [1, peak, 1 - (peak - 1) * 0.25, 1]
        bump.keyTimes = [0, 0.4, 0.75, 1]
        bump.timingFunctions = [
            CAMediaTimingFunction(name: .easeOut),
            CAMediaTimingFunction(name: .easeInEaseOut),
            CAMediaTimingFunction(name: .easeInEaseOut)
        ]
        bump.duration = 0.4
        emojiLabel.layer.add(bump, forKey: "bump")
    }

    func prepareForReuse() {
        layer.removeAllAnimations()
        emojiLabel.layer.removeAllAnimations()
        emojiLabel.alpha = 1
        counterView.cancelAnimations()
        avatarsView?.cancelAnimations()
        reaction = nil
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            UIView.animate(
                withDuration: isHighlighted ? 0.12 : 0.25,
                delay: 0,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.92, y: 0.92) : .identity
            }
        }
    }

    private static func peopleText(_ count: Int) -> String {
        let lastTwo = count % 100
        let last = count % 10
        let word: String
        if (11...14).contains(lastTwo) {
            word = "человек"
        } else if last == 1 {
            word = "человек"
        } else if (2...4).contains(last) {
            word = "человека"
        } else {
            word = "человек"
        }
        return "\(count) \(word)"
    }
}

final class ChatReactionCounterView: UIView {
    enum Direction {
        case up
        case down

        init?(from old: Int?, to new: Int) {
            guard let old, old != new else { return nil }
            self = new > old ? .up : .down
        }
    }

    private static let travel: CGFloat = 12
    private static let duration: CFTimeInterval = 0.2

    private var labels: [UILabel] = []
    private var characters: [Character] = []
    private var color: UIColor = .label

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func set(text: String, color: UIColor, direction: Direction?) {
        let newCharacters = Array(text)
        let colorChanged = color != self.color
        self.color = color
        guard newCharacters != characters || colorChanged else { return }

        guard let direction, window != nil else {
            for label in labels {
                label.removeFromSuperview()
            }
            labels = newCharacters.map(makeLabel)
            characters = newCharacters
            setNeedsLayout()
            return
        }

        let oldLabels = labels
        let oldCharacters = characters
        let offset = direction == .up ? -Self.travel : Self.travel
        let count = max(newCharacters.count, oldCharacters.count)
        var newLabels: [UILabel] = []

        for index in 0..<count {
            let newCharacter = index < newCharacters.count ? newCharacters[index] : nil
            let oldCharacter = index < oldCharacters.count ? oldCharacters[index] : nil

            if let newCharacter, newCharacter == oldCharacter {
                let label = oldLabels[index]
                if colorChanged {
                    let fade = CATransition()
                    fade.type = .fade
                    fade.duration = 0.15
                    label.layer.add(fade, forKey: "color")
                    label.textColor = color
                }
                newLabels.append(label)
                continue
            }

            let fraction = Double(index + 1) / Double(count)
            let duration = Self.duration * (0.25 * (1 - fraction) + fraction)

            if let newCharacter {
                let label = makeLabel(newCharacter)
                label.layer.add(Self.slide(from: -offset, to: 0, fade: (0, 1), duration: duration), forKey: "roll")
                newLabels.append(label)
            }
            if oldCharacter != nil {
                let ghost = oldLabels[index]
                ghost.layer.removeAllAnimations()
                ghost.alpha = 0
                let slide = Self.slide(from: 0, to: offset, fade: (1, 0), duration: duration)
                slide.delegate = ChatAnimationCompletion { [weak ghost] in
                    ghost?.removeFromSuperview()
                }
                ghost.layer.add(slide, forKey: "roll")
            }
        }

        labels = newLabels
        characters = newCharacters
        setNeedsLayout()
    }

    func cancelAnimations() {
        for subview in subviews where !labels.contains(where: { $0 === subview }) {
            subview.removeFromSuperview()
        }
        for label in labels {
            label.layer.removeAllAnimations()
            label.alpha = 1
        }
    }

    private func makeLabel(_ character: Character) -> UILabel {
        let label = UILabel()
        label.font = ChatReactionLayout.countFont
        label.textColor = color
        label.text = String(character)
        addSubview(label)
        return label
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        var x: CGFloat = 0
        for label in labels {
            let width = ceil(((label.text ?? "") as NSString).size(withAttributes: [.font: ChatReactionLayout.countFont]).width)
            label.frame = CGRect(x: x, y: 0, width: width, height: bounds.height)
            x += width
        }
    }

    private static func slide(from: CGFloat, to: CGFloat, fade: (CGFloat, CGFloat), duration: CFTimeInterval) -> CAAnimation {
        let move = CABasicAnimation(keyPath: "transform.translation.y")
        move.fromValue = from
        move.toValue = to
        let opacity = CABasicAnimation(keyPath: "opacity")
        opacity.fromValue = fade.0
        opacity.toValue = fade.1
        let group = CAAnimationGroup()
        group.animations = [move, opacity]
        group.duration = duration
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        group.fillMode = .both
        group.isRemovedOnCompletion = true
        return group
    }
}

final class ChatReactionAvatarsView: UIView {
    weak var imageProvider: ChatMediaImageProviding?

    private var avatarViews: [ChatReactionAvatarView] = []

    func set(peers: [ChatReactionPeer], animated: Bool) {
        let animated = animated && window != nil
        let existing = Dictionary(avatarViews.map { ($0.peer.id, $0) }, uniquingKeysWith: { first, _ in first })
        var next: [ChatReactionAvatarView] = []
        for peer in peers {
            if let view = existing[peer.id] {
                view.configure(peer: peer, imageProvider: imageProvider)
                next.append(view)
            } else {
                let view = ChatReactionAvatarView(peer: peer)
                view.configure(peer: peer, imageProvider: imageProvider)
                addSubview(view)
                next.append(view)
                if animated {
                    view.animateAppearance()
                }
            }
        }
        for view in avatarViews where !next.contains(where: { $0 === view }) {
            if animated {
                view.animateDisappearance()
            } else {
                view.removeFromSuperview()
            }
        }
        avatarViews = next
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let frames = ChatReactionLayout.avatarFrames(count: avatarViews.count)
        for (index, (view, frame)) in zip(avatarViews, frames).enumerated() {
            view.frame = frame
            view.setOverlapsPrevious(index > 0)
            sendSubviewToBack(view)
        }
    }

    func cancelAnimations() {
        for subview in subviews where !avatarViews.contains(where: { $0 === subview }) {
            subview.removeFromSuperview()
        }
        for view in avatarViews {
            view.layer.removeAllAnimations()
        }
    }
}

final class ChatReactionAvatarView: UIView {
    private(set) var peer: ChatReactionPeer

    private let gradientLayer = ChatStaticGradientLayer()
    private let initialsLabel = UILabel()
    private let imageView = UIImageView()
    private let cutoutMask = CAShapeLayer()
    private var overlapsPrevious = false
    private var imageTask: Task<Void, Never>?
    private var loadedURL: URL?

    init(peer: ChatReactionPeer) {
        self.peer = peer
        super.init(frame: .zero)
        clipsToBounds = false
        layer.addSublayer(gradientLayer)
        initialsLabel.font = .systemFont(ofSize: 10, weight: .semibold)
        initialsLabel.textColor = .white
        initialsLabel.textAlignment = .center
        initialsLabel.adjustsFontSizeToFitWidth = true
        initialsLabel.minimumScaleFactor = 0.7
        addSubview(initialsLabel)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.isHidden = true
        addSubview(imageView)
        cutoutMask.fillRule = .evenOdd
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(peer: ChatReactionPeer, imageProvider: ChatMediaImageProviding?) {
        let urlChanged = peer.avatarURL != self.peer.avatarURL || loadedURL == nil
        self.peer = peer
        initialsLabel.text = Self.initials(for: peer.name)
        gradientLayer.colors = AvatarPlaceholderStyle.cgColors(for: peer.name.isEmpty ? peer.id : peer.name)
        guard urlChanged else { return }

        imageTask?.cancel()
        imageTask = nil
        loadedURL = nil
        imageView.image = nil
        imageView.isHidden = true
        initialsLabel.isHidden = false

        guard let raw = peer.avatarURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty, let url = URL(string: raw), let imageProvider else {
            return
        }
        loadedURL = url
        if let image = imageProvider.memoryImage(for: url) {
            show(image)
            return
        }
        imageTask = Task { [weak self, weak imageProvider] in
            guard let image = await imageProvider?.image(for: url), !Task.isCancelled else { return }
            guard let self, self.loadedURL == url else { return }
            self.show(image)
        }
    }

    private func show(_ image: UIImage) {
        imageView.image = image
        imageView.isHidden = false
        initialsLabel.isHidden = true
    }

    func setOverlapsPrevious(_ overlaps: Bool) {
        overlapsPrevious = overlaps
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let radius = bounds.width / 2
        gradientLayer.frame = bounds
        gradientLayer.cornerRadius = radius
        imageView.frame = bounds
        imageView.layer.cornerRadius = radius
        initialsLabel.frame = bounds.insetBy(dx: 2, dy: 0)

        guard overlapsPrevious else {
            layer.mask = nil
            return
        }
        let step = ChatReactionLayout.avatarSide - ChatReactionLayout.avatarOverlap
        let previous = bounds
            .offsetBy(dx: -step, dy: 0)
            .insetBy(dx: -ChatReactionLayout.avatarCutoutInset, dy: -ChatReactionLayout.avatarCutoutInset)
        let path = UIBezierPath(rect: bounds.insetBy(dx: -2, dy: -2))
        path.append(UIBezierPath(ovalIn: previous))
        cutoutMask.frame = bounds
        cutoutMask.path = path.cgPath
        layer.mask = cutoutMask
    }

    func animateAppearance() {
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.01
        grow.toValue = 1
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        let group = CAAnimationGroup()
        group.animations = [grow, fade]
        group.duration = 0.3
        group.timingFunction = CAMediaTimingFunction(controlPoints: 0.38, 0.7, 0.125, 1)
        group.fillMode = .backwards
        layer.add(group, forKey: "appearance")
    }

    func animateDisappearance() {
        let shrink = CABasicAnimation(keyPath: "transform.scale")
        shrink.fromValue = 1
        shrink.toValue = 0.01
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        let group = CAAnimationGroup()
        group.animations = [shrink, fade]
        group.duration = 0.2
        group.timingFunction = CAMediaTimingFunction(name: .easeIn)
        group.fillMode = .forwards
        group.isRemovedOnCompletion = false
        group.delegate = ChatAnimationCompletion { [weak self] in
            self?.removeFromSuperview()
        }
        layer.add(group, forKey: "disappearance")
    }

    private static func initials(for name: String) -> String {
        let parts = name.split(whereSeparator: { !$0.isLetter })
        let letters = parts.prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
}
