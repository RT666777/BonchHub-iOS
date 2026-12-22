import UIKit

final class ChatThumbnailImageView: UIImageView {
    private var loadTask: Task<Void, Never>?
    private var thumbnail: ChatBubbleThumbnail?

    convenience init() {
        self.init(frame: .zero)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentMode = .scaleAspectFill
        clipsToBounds = true
        layer.cornerCurve = .continuous
        backgroundColor = .tertiarySystemFill
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(_ thumbnail: ChatBubbleThumbnail?, imageProvider: ChatMediaImageProviding?) {
        guard thumbnail != self.thumbnail else { return }
        loadTask?.cancel()
        loadTask = nil
        self.thumbnail = thumbnail

        guard let thumbnail else {
            image = nil
            return
        }
        if let memoryImage = imageProvider?.memoryImage(for: thumbnail.url) {
            image = memoryImage
            return
        }
        image = thumbnail.placeholder.flatMap(UIImage.init(data:))
        guard let imageProvider else { return }
        let url = thumbnail.url
        loadTask = Task { [weak self, weak imageProvider] in
            guard let loaded = await imageProvider?.image(for: url) else { return }
            guard !Task.isCancelled, let self, self.thumbnail?.url == url else { return }
            UIView.transition(with: self, duration: 0.18, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.image = loaded
            }
        }
    }

    func prepareForReuse() {
        configure(nil, imageProvider: nil)
    }
}
