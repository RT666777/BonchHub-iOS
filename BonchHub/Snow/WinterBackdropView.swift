import SwiftUI
import UIKit

final class WinterBackdropView: UIView {
    var mood: WinterMood {
        didSet { if mood != oldValue { lookDidChange() } }
    }
    var isLush = false {
        didSet { if isLush != oldValue { lookDidChange() } }
    }
    var groundY: CGFloat? {
        didSet { if groundY != oldValue { lookDidChange() } }
    }

    private let skyLayer = CAGradientLayer()
    private let snowView = UIView()
    private let metalLayer = CAMetalLayer()
    private var isConfigured = false
    private var isFullScreen = false

    init(mood: WinterMood, base: UIColor) {
        self.mood = mood
        super.init(frame: .zero)
        backgroundColor = base
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        clipsToBounds = true
        layer.addSublayer(skyLayer)
        snowView.alpha = 0
        snowView.layer.addSublayer(metalLayer)
        addSubview(snowView)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitDisplayScale.self, UITraitUserInterfaceLevel.self]) { (self: Self, _) in
            self.setNeedsLayout()
            self.lookDidChange()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @discardableResult
    static func install(in view: UIView, mood: WinterMood, base: UIColor) -> WinterBackdropView {
        let backdrop = WinterBackdropView(mood: mood, base: base)
        backdrop.frame = view.bounds
        backdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.insertSubview(backdrop, at: 0)
        return backdrop
    }

    var canSnow: Bool {
        WinterWeather.shared.isSnowing && window != nil && isFullScreen
    }

    var isOnScreen: Bool {
        guard let window else { return false }
        return convert(bounds, to: window).intersects(window.bounds.insetBy(dx: 1, dy: 1))
    }

    var target: SnowRenderLoop.Target {
        SnowRenderLoop.Target(
            layer: metalLayer,
            size: bounds.size,
            look: SnowFrame.Look(
                mood: mood,
                isDark: traitCollection.userInterfaceStyle == .dark,
                isLush: isLush,
                groundY: groundY.map(Double.init)
            )
        )
    }

    func weatherDidChange() {
        updateSky()
        updateSnow(animated: true)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else {
            snowView.alpha = 0
            WinterWeather.shared.remove(self)
            return
        }
        WinterWeather.shared.add(self)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let window, bounds.width > 0, bounds.height > 0 else { return }
        let top = convert(CGPoint.zero, to: window).y
        isFullScreen = abs(bounds.width - window.bounds.width) < 1
            && bounds.height > window.bounds.height * 0.9
            && abs(top) < 20

        let scale = min(traitCollection.displayScale, 2)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        snowView.frame = bounds
        metalLayer.frame = snowView.bounds
        metalLayer.contentsScale = scale
        if isFullScreen {
            metalLayer.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        }
        CATransaction.commit()
        updateSky()
        updateSnow(animated: false)
        WinterWeather.shared.refreshTargets()
    }

    private func lookDidChange() {
        guard window != nil else { return }
        updateSky()
        WinterWeather.shared.refreshTargets()
    }

    private func updateSnow(animated: Bool) {
        let isShown = canSnow
        if isShown, !isConfigured, let renderer = SnowRenderer.shared {
            renderer.configure(metalLayer)
            isConfigured = true
        }
        let alpha: CGFloat = isShown ? 1 : 0
        guard snowView.alpha != alpha else { return }
        guard animated else {
            snowView.alpha = alpha
            return
        }
        UIView.animate(withDuration: isShown ? 1.2 : 0.5, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.snowView.alpha = alpha
        }
    }

    func updateSky() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        guard WinterWeather.shared.isWinter, mood != .chat, bounds.height > 0 else {
            skyLayer.isHidden = true
            return
        }
        skyLayer.isHidden = false
        let sky = WinterSky.now().colors(isDark: traitCollection.userInterfaceStyle == .dark)
        let top = Self.color(sky.top), horizon = Self.color(sky.horizon)

        if mood == .scene, let groundY, groundY > 0 {
            skyLayer.frame = CGRect(x: 0, y: 0, width: bounds.width, height: min(groundY, bounds.height))
            skyLayer.colors = [top.cgColor, horizon.cgColor]
            skyLayer.locations = [0, 1]
            return
        }
        let share: CGFloat = mood == .quiet || !isFullScreen ? 0.3 : 0.42
        let strength: CGFloat = isFullScreen ? (mood == .quiet ? 0.75 : 1) : 0.5
        skyLayer.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height * share)
        skyLayer.colors = [
            top.withAlphaComponent(strength).cgColor,
            horizon.withAlphaComponent(strength * 0.85).cgColor,
            horizon.withAlphaComponent(strength * 0.3).cgColor,
            horizon.withAlphaComponent(0).cgColor,
        ]
        skyLayer.locations = [0, 0.5, 0.8, 1]
    }

    private static func color(_ rgb: WinterSky.RGB) -> UIColor {
        UIColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1)
    }
}

struct WinterBackdrop: UIViewRepresentable {
    var mood: WinterMood = .quiet
    var base: UIColor = .systemGroupedBackground
    var isLush = false
    var groundY: CGFloat?

    func makeUIView(context: Context) -> WinterBackdropView {
        WinterBackdropView(mood: mood, base: base)
    }

    func updateUIView(_ view: WinterBackdropView, context: Context) {
        view.mood = mood
        view.isLush = isLush
        view.groundY = groundY
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: WinterBackdropView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

extension View {
    func winterBackground(_ mood: WinterMood = .quiet, base: UIColor = .systemGroupedBackground) -> some View {
        background {
            WinterBackdrop(mood: mood, base: base)
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
    }

    func winterListBackground(_ mood: WinterMood = .quiet, base: UIColor = .systemGroupedBackground) -> some View {
        scrollContentBackground(.hidden)
            .winterBackground(mood, base: base)
    }
}
