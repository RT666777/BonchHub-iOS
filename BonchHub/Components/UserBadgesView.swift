import SwiftUI

enum BadgeArtwork {
    private static let bundledAsset: [String: String] = [
        "absence_champion": "AbsenceChampionBadge"
    ]

    private static let symbolFallback: [String: String] = [
        "absence_champion": "crown.fill"
    ]

    private static let resolvedAssetNames: [String: String] = bundledAsset.filter { _, name in
        UIImage(named: name) != nil
    }

    static func assetName(for badgeId: String) -> String? {
        resolvedAssetNames[badgeId]
    }

    static func symbolName(for badgeId: String) -> String? {
        symbolFallback[badgeId]
    }
}

struct BadgeImageView: View {
    let badge: UserBadge

    var body: some View {
        if let assetName = BadgeArtwork.assetName(for: badge.id) {
            Image(assetName)
                .resizable()
                .aspectRatio(contentMode: .fit)
        } else if let symbol = BadgeArtwork.symbolName(for: badge.id) {
            Image(systemName: symbol)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .foregroundStyle(Color.accentColor)
        } else {
            StatusEmojiView(urlString: emojiURL(for: badge.emoji_id))
        }
    }
}

struct TappableUserBadge: View {
    let badge: UserBadge
    var size: CGFloat = 20

    @Environment(\.statusDetailPresenter) private var presenter
    @State private var ownDetail: StatusDetail?

    var body: some View {
        if let presenter {
            button { presenter.present(.badge(badge)) }
        } else {
            button { ownDetail = .badge(badge) }
                .sheet(item: $ownDetail) { detail in
                    StatusEmojiBottomSheet(detail: detail)
                }
        }
    }

    private func button(action: @escaping () -> Void) -> some View {
        Button {
            HapticManager.shared.impact(.light)
            action()
        } label: {
            BadgeImageView(badge: badge)
                .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Достижение: \(badge.title)")
        .accessibilityHint("Показать, за что выдан значок")
        .accessibilityAddTraits(.isButton)
    }
}

struct UserBadgesRow: View {
    let badges: [UserBadge]?
    var ownerUserId: String? = nil
    var isSelf: Bool = false
    var size: CGFloat = 20
    var spacing: CGFloat = 4

    private var resolvedBadges: [UserBadge] {
        return badges ?? []
    }

    var body: some View {
        let resolved = resolvedBadges
        if !resolved.isEmpty {
            HStack(spacing: spacing) {
                ForEach(resolved) { badge in
                    TappableUserBadge(badge: badge, size: size)
                }
            }
        }
    }
}
