import UIKit

final class WinterWeather {
    static let shared = WinterWeather()

    private(set) var isWinter = false
    private(set) var isSnowing = false

    private let backdrops = NSHashTable<WinterBackdropView>.weakObjects()
    private lazy var loop: SnowRenderLoop? = SnowRenderer.shared.map(SnowRenderLoop.init(renderer:))
    private var observers: [any NSObjectProtocol] = []
    private var isActive = false
    private var visibilityTimer: Timer?
    private var lastShake: CFTimeInterval = 0

    private init() {}

    func start() {
        guard observers.isEmpty else { return }
        let names: [Notification.Name] = [
            UIApplication.didBecomeActiveNotification,
            UIApplication.willResignActiveNotification,
            UIApplication.significantTimeChangeNotification,
            UIAccessibility.reduceMotionStatusDidChangeNotification,
            UIAccessibility.voiceOverStatusDidChangeNotification,
            .NSProcessInfoPowerStateDidChange,
            ProcessInfo.thermalStateDidChangeNotification,
            UserDefaults.didChangeNotification,
            UIWindow.didBecomeVisibleNotification,
            UIWindow.didBecomeHiddenNotification,
        ]
        for name in names {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                let name = notification.name
                MainActor.assumeIsolated { self?.conditionsChanged(name) }
            })
        }
        isActive = UIApplication.shared.applicationState == .active
        refreshConditions()
    }

    func gust(towardLeading: Bool) {
        loop?.send(.gust(towardLeading ? -230 : 230))
    }

    func puff(at point: CGPoint, spread: CGFloat) {
        loop?.send(.puff(x: point.x, y: point.y, spread: spread, count: 16))
    }

    func shakeGround() {
        let now = CACurrentMediaTime()
        guard isSnowing, now - lastShake > 1.2 else { return }
        lastShake = now
        loop?.send(.shakeGround)
    }

    func add(_ backdrop: WinterBackdropView) {
        backdrops.add(backdrop)
        refreshTargets()
    }

    func remove(_ backdrop: WinterBackdropView) {
        backdrops.remove(backdrop)
        refreshTargets()
    }

    func refreshTargets() {
        guard let loop else { return }
        let ready = backdrops.allObjects.filter { $0.canSnow }
        let top = ready.compactMap { $0.window?.windowLevel.rawValue }.max()
        let candidates = ready.filter { $0.window?.windowLevel.rawValue == top }
        let visible = candidates.filter(\.isOnScreen)

        var targets: [ObjectIdentifier: SnowRenderLoop.Target] = [:]
        for backdrop in visible {
            targets[ObjectIdentifier(backdrop)] = backdrop.target
        }
        loop.setTargets(targets)
        if isActive, isSnowing, !targets.isEmpty {
            loop.start()
        } else {
            loop.stop()
        }
        updateVisibilityTimer(isNeeded: isActive && isSnowing && candidates.count > 1)
    }

    private func updateVisibilityTimer(isNeeded: Bool) {
        guard isNeeded != (visibilityTimer != nil) else { return }
        visibilityTimer?.invalidate()
        visibilityTimer = nil
        guard isNeeded else { return }
        let timer = Timer(timeInterval: 0.2, repeats: true) { _ in
            MainActor.assumeIsolated { WinterWeather.shared.refreshTargets() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        visibilityTimer = timer
    }

    private func conditionsChanged(_ name: Notification.Name) {
        switch name {
        case UIApplication.didBecomeActiveNotification: isActive = true
        case UIApplication.willResignActiveNotification: isActive = false
        default: break
        }
        refreshConditions()
        if name == UIApplication.didBecomeActiveNotification {
            backdrops.allObjects.forEach { $0.updateSky() }
        }
    }

    private func refreshConditions() {
        let winter = SnowSettings.isAvailable && SnowSettings.isEnabled
        let snowing = winter && Self.allowsMotion
        if winter != isWinter || snowing != isSnowing {
            isWinter = winter
            isSnowing = snowing
            backdrops.allObjects.forEach { $0.weatherDidChange() }
        }
        refreshTargets()
    }

    private static var allowsMotion: Bool {
        guard UserDefaults.standard.object(forKey: "isAnimationsEnabled") as? Bool ?? true else { return false }
        guard !UIAccessibility.isReduceMotionEnabled, !UIAccessibility.isVoiceOverRunning else { return false }
        let process = ProcessInfo.processInfo
        guard !process.isLowPowerModeEnabled else { return false }
        return process.thermalState == .nominal || process.thermalState == .fair
    }
}
