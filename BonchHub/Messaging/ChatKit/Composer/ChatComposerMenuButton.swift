import UIKit

final class ChatComposerMenuButton: UIButton {
    weak var menuPreviewView: UIView?

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        previewForHighlightingMenuWithConfiguration configuration: UIContextMenuConfiguration
    ) -> UITargetedPreview? {
        menuPreview() ?? super.contextMenuInteraction(interaction, previewForHighlightingMenuWithConfiguration: configuration)
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        previewForDismissingMenuWithConfiguration configuration: UIContextMenuConfiguration
    ) -> UITargetedPreview? {
        menuPreview() ?? super.contextMenuInteraction(interaction, previewForDismissingMenuWithConfiguration: configuration)
    }

    private func menuPreview() -> UITargetedPreview? {
        guard let view = menuPreviewView, view.window != nil, !view.bounds.isEmpty else { return nil }
        let parameters = UIPreviewParameters()
        let radius = min(view.bounds.width, view.bounds.height) / 2
        let shape = UIBezierPath(roundedRect: view.bounds, cornerRadius: radius)
        parameters.visiblePath = shape
        parameters.shadowPath = shape
        parameters.backgroundColor = .clear
        return UITargetedPreview(view: view, parameters: parameters)
    }
}
