import UIKit

@MainActor
final class GroupFileMessageTransition {
    struct Track {
        let itemID: String
        let from: CGFloat
        let to: CGFloat
    }

    var cellForItem: (String) -> GroupFileCell? = { _ in nil }
    var relayout: () -> Void = {}
    var onProgress: (CGFloat) -> Void = { _ in }
    var onFinish: ([String]) -> Void = { _ in }

    private var tracks: [Track] = []
    private var link: CADisplayLink?
    private var startTime: CFTimeInterval = 0

    var isRunning: Bool { link != nil }

    func start(_ tracks: [Track]) {
        finish()
        guard !tracks.isEmpty else { return }
        self.tracks = tracks
        startTime = CACurrentMediaTime()

        let link = CADisplayLink(target: self, selector: #selector(step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func finish() {
        guard let link else { return }
        link.invalidate()
        self.link = nil
        apply(progress: 1)
        let finished = tracks.map(\.itemID)
        for id in finished {
            cellForItem(id)?.finishMessageTransition()
        }
        tracks = []
        relayout()
        onFinish(finished)
    }

    @objc private func step() {
        let elapsed = CACurrentMediaTime() - startTime
        guard elapsed < RowRevealSpring.settleTime else {
            finish()
            return
        }
        apply(progress: RowRevealSpring.progress(at: elapsed))
    }

    private func apply(progress: CGFloat) {
        tracks.removeAll { track in
            guard let cell = cellForItem(track.itemID), cell.isInMessageTransition else { return true }
            cell.setMessageTransitionHeight(track.from + (track.to - track.from) * progress)
            return false
        }
        relayout()
        onProgress(progress)
    }
}
