import UIKit

struct AwardsGridLayout: Equatable {
    static let minimumColumns = 3
    static let spacing: CGFloat = 10
    static let maxTileSide: CGFloat = 132

    let width: CGFloat
    let columns: Int
    let side: CGFloat

    init(width: CGFloat) {
        self.width = width
        let spacing = Self.spacing
        let fitting = Int(((width + spacing) / (Self.maxTileSide + spacing)).rounded(.up))
        columns = max(Self.minimumColumns, fitting)
        let raw = (width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        side = max(0, floor(raw))
    }

    func height(itemCount: Int) -> CGFloat {
        guard itemCount > 0, side > 0 else { return 0 }
        let rows = (itemCount + columns - 1) / columns
        return CGFloat(rows) * side + CGFloat(rows - 1) * Self.spacing
    }

    func contentWidth(itemCount: Int) -> CGFloat {
        let used = min(columns, max(itemCount, 0))
        guard used > 0 else { return 0 }
        return CGFloat(used) * side + CGFloat(used - 1) * Self.spacing
    }

    var centersContent: Bool { columns > Self.minimumColumns }

    func leadingInset(itemCount: Int) -> CGFloat {
        guard centersContent else { return 0 }
        return max(0, floor((width - contentWidth(itemCount: itemCount)) / 2))
    }

    func frame(at index: Int, itemCount: Int) -> CGRect {
        let row = index / columns
        let column = index % columns
        let leading = leadingInset(itemCount: itemCount)
        return CGRect(
            x: leading + CGFloat(column) * (side + Self.spacing),
            y: CGFloat(row) * (side + Self.spacing),
            width: side,
            height: side
        )
    }
}

final class AwardsGridView: UIView {

    var onSelect: ((UserAward) -> Void)?
    var menuProvider: ((UserAward) -> UIMenu?)?

    private var orderedIds: [UserAward.ID] = []
    private var tilesById: [UserAward.ID: AwardTileView] = [:]
    private var awardsById: [UserAward.ID: UserAward] = [:]
    private var hasLaidOut = false
    private var freshTileIds: Set<UserAward.ID> = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        if #available(iOS 26.0, *) {
            cornerConfiguration = .corners(radius: .containerConcentric(minimum: AwardTileView.cornerRadius))
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var tileCornerRadius: CGFloat {
        if #available(iOS 26.0, *) {
            return effectiveRadius(corner: .topLeft)
        }
        return AwardTileView.cornerRadius
    }

    static func height(forWidth width: CGFloat, itemCount: Int) -> CGFloat {
        guard width > 0 else { return 0 }
        return AwardsGridLayout(width: width).height(itemCount: itemCount)
    }

    func configure(awards: [UserAward], showsOwnerMarks: Bool) {
        let newIds = awards.map(\.id)
        let orderChanged = newIds != orderedIds
        let countChanged = newIds.count != orderedIds.count
        let removedIds = Set(orderedIds).subtracting(newIds)

        for id in removedIds {
            guard let tile = tilesById.removeValue(forKey: id) else { continue }
            UIView.animate(withDuration: 0.2, animations: { tile.alpha = 0 }, completion: { _ in
                tile.removeFromSuperview()
            })
        }

        awardsById = Dictionary(uniqueKeysWithValues: awards.map { ($0.id, $0) })
        for award in awards {
            let tile: AwardTileView
            if let existing = tilesById[award.id] {
                tile = existing
            } else {
                tile = makeTile()
                tilesById[award.id] = tile
                freshTileIds.insert(award.id)
            }
            tile.configure(award, showsOwnerMarks: showsOwnerMarks)
        }
        orderedIds = newIds
        if countChanged {
            invalidateIntrinsicContentSize()
        }

        guard orderChanged else { return }
        setNeedsLayout()
        if hasLaidOut, window != nil {
            UIView.animate(
                withDuration: 0.45,
                delay: 0,
                usingSpringWithDamping: 0.85,
                initialSpringVelocity: 0,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                self.layoutIfNeeded()
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let layout = AwardsGridLayout(width: bounds.width)
        guard layout.side > 0 else { return }
        let radius = tileCornerRadius

        for (index, id) in orderedIds.enumerated() {
            guard let tile = tilesById[id] else { continue }
            tile.cornerRadius = radius
            let frame = layout.frame(at: index, itemCount: orderedIds.count)
            let place = {
                tile.bounds = CGRect(origin: .zero, size: frame.size)
                tile.center = CGPoint(x: frame.midX, y: frame.midY)
            }
            if freshTileIds.contains(id) {
                UIView.performWithoutAnimation(place)
                if hasLaidOut {
                    tile.alpha = 0
                    UIView.animate(withDuration: 0.25, delay: 0.1, options: [.allowUserInteraction]) {
                        tile.alpha = 1
                    }
                }
            } else {
                place()
            }
        }
        freshTileIds.removeAll()
        hasLaidOut = true
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: Self.height(forWidth: size.width, itemCount: orderedIds.count))
    }

    private func makeTile() -> AwardTileView {
        let tile = AwardTileView()
        tile.cornerRadius = tileCornerRadius
        tile.addTarget(self, action: #selector(tileTapped(_:)), for: .touchUpInside)
        tile.addInteraction(UIContextMenuInteraction(delegate: self))
        addSubview(tile)
        return tile
    }

    @objc private func tileTapped(_ tile: AwardTileView) {
        guard let id = tile.userAward?.id, let award = awardsById[id] else { return }
        HapticManager.shared.impact(.light)
        onSelect?(award)
    }
}

extension AwardsGridView: UIContextMenuInteractionDelegate {
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let tile = interaction.view as? AwardTileView,
              let id = tile.userAward?.id,
              let award = awardsById[id],
              let menu = menuProvider?(award)
        else { return nil }

        return UIContextMenuConfiguration(identifier: NSNumber(value: id), previewProvider: nil) { _ in menu }
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configuration: UIContextMenuConfiguration,
        highlightPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? {
        guard let tile = interaction.view as? AwardTileView else { return nil }
        return AwardTilePreview.targetedPreview(for: tile)
    }
}

enum AwardTilePreview {
    static func targetedPreview(for tile: AwardTileView) -> UITargetedPreview {
        let parameters = UIPreviewParameters()
        parameters.visiblePath = UIBezierPath(roundedRect: tile.bounds, cornerRadius: tile.cornerRadius)
        parameters.backgroundColor = .clear
        return UITargetedPreview(view: tile, parameters: parameters)
    }
}
