import UIKit

final class ChatAvatarView: UIView {
    private let imageView = UIImageView()
    private let initialsLabel = UILabel()
    private let gradientLayer = ChatStaticGradientLayer()

    private var imageTask: Task<Void, Never>?
    private var currentURL: URL?
    private var currentName = ""
    private var currentAvatarURL: String?
    private var currentColorSeed = ""
    private var currentPlaceholder: Data?

    init(initialsFontSize: CGFloat = 18) {
        super.init(frame: .zero)

        layer.addSublayer(gradientLayer)
        layer.masksToBounds = true
        gradientLayer.actions = [
            "bounds": NSNull(),
            "position": NSNull(),
            "colors": NSNull()
        ]

        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.isHidden = true

        initialsLabel.font = .systemFont(ofSize: initialsFontSize, weight: .bold)
        initialsLabel.textColor = .white
        initialsLabel.textAlignment = .center
        initialsLabel.adjustsFontSizeToFitWidth = true
        initialsLabel.minimumScaleFactor = 0.7
        initialsLabel.lineBreakMode = .byClipping

        addSubview(imageView)
        addSubview(initialsLabel)
        imageView.translatesAutoresizingMaskIntoConstraints = false
        initialsLabel.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: topAnchor),
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo: bottomAnchor),
            initialsLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            initialsLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            initialsLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 6.0),
            initialsLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6.0),
            initialsLabel.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -12.0)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.width / 2
        gradientLayer.frame = bounds
        imageView.layer.cornerRadius = bounds.width / 2
    }

    func reset() {
        imageTask?.cancel()
        imageTask = nil
        currentURL = nil
        currentName = ""
        currentAvatarURL = nil
        currentColorSeed = ""
        currentPlaceholder = nil
        imageView.image = nil
        imageView.isHidden = true
        initialsLabel.isHidden = false
    }

    func configure(name: String, avatarURL: String?, colorSeed: String, placeholder: Data? = nil) {
        let normalizedAvatarURL = avatarURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        let isSameContent = currentName == name
            && currentAvatarURL == normalizedAvatarURL
            && currentColorSeed == colorSeed
            && currentPlaceholder == placeholder
        if isSameContent, normalizedAvatarURL == nil || imageTask != nil || imageView.image != nil {
            return
        }

        currentName = name
        currentAvatarURL = normalizedAvatarURL
        currentColorSeed = colorSeed
        currentPlaceholder = placeholder
        initialsLabel.text = Self.initials(for: name)
        gradientLayer.colors = AvatarPlaceholderStyle.cgColors(for: colorSeed)
        imageView.isHidden = true
        initialsLabel.isHidden = false
        imageTask?.cancel()
        currentURL = nil

        guard let normalizedAvatarURL, let url = URL(string: normalizedAvatarURL) else {
            return
        }

        currentURL = url

        if let placeholderImage = placeholder.flatMap(UIImage.init(data:)) {
            imageView.image = placeholderImage
            imageView.isHidden = false
            initialsLabel.isHidden = true
        }

        if let cachedImage = ImageCacheService.shared.memoryImage(for: url) {
            imageView.image = cachedImage
            imageView.isHidden = false
            initialsLabel.isHidden = true
            return
        }

        imageTask = Task { [weak self] in
            guard let self else { return }
            let image = await ImageCacheService.shared.image(for: url)
            guard !Task.isCancelled else { return }

            await MainActor.run {
                guard self.currentURL == url else { return }
                self.imageTask = nil
                guard let image else {
                    if self.currentPlaceholder == nil {
                        self.imageView.image = nil
                        self.imageView.isHidden = true
                        self.initialsLabel.isHidden = false
                    }
                    return
                }
                self.imageView.image = image
                self.imageView.isHidden = false
                self.initialsLabel.isHidden = true
            }
        }
    }

    func renderedImage(size: CGSize) -> UIImage {
        let previousFrame = frame
        let previousBounds = bounds
        let previousHidden = isHidden

        frame = CGRect(origin: .zero, size: size)
        bounds = CGRect(origin: .zero, size: size)
        isHidden = false
        setNeedsLayout()
        layoutIfNeeded()

        let format = UIGraphicsImageRendererFormat()
        format.scale = UIScreen.main.scale
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { rendererContext in
            layer.render(in: rendererContext.cgContext)
        }

        frame = previousFrame
        bounds = previousBounds
        isHidden = previousHidden
        setNeedsLayout()

        return image
    }

    private static func initials(for name: String) -> String {
        let parts = name.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        if let first = parts.first?.first, let last = parts.last?.first, parts.count > 1 {
            return "\(first)\(last)".uppercased()
        }
        if let first = parts.first?.first {
            return String(first).uppercased()
        }
        return "?"
    }
}
