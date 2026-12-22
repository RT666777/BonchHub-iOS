import Foundation

@MainActor
final class OwnProfilePreloader {
    private var wall: WallScreenModel?
    private var prepared: Preparation?

    func wall(for userID: String) -> WallScreenModel? {
        guard !userID.isEmpty else {
            wall = nil
            return nil
        }
        if let wall, wall.feed.ownerUserID == userID {
            return wall
        }
        let model = WallScreenModel(ownerUserID: userID)
        wall = model
        model.feed.start()
        return model
    }

    func preload(_ profile: ProfileViewModel, displayScale: CGFloat) {
        guard profile.isLoggedIn, !profile.lastUserId.isEmpty else {
            wall = nil
            prepared = nil
            return
        }
        _ = wall(for: profile.lastUserId)

        let preparation = Preparation(
            avatarURL: profile.avatarUrl.flatMap(URL.init(string:)),
            photoPixelSize: UniversityCardView.photoPixelSize(displayScale: displayScale),
            cardID: profile.studentCardID,
            name: profile.formattedName
        )
        guard prepared != preparation else { return }
        prepared = preparation
        Task(priority: .utility) {
            if let avatarURL = preparation.avatarURL {
                _ = await ImageCacheService.shared.image(
                    for: avatarURL,
                    filling: preparation.photoPixelSize
                )
            }
            await UniversityCardView.prepareBarcode(idNumber: preparation.cardID, name: preparation.name)
        }
    }
}

private extension OwnProfilePreloader {
    struct Preparation: Equatable {
        let avatarURL: URL?
        let photoPixelSize: CGSize
        let cardID: String?
        let name: String
    }
}
