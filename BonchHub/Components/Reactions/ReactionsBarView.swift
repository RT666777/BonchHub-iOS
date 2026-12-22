import SwiftUI
import UIKit

final class ReactionsBarView: UIView {
    static let layoutDuration: TimeInterval = 0.3
    static let layoutControlPoints = (CGPoint(x: 1.0 / 3.0, y: 1), CGPoint(x: 2.0 / 3.0, y: 1))
    private static let layoutTiming = CAMediaTimingFunction(
        controlPoints: Float(layoutControlPoints.0.x), Float(layoutControlPoints.0.y),
        Float(layoutControlPoints.1.x), Float(layoutControlPoints.1.y)
    )
    static let swiftUILayoutAnimation = Animation.timingCurve(
        layoutControlPoints.0.x, layoutControlPoints.0.y,
        layoutControlPoints.1.x, layoutControlPoints.1.y,
        duration: layoutDuration
    )

    var onToggle: ((String) -> Void)?
    var onAddReaction: (() -> Void)?

    private var items: [ChatBubbleReaction] = []
    private var isInteractive = false
    private var showsAddButton = false
    private var buttons: [String: ChatReactionButtonView] = [:]
    private var addButton: AddReactionButton?
    private var disappearingButtons: [UIView] = []
    private var pendingLanding: (key: String, flight: ChatReactionFlight)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let view = super.hitTest(point, with: event)
        return view === self ? nil : view
    }

    static func measure(
        items: [ChatBubbleReaction],
        showsAddButton: Bool,
        width: CGFloat
    ) -> (size: CGSize, lastRowWidth: CGFloat) {
        if items.isEmpty {
            guard showsAddButton else { return (.zero, 0) }
            let size = AddReactionButton.size
            return (size, size.width)
        }
        let layout = ChatReactionLayout.layout(items, maximumWidth: max(1, width))
        return (layout.size, layout.lastRowWidth)
    }

    func configure(items: [ChatBubbleReaction], isInteractive: Bool, showsAddButton: Bool, animated: Bool) {
        let animates = animated && window != nil && bounds.width > 0
            && !UIAccessibility.isReduceMotionEnabled
        var previousFrames: [String: CGRect] = [:]
        for (key, button) in buttons {
            previousFrames[key] = Self.modelFrame(of: button)
        }
        let previousKeys = Set(buttons.keys)
        let previousOrder = self.items.map(\.key)
        self.items = items
        self.isInteractive = isInteractive
        self.showsAddButton = showsAddButton && isInteractive
        updateAddButton(animated: animates)

        let newKeys = Set(items.map(\.key))
        for key in previousKeys.subtracting(newKeys) {
            guard let button = buttons.removeValue(forKey: key) else { continue }
            if animates {
                disappear(button)
            } else {
                button.removeFromSuperview()
            }
        }

        let frames = layoutFrames()
        for (index, item) in items.enumerated() {
            let frame = frames[index]
            if let button = buttons[item.key] {
                button.configure(reaction: item, isIncoming: true, isInteractive: isInteractive, animated: animates)
                Self.place(button, at: frame)
                if animates, let previous = previousFrames[item.key], previous != frame {
                    move(button, from: previous, to: frame)
                    if let oldIndex = previousOrder.firstIndex(of: item.key), index < oldIndex {
                        bringSubviewToFront(button)
                    }
                }
            } else {
                let button = ChatReactionButtonView()
                button.addTarget(self, action: #selector(handleTap(_:)), for: .touchUpInside)
                button.configure(reaction: item, isIncoming: true, isInteractive: isInteractive)
                Self.place(button, at: frame)
                addSubview(button)
                buttons[item.key] = button
                if animates {
                    appear(button)
                }
            }
        }

        consumePendingLanding()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let frames = layoutFrames()
        for (index, item) in items.enumerated() {
            if let button = buttons[item.key] {
                Self.place(button, at: frames[index])
            }
        }
        if let addButton {
            Self.place(addButton, at: CGRect(origin: .zero, size: AddReactionButton.size))
        }
    }

    private static func place(_ view: UIView, at frame: CGRect) {
        view.bounds = CGRect(origin: view.bounds.origin, size: frame.size)
        view.center = CGPoint(x: frame.midX, y: frame.midY)
    }

    private static func modelFrame(of view: UIView) -> CGRect {
        CGRect(
            x: view.center.x - view.bounds.width / 2,
            y: view.center.y - view.bounds.height / 2,
            width: view.bounds.width,
            height: view.bounds.height
        )
    }

    private func updateAddButton(animated: Bool) {
        let wanted = showsAddButton && items.isEmpty
        if wanted {
            guard addButton == nil else { return }
            let button = AddReactionButton()
            button.addTarget(self, action: #selector(handleAddTap), for: .touchUpInside)
            Self.place(button, at: CGRect(origin: .zero, size: AddReactionButton.size))
            addSubview(button)
            addButton = button
            if animated {
                appear(button)
            }
        } else if let button = addButton {
            addButton = nil
            if animated {
                disappear(button)
            } else {
                button.removeFromSuperview()
            }
        }
    }

    @objc
    private func handleAddTap() {
        onAddReaction?()
    }

    private func layoutFrames() -> [CGRect] {
        guard !items.isEmpty else { return [] }
        return ChatReactionLayout.layout(items, maximumWidth: max(1, bounds.width)).frames
    }

    @objc
    private func handleTap(_ sender: ChatReactionButtonView) {
        guard let reaction = sender.reaction else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        onToggle?(reaction.key)
    }

    private func move(_ button: UIView, from: CGRect, to: CGRect) {
        let dx = from.midX - to.midX
        let dy = from.midY - to.midY
        if dx != 0 || dy != 0 {
            let position = CABasicAnimation(keyPath: "position")
            position.fromValue = NSValue(cgPoint: CGPoint(x: dx, y: dy))
            position.toValue = NSValue(cgPoint: .zero)
            position.isAdditive = true
            position.duration = Self.layoutDuration
            position.timingFunction = Self.layoutTiming
            button.layer.add(position, forKey: nil)
        }

        let dw = from.width - to.width
        let dh = from.height - to.height
        if dw != 0 || dh != 0 {
            let size = CABasicAnimation(keyPath: "bounds.size")
            size.fromValue = NSValue(cgSize: CGSize(width: dw, height: dh))
            size.toValue = NSValue(cgSize: .zero)
            size.isAdditive = true
            size.duration = Self.layoutDuration
            size.timingFunction = Self.layoutTiming
            button.layer.add(size, forKey: nil)
        }
    }

    private func appear(_ button: UIView) {
        let size = button.bounds.size
        let anchor = ChatReactionButtonView.emojiCenter(inButtonOfSize: size)
        let scale: CGFloat = 0.2
        var collapsed = CATransform3DMakeTranslation(
            (anchor.x - size.width / 2) * (1 - scale),
            (anchor.y - size.height / 2) * (1 - scale),
            0
        )
        collapsed = CATransform3DScale(collapsed, scale, scale, 1)

        let grow = CABasicAnimation(keyPath: "transform")
        grow.fromValue = NSValue(caTransform3D: collapsed)
        grow.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        grow.duration = 0.35
        grow.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)

        let opacity = CABasicAnimation(keyPath: "opacity")
        opacity.fromValue = 0
        opacity.toValue = 1
        opacity.duration = 0.25
        opacity.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

        button.layer.add(grow, forKey: "appear.transform")
        button.layer.add(opacity, forKey: "appear.opacity")
    }

    private func disappear(_ button: UIView) {
        button.isUserInteractionEnabled = false
        disappearingButtons.append(button)

        let collapse = CABasicAnimation(keyPath: "transform")
        collapse.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
        collapse.toValue = NSValue(caTransform3D: CATransform3DMakeScale(0.3, 0.3, 1))
        collapse.duration = Self.layoutDuration
        collapse.timingFunction = Self.layoutTiming

        let opacity = CABasicAnimation(keyPath: "opacity")
        opacity.fromValue = 1
        opacity.toValue = 0
        opacity.duration = 0.15
        opacity.timingFunction = CAMediaTimingFunction(name: .easeOut)
        opacity.fillMode = .forwards

        let group = CAAnimationGroup()
        group.animations = [collapse, opacity]
        group.duration = Self.layoutDuration
        group.fillMode = .forwards
        group.isRemovedOnCompletion = false
        group.delegate = ChatAnimationCompletion { [weak self, weak button] in
            guard let button else { return }
            button.removeFromSuperview()
            self?.disappearingButtons.removeAll { $0 === button }
        }
        button.layer.add(group, forKey: "disappear")
    }

    func land(_ flight: ChatReactionFlight, key: String) {
        pendingLanding?.flight.dissolve()
        pendingLanding = (key, flight)
        consumePendingLanding()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self, weak flight] in
            guard let self, let flight, let pending = self.pendingLanding, pending.flight === flight else { return }
            self.pendingLanding = nil
            flight.dissolve()
        }
    }

    private func consumePendingLanding() {
        guard let pending = pendingLanding,
              let button = buttons[pending.key],
              button.reaction?.isChosen == true else {
            return
        }
        pendingLanding = nil
        button.setEmojiHidden(true)
        pending.flight.land(on: { [weak self, weak button] in
            guard let self, let button, button.superview === self, let window = self.window else { return nil }
            return button.emojiLandingFrame(in: window)
        }, completion: { [weak button] landed in
            button?.setEmojiHidden(false)
            if landed {
                button?.bumpEmoji(peak: 1.15)
            }
        })
    }
}

@MainActor
final class ReactionsBarHandle {
    fileprivate(set) weak var view: ReactionsBarView?
}

struct ReactionsBar: UIViewRepresentable {
    let reactions: ReactionSummary
    let isInteractive: Bool
    let showsAddButton: Bool
    let handle: ReactionsBarHandle
    let onToggle: (String) -> Void
    let onAddReaction: () -> Void

    static func items(from reactions: ReactionSummary) -> [ChatBubbleReaction] {
        let mine = reactions.isMineKnown ? reactions.mine : nil
        return reactions.counts.map { count in
            ChatBubbleReaction(
                key: count.emoji,
                emoji: ChatReactionCatalog.display(for: count.emoji),
                count: count.count,
                isChosen: count.emoji == mine
            )
        }
    }

    func makeUIView(context: Context) -> ReactionsBarView {
        let view = ReactionsBarView()
        view.configure(
            items: Self.items(from: reactions),
            isInteractive: isInteractive,
            showsAddButton: showsAddButton,
            animated: false
        )
        handle.view = view
        return view
    }

    func updateUIView(_ uiView: ReactionsBarView, context: Context) {
        handle.view = uiView
        uiView.onToggle = onToggle
        uiView.onAddReaction = onAddReaction
        uiView.configure(
            items: Self.items(from: reactions),
            isInteractive: isInteractive,
            showsAddButton: showsAddButton,
            animated: true
        )
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ReactionsBarView, context: Context) -> CGSize? {
        let items = Self.items(from: reactions)
        let width = proposal.width ?? ReactionsBarView.measure(
            items: items,
            showsAddButton: showsAddButton,
            width: .greatestFiniteMagnitude
        ).size.width
        let height = ReactionsBarView.measure(items: items, showsAddButton: showsAddButton, width: width).size.height
        return CGSize(width: width, height: height)
    }
}
