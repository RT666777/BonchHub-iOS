import UIKit
import Combine

@MainActor
final class PresenceDotView: UIView {
    private let core = UIView()
    private let diameter: CGFloat

    private var pendingUserId: String?
    private var trackedUserId: String? {
        didSet {
            guard trackedUserId != oldValue else { return }
            observe(trackedUserId)
        }
    }
    private var cancellable: AnyCancellable?

    var ringColor: UIColor {
        didSet { core.layer.borderColor = ringColor.cgColor }
    }

    init(diameter: CGFloat = 14, ringColor: UIColor) {
        self.ringColor = ringColor
        self.diameter = diameter
        super.init(frame: CGRect(x: 0, y: 0, width: diameter, height: diameter))

        isUserInteractionEnabled = false

        core.backgroundColor = PresenceStyle.onlineGreenUIColor
        core.layer.borderColor = ringColor.cgColor
        core.layer.borderWidth = Self.ringWidth(forSide: diameter)
        addSubview(core)

        alpha = 0
        isHidden = true

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: PresenceDotView, _) in
            view.core.layer.borderColor = view.ringColor.cgColor
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: diameter, height: diameter)
    }

    private static func ringWidth(forSide side: CGFloat) -> CGFloat {
        max(1.5, side * 0.16)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        core.frame = bounds
        let side = min(bounds.width, bounds.height)
        core.layer.cornerRadius = side / 2
        core.layer.borderWidth = Self.ringWidth(forSide: side)
    }

    func setRingColor(_ color: UIColor, duration: TimeInterval) {
        let fromColor = core.layer.presentation()?.borderColor ?? core.layer.borderColor
        ringColor = color
        guard duration > 0, window != nil else {
            core.layer.removeAnimation(forKey: "ringColor")
            return
        }
        let animation = CABasicAnimation(keyPath: "borderColor")
        animation.fromValue = fromColor
        animation.toValue = core.layer.borderColor
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        core.layer.add(animation, forKey: "ringColor")
    }

    func setUserId(_ userId: String?) {
        pendingUserId = userId
        reconcile()
    }

    func settleWithoutAnimation() {
        updateVisibility(animated: false)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        reconcile()
    }

    private func reconcile() {
        let desired = window != nil ? pendingUserId : nil
        if desired != trackedUserId {
            if let old = trackedUserId {
                PresenceStore.shared.release(old)
            }
            trackedUserId = desired
            if let new = desired {
                PresenceStore.shared.retain(new)
            }
        }
        updateVisibility(animated: false)
    }

    private func observe(_ userId: String?) {
        cancellable = nil
        guard let userId else { return }
        cancellable = PresenceStore.shared.presencePublisher(for: userId)
            .map { $0?.online == true }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] online in self?.setOnline(online, animated: true) }
    }

    private func updateVisibility(animated: Bool = false) {
        let online = trackedUserId
            .flatMap { PresenceStore.shared.presence(for: $0)?.online } ?? false
        setOnline(online, animated: animated)
    }

    private func setOnline(_ online: Bool, animated: Bool) {
        let target: CGFloat = online ? 1 : 0
        guard alpha != target || isHidden == online else { return }

        isHidden = false
        guard animated, window != nil else {
            alpha = target
            isHidden = !online
            return
        }

        PresenceMotion.run({ [weak self] in
            self?.alpha = target
        }, completion: { [weak self] in
            guard let self, self.alpha == target else { return }
            self.isHidden = !online
        })
    }

    deinit {
        if let id = trackedUserId {
            Task { @MainActor in PresenceStore.shared.release(id) }
        }
    }
}
