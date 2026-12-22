import SwiftUI
import UIKit

@MainActor
final class CardStickerEditorContext {
    static let shared = CardStickerEditorContext()

    struct OwnCard: Equatable {
        let userId: String
        let name: String
        let role: String
        let group: String?
        let idNumber: String?
        let avatarURL: String?
        let statusEmojiURL: String?
        let friends: Int?
        let followers: Int?
    }

    var ownCard: OwnCard?
}

final class CardStickerEditorCardView: UIView {
    private let mount = CardStickerEditorMountView()
    private let host = UIHostingController<AnyView>(rootView: AnyView(EmptyView()))
    private let tilt: ProfileCardTiltController
    private let finishMask = UniversityCardFinishMask()
    private let card: CardStickerEditorContext.OwnCard
    private(set) var stickers: [UniversityCardSticker] = []
    private var isRenderingNow = false

    init(card: CardStickerEditorContext.OwnCard) {
        self.card = card
        host.view.backgroundColor = .clear
        host.safeAreaRegions = []
        host.view.insetsLayoutMarginsFromSafeArea = false
        host.view.isUserInteractionEnabled = false
        tilt = ProfileCardTiltController(mountView: mount, content: host.view, interactive: false)
        super.init(frame: .zero)
        mount.tilt = tilt
        mount.isUserInteractionEnabled = false
        addSubview(mount)

        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.16
        layer.shadowRadius = 22
        layer.shadowOffset = CGSize(width: 0, height: 14)

        finishMask.traits = { [weak self] in self?.traitCollection }
        finishMask.onChange = { [weak self] in self?.applyMask() }
        tilt.onTraitsChange = { [weak self] in self?.finishMask.traitsDidChange() }
        tilt.setFinishSeed(ProfileCardFinishUniforms.seed(for: card.idNumber))
        rebuild()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func attach(to parent: UIViewController) {
        guard host.parent !== parent else { return }
        parent.addChild(host)
        host.didMove(toParent: parent)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        mount.frame = bounds
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: UniversityCardView.cornerRadius).cgPath
        finishMask.update(size: bounds.size)
    }

    func setStickers(_ stickers: [UniversityCardSticker], renderMetalNow: Bool) {
        guard stickers != self.stickers else { return }
        if let settling = stickers.first(where: \.isSettling),
           !self.stickers.contains(where: { $0.id == settling.id && $0.isSettling }),
           bounds.width > 0 {
            let placement = settling.placement
            let side = placement.size * bounds.width
            tilt.settleSticker(
                at: CGPoint(x: placement.x * bounds.width, y: placement.y * bounds.height),
                reach: side * 0.72 + 12
            )
        }
        self.stickers = stickers
        rebuild()
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        if renderMetalNow {
            isRenderingNow = true
            finishMask.renderNow()
            isRenderingNow = false
        }
    }

    private func rebuild() {
        let band = card.friends.map { friends in
            UniversityCardFriendsBand(friends: friends, followers: card.followers ?? 0, isOwn: true, onTap: {})
        }
        let view = UniversityCardView(
            name: card.name,
            role: card.role,
            group: card.group,
            idNumber: card.idNumber,
            avatarURL: card.avatarURL,
            statusEmojiURL: card.statusEmojiURL,
            friendsBand: band,
            stickers: stickers
        )
        host.rootView = AnyView(view)
        finishMask.update(card: AnyView(view), stickerPasses: stickers.finishPasses)
    }

    private func applyMask() {
        tilt.setMask(finishMask.textures, size: finishMask.size, fades: !isRenderingNow)
    }
}

private final class CardStickerEditorMountView: UIView {
    weak var tilt: ProfileCardTiltController?

    override func layoutSubviews() {
        super.layoutSubviews()
        tilt?.boundsDidChange()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        tilt?.visibilityDidChange()
    }
}
