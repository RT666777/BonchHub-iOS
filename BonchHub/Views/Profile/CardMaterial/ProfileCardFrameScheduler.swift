import QuartzCore
import UIKit

@MainActor
protocol ProfileCardFrameDrawing: AnyObject {
    func drawMetal(into frame: ProfileCardRenderer.Frame)
}

@MainActor
final class ProfileCardFrameScheduler {
    static let shared = ProfileCardFrameScheduler()

    private let pending = NSHashTable<AnyObject>.weakObjects()
    private var isCollecting = true
    private var observers: [CFRunLoopObserver] = []

    private static let drawOrder: CFIndex = 1_000_000

    private init() {
        let loop = CFRunLoopGetMain()
        let draw = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault,
            CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue,
            true,
            Self.drawOrder
        ) { _, _ in
            MainActor.assumeIsolated { ProfileCardFrameScheduler.shared.drawPending() }
        }
        let collect = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault,
            CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeTimers.rawValue
                | CFRunLoopActivity.entry.rawValue,
            true,
            0
        ) { _, _ in
            MainActor.assumeIsolated { ProfileCardFrameScheduler.shared.isCollecting = true }
        }
        for observer in [draw, collect].compactMap({ $0 }) {
            CFRunLoopAddObserver(loop, observer, .commonModes)
            observers.append(observer)
        }
    }

    func setNeedsDraw(_ target: ProfileCardFrameDrawing) {
        guard isCollecting else {
            drawNow(target)
            return
        }
        pending.add(target)
    }

    func drawNow(_ target: ProfileCardFrameDrawing) {
        pending.remove(target)
        let frame = ProfileCardRenderer.Frame()
        target.drawMetal(into: frame)
        frame.commit()
    }

    private func drawPending() {
        isCollecting = false
        guard pending.count > 0 else { return }
        let targets = pending.allObjects
        pending.removeAllObjects()
        let frame = ProfileCardRenderer.Frame()
        for case let target as ProfileCardFrameDrawing in targets {
            target.drawMetal(into: frame)
        }
        frame.commit()
    }
}
