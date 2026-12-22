import Combine
import SwiftUI
import UIKit

@MainActor
final class ListRowHeightReveal: ObservableObject {
    @Published private(set) var height: CGFloat?

    private var onProgress: ((CGFloat) -> Void)?
    private var onFinish: (() -> Void)?
    private var from: CGFloat = 0
    private var to: CGFloat = 0
    private var startTime: CFTimeInterval = 0
    private var link: CADisplayLink?

    var isRunning: Bool { link != nil }

    func run(
        from: CGFloat,
        to: CGFloat,
        onProgress: ((CGFloat) -> Void)? = nil,
        onFinish: (() -> Void)? = nil
    ) {
        let start = height ?? from
        stopLink()
        self.from = start
        self.to = to
        self.onProgress = onProgress
        self.onFinish = onFinish
        height = start
        startTime = CACurrentMediaTime()

        let link = CADisplayLink(target: self, selector: #selector(step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func step() {
        let elapsed = CACurrentMediaTime() - startTime
        guard elapsed < RowRevealSpring.settleTime else { return finish() }
        let progress = RowRevealSpring.progress(at: elapsed)
        onProgress?(progress)
        height = from + (to - from) * progress
    }

    private func finish() {
        stopLink()
        onProgress?(1)
        let onFinish = onFinish
        self.onProgress = nil
        self.onFinish = nil
        height = nil
        onFinish?()
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
    }

    deinit {
        link?.invalidate()
    }
}

extension View {
    func revealedHeight(_ reveal: ListRowHeightReveal) -> some View {
        modifier(RevealedHeight(reveal: reveal))
    }
}

private struct RevealedHeight: ViewModifier {
    @ObservedObject var reveal: ListRowHeightReveal

    func body(content: Content) -> some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .frame(height: reveal.height, alignment: .top)
            .clipShape(Rectangle().inset(by: reveal.height == nil ? -1000 : 0))
    }
}
