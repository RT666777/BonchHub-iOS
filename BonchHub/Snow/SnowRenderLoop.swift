import Foundation
import QuartzCore
import os

nonisolated final class SnowRenderLoop: NSObject, @unchecked Sendable {
    struct Target {
        let layer: CAMetalLayer
        var size: CGSize
        var look: SnowFrame.Look
    }

    private struct State {
        var targets: [ObjectIdentifier: Target] = [:]
        var events: [Event] = []
        var runLoop: CFRunLoop?
        var generation = 0
        var isRunning = false
    }

    enum Event {
        case gust(Double)
        case puff(x: Double, y: Double, spread: Double, count: Int)
        case shakeGround
    }

    private let renderer: SnowRenderer
    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    private let weather = OSAllocatedUnfairLock<SnowSimulation?>(uncheckedState: nil)

    init(renderer: SnowRenderer) {
        self.renderer = renderer
    }

    func setTargets(_ targets: [ObjectIdentifier: Target]) {
        state.withLockUnchecked { $0.targets = targets }
    }

    func send(_ event: Event) {
        state.withLockUnchecked {
            guard $0.isRunning, $0.events.count < 8 else { return }
            $0.events.append(event)
        }
    }

    func start() {
        let generation: Int? = state.withLockUnchecked {
            guard !$0.isRunning else { return nil }
            $0.isRunning = true
            $0.generation += 1
            return $0.generation
        }
        guard let generation else { return }
        let thread = Thread { [self] in run(generation: generation) }
        thread.name = "Snow"
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    func stop() {
        let runLoop = state.withLockUnchecked { state -> CFRunLoop? in
            guard state.isRunning else { return nil }
            let current = state.runLoop
            state.isRunning = false
            state.generation += 1
            state.events.removeAll()
            state.runLoop = nil
            return current
        }
        if let runLoop { CFRunLoopStop(runLoop) }
    }

    private func run(generation: Int) {
        let isCurrent = state.withLockUnchecked { state -> Bool in
            guard state.generation == generation else { return false }
            state.runLoop = CFRunLoopGetCurrent()
            return true
        }
        guard isCurrent else { return }

        let ticker = Ticker { [weak self] delta in self?.tick(delta) }
        let link = CADisplayLink(target: ticker, selector: #selector(Ticker.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .current, forMode: .default)
        while state.withLockUnchecked({ $0.generation == generation }) {
            CFRunLoopRunInMode(.defaultMode, 1, false)
        }
        link.invalidate()
    }

    private final class Ticker: NSObject {
        private let onTick: (Double) -> Void
        private var last: CFTimeInterval = 0

        init(onTick: @escaping (Double) -> Void) {
            self.onTick = onTick
        }

        @objc func tick(_ link: CADisplayLink) {
            let delta = last == 0 ? 0 : min(max(link.targetTimestamp - last, 0), 0.05)
            last = link.targetTimestamp
            autoreleasepool { onTick(delta) }
        }
    }

    private func tick(_ delta: Double) {
        let (targets, events) = state.withLockUnchecked { state -> ([Target], [Event]) in
            defer { state.events.removeAll() }
            return (state.isRunning ? Array(state.targets.values) : [], state.events)
        }
        guard let field = targets.first?.size, field.width > 0, field.height > 0 else { return }

        let frames: [SnowFrame] = weather.withLockUnchecked { current in
            var snow = current ?? SnowSimulation(
                width: field.width, height: field.height, seed: .random(in: .min ... .max)
            )
            snow.resize(width: field.width, height: field.height)
            snow.groundY = targets.compactMap(\.look.groundY).first
            for event in events {
                switch event {
                case let .gust(strength): snow.addGust(strength: strength)
                case let .puff(x, y, spread, count): snow.puff(x: x, y: y, spread: spread, count: count)
                case .shakeGround: snow.shakeGround()
                }
            }
            snow.step(delta)
            current = snow
            return targets.map { SnowFrame(snow, look: $0.look) }
        }
        for (target, frame) in zip(targets, frames) {
            renderer.draw(frame, size: target.size, isDark: target.look.isDark, in: target.layer)
        }
    }
}
