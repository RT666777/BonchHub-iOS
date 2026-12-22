import UIKit

@MainActor
enum AwardsPresenter {
    static func presentDetail(
        awards: [UserAward],
        selectedAwardId: UserAward.ID,
        subject: AwardsSubject,
        from sourceView: UIView?
    ) {
        guard !awards.isEmpty, let presenter = presentingController(for: sourceView) else { return }
        let detail = AwardDetailViewController(subject: subject, awards: awards, selectedAwardId: selectedAwardId)
        presenter.present(detail.embeddedInSheet(), animated: true)
    }

    static func presentGallery(subject: AwardsSubject, from sourceView: UIView?) {
        guard let presenter = presentingController(for: sourceView) else { return }
        let gallery = AwardsGalleryViewController(subject: subject)
        let navigation = UINavigationController(rootViewController: gallery)
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = false
        }
        presenter.present(navigation, animated: true)
    }

    static func showError(_ error: Error, from sourceView: UIView?) {
        guard !error.isCancellation,
              !error.isShownAsRateLimitAlert,
              let presenter = presentingController(for: sourceView)
        else { return }
        let alert = UIAlertController(
            title: nil,
            message: error.localizedDescription,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        presenter.present(alert, animated: true)
    }

    static func presentingController(for sourceView: UIView?) -> UIViewController? {
        let window = sourceView?.window ?? keyWindow()
        guard var controller = window?.rootViewController else { return nil }
        while let presented = controller.presentedViewController, !presented.isBeingDismissed {
            controller = presented
        }
        return controller
    }

    private static func keyWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
        return scene?.keyWindow ?? scene?.windows.first
    }
}

@MainActor
enum AwardOwnerMenu {
    static func make(for userAward: UserAward, ownerId: String, anchor: UIView?) -> UIMenu {
        UIMenu(children: [
            pinAction(for: userAward, ownerId: ownerId, anchor: anchor),
            cardAction(for: userAward, anchor: anchor),
            hideAction(for: userAward, ownerId: ownerId, anchor: anchor),
        ])
    }

    static func cardAction(for userAward: UserAward, anchor: UIView?) -> UIAction {
        let isOnCard = userAward.cardSticker != nil
        let action = UIAction(
            title: isOnCard ? "Изменить на карточке" : "Наклеить на карточку",
            image: UIImage(systemName: "rectangle.on.rectangle.angled")
        ) { [weak anchor] _ in
            HapticManager.shared.impact(.light)
            CardStickerEditorPresenter.present(adding: userAward.id, from: anchor)
        }
        if userAward.isHidden {
            action.attributes = .disabled
            action.subtitle = "Скрытую награду не видно на карточке"
        }
        action.keepingVisibleImage()
        return action
    }

    static func pinAction(for userAward: UserAward, ownerId: String, anchor: UIView?) -> UIAction {
        let store = AwardsStore.shared
        let isPinned = userAward.isPinned
        let action = UIAction(
            title: isPinned ? "Открепить" : "Закрепить",
            image: UIImage(systemName: isPinned ? "pin.slash" : "pin")
        ) { [weak anchor] _ in
            HapticManager.shared.impact(.light)
            Task {
                do {
                    try await store.setPinned(!isPinned, userAwardId: userAward.id, ownerId: ownerId)
                } catch {
                    AwardsPresenter.showError(error, from: anchor)
                }
            }
        }
        if !isPinned, !store.canPin(ownerId: ownerId) {
            action.attributes = .disabled
            action.subtitle = "Уже закреплено \(store.pinLimit)"
        }
        action.keepingVisibleImage()
        return action
    }

    static func hideAction(for userAward: UserAward, ownerId: String, anchor: UIView?) -> UIAction {
        let isHidden = userAward.isHidden
        let action = UIAction(
            title: isHidden ? "Показать в профиле" : "Скрыть из профиля",
            image: UIImage(systemName: isHidden ? "eye" : "eye.slash")
        ) { [weak anchor] _ in
            HapticManager.shared.impact(.light)
            Task {
                do {
                    try await AwardsStore.shared.setHidden(!isHidden, userAwardId: userAward.id, ownerId: ownerId)
                } catch {
                    AwardsPresenter.showError(error, from: anchor)
                }
            }
        }
        if !isHidden {
            action.subtitle = "Останется видна только вам"
        }
        action.keepingVisibleImage()
        return action
    }
}
