import UIKit

final class ComposerSendFlight: NSObject {
    private struct Flight {
        let rowID: String
        let sourceFrame: CGRect
        let remaining: TimelineScrollPhysics.Motion
        weak var rowView: ChatMessageRowView?
        weak var bubbleView: ChatBubbleView?
    }

    private unowned let overlay: UIView
    private let rowFrame: (String) -> CGRect?

    private var flight: Flight?
    private var link: CADisplayLink?

    init(overlay: UIView, rowFrame: @escaping (String) -> CGRect?) {
        self.overlay = overlay
        self.rowFrame = rowFrame
    }

    deinit {
        link?.invalidate()
    }

    var isFlying: Bool { flight != nil }

    func start(
        rowID: String,
        rowView: ChatMessageRowView,
        sourceFrame: CGRect
    ) {
        finish()

        let bubble = rowView.lendBubbleForFlight(to: overlay)
        flight = Flight(
            rowID: rowID,
            sourceFrame: sourceFrame,
            remaining: .init(offset: 1, startedAt: CACurrentMediaTime()),
            rowView: rowView,
            bubbleView: bubble
        )

        let link = CADisplayLink(target: self, selector: #selector(step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link

        step()
    }

    func finish() {
        link?.invalidate()
        link = nil
        flight?.rowView?.takeBubbleBack()
        flight = nil
    }

    @objc
    private func step() {
        guard let flight,
              let rowView = flight.rowView,
              let bubble = flight.bubbleView,
              let rowFrame = rowFrame(flight.rowID) else {
            finish()
            return
        }

        let bubbleInRow = rowView.bubbleFrameInRow
        let target = CGRect(
            x: rowFrame.minX + bubbleInRow.minX,
            y: rowFrame.minY + bubbleInRow.minY,
            width: bubbleInRow.width,
            height: bubbleInRow.height
        )
        guard target.width > 1, target.height > 1 else {
            finish()
            return
        }
        bubble.frame = target

        let now = CACurrentMediaTime()
        let remaining = max(0, flight.remaining.offset(at: now))
        let progress = 1 - remaining
        let isLanded = remaining < 0.001

        let source = flight.sourceFrame
        let backgroundScaleX = 1 + (source.width / target.width - 1) * remaining
        let backgroundScaleY = 1 + (source.height / target.height - 1) * remaining
        let contentScale = 1 + (min(1, source.height / target.height) - 1) * remaining
        let translationX = (source.midX - target.midX) * remaining
        let translationY = (source.midY - target.midY) * remaining

        var background = CATransform3DMakeTranslation(translationX, translationY, 0)
        background = CATransform3DScale(background, backgroundScaleX, backgroundScaleY, 1)

        var content = CATransform3DMakeTranslation(translationX, translationY, 0)
        content = CATransform3DScale(content, contentScale, contentScale, 1)

        bubble.setFlightTransforms(background: background, content: content)
        bubble.setTransitionPresentation(
            backgroundAlpha: min(1, progress * 2),
            contentAlpha: 1
        )

        if isLanded {
            finish()
        }
    }
}
