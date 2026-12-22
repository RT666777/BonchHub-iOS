import SwiftUI
import UIKit

struct ProfileCardSlot<Card: View>: View {
    let stage: ProfileCardStage
    var identity: String? = nil
    var stickerPasses: UniversityCardStickerPasses = .noStickers
    @ViewBuilder var card: () -> Card
    private var providesCard = true

    init(
        stage: ProfileCardStage,
        identity: String? = nil,
        stickerPasses: UniversityCardStickerPasses = .noStickers,
        @ViewBuilder card: @escaping () -> Card
    ) {
        self.stage = stage
        self.identity = identity
        self.stickerPasses = stickerPasses
        self.card = card
    }

    var body: some View {
        Color.clear
            .aspectRatio(UniversityCardView.aspectRatio, contentMode: .fit)
            .frame(maxWidth: UniversityCardView.maxWidth)
            .overlay(ProfileCardSlotProbe(
                stage: stage, card: providesCard ? AnyView(card()) : nil,
                identity: identity, stickerPasses: stickerPasses
            ))
            .frame(maxWidth: .infinity)
    }
}

extension ProfileCardSlot where Card == EmptyView {
    init(stage: ProfileCardStage) {
        self.stage = stage
        self.identity = nil
        self.stickerPasses = .noStickers
        self.card = { EmptyView() }
        self.providesCard = false
    }
}

struct ProfileCardContent<Card: View>: UIViewRepresentable {
    let stage: ProfileCardStage
    var identity: String?
    var stickerPasses: UniversityCardStickerPasses = .noStickers
    @ViewBuilder var card: () -> Card

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        stage.setFinishIdentity(identity)
        stage.setCard(AnyView(card()), stickerPasses: stickerPasses)
    }
}

private struct ProfileCardSlotProbe: UIViewRepresentable {
    let stage: ProfileCardStage
    let card: AnyView?
    let identity: String?
    let stickerPasses: UniversityCardStickerPasses

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.stage = stage
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.stage = stage
        if let card {
            stage.setFinishIdentity(identity)
            stage.setCard(card, stickerPasses: stickerPasses)
        }
        uiView.report()
    }

    final class ProbeView: UIView {
        var stage: ProfileCardStage?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
            if window != nil { stage?.scrollViewDidReturnToWindow() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        func report() {
            guard let stage, window != nil, let scrollView = enclosingScrollView else { return }
            stage.attach(to: scrollView, parent: owningViewController)
            stage.updateCardRect(convert(bounds, to: scrollView), in: scrollView)
        }

        private var enclosingScrollView: UIScrollView? {
            sequence(first: self as UIView, next: { $0.superview })
                .lazy
                .compactMap { $0 as? UIScrollView }
                .first
        }

        private var owningViewController: UIViewController? {
            sequence(first: self as UIResponder, next: { $0.next })
                .lazy
                .compactMap { $0 as? UIViewController }
                .first
        }
    }
}
