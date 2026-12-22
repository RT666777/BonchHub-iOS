import UIKit
import UniformTypeIdentifiers

struct TeacherChatDraftAttachment: Identifiable, Hashable {
    let id = UUID()
    let fileName: String
    let mimeType: String
    let data: Data

    var uploadFile: TeacherMessageUploadFile {
        TeacherMessageUploadFile(fileName: fileName, mimeType: mimeType, data: data)
    }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
    }

    var iconName: String {
        switch fileName.lowercased().split(separator: ".").last {
        case "jpg", "jpeg", "png", "heic":
            return "photo"
        case "pdf":
            return "doc.richtext"
        case "doc", "docx", "rtf":
            return "doc.text"
        case "xls", "xlsx":
            return "tablecells"
        case "txt":
            return "text.alignleft"
        default:
            return "doc"
        }
    }

    static var allowedContentTypes: [UTType] {
        [
            .pdf,
            .png,
            .jpeg,
            .plainText,
            .rtf,
            UTType(filenameExtension: "jpg") ?? .image,
            UTType(filenameExtension: "doc") ?? .data,
            UTType(filenameExtension: "docx") ?? .data,
            UTType(filenameExtension: "xls") ?? .data,
            UTType(filenameExtension: "xlsx") ?? .data
        ]
    }

    static func mimeType(for url: URL) -> String {
        let fileExtension = url.pathExtension.lowercased()
        return UTType(filenameExtension: fileExtension)?.preferredMIMEType ?? "application/octet-stream"
    }
}

final class TeacherChatComposerAttachmentsView: UIView {
    var onRemove: ((UUID) -> Void)?

    private let scrollView = UIScrollView()
    private let stackView = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.contentInset = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)

        stackView.axis = .horizontal
        stackView.spacing = 8
        stackView.alignment = .center

        addSubview(scrollView)
        scrollView.addSubview(stackView)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        stackView.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            scrollView.heightAnchor.constraint(equalToConstant: 44),

            stackView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            stackView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            stackView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            stackView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(with attachments: [TeacherChatDraftAttachment]) {
        for view in stackView.arrangedSubviews {
            stackView.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        for attachment in attachments {
            let chip = TeacherChatAttachmentChip(attachment: attachment)
            chip.onRemove = { [weak self] id in
                self?.onRemove?(id)
            }
            stackView.addArrangedSubview(chip)
        }
    }
}

private final class TeacherChatAttachmentChip: UIView {
    var onRemove: ((UUID) -> Void)?

    private let attachmentID: UUID

    init(attachment: TeacherChatDraftAttachment) {
        self.attachmentID = attachment.id
        super.init(frame: .zero)

        backgroundColor = .secondarySystemBackground
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous

        let iconView = UIImageView(image: UIImage(systemName: attachment.iconName))
        iconView.tintColor = UIColor(rgb: 0x2B7CFF)
        iconView.contentMode = .scaleAspectFit
        iconView.setContentHuggingPriority(.required, for: .horizontal)

        let nameLabel = UILabel()
        nameLabel.text = attachment.fileName
        nameLabel.font = .systemFont(ofSize: 14, weight: .medium)
        nameLabel.textColor = .label
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let removeButton = UIButton(type: .system)
        removeButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        removeButton.tintColor = .tertiaryLabel
        removeButton.setContentHuggingPriority(.required, for: .horizontal)
        removeButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.onRemove?(self.attachmentID)
        }, for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [iconView, nameLabel, removeButton])
        stack.axis = .horizontal
        stack.spacing = 6
        stack.alignment = .center

        addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20),
            removeButton.widthAnchor.constraint(equalToConstant: 22),
            removeButton.heightAnchor.constraint(equalToConstant: 22),
            widthAnchor.constraint(lessThanOrEqualToConstant: 220)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

@MainActor
final class TeacherChatFilePicker: NSObject, UIDocumentPickerDelegate {
    private var onPick: (([TeacherChatDraftAttachment]) -> Void)?

    func present(from presenter: UIViewController, onPick: @escaping ([TeacherChatDraftAttachment]) -> Void) {
        self.onPick = onPick
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: TeacherChatDraftAttachment.allowedContentTypes,
            asCopy: true
        )
        picker.allowsMultipleSelection = true
        picker.delegate = self
        presenter.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let imported = urls.compactMap(Self.importAttachment(from:))
        let onPick = onPick
        self.onPick = nil
        guard !imported.isEmpty else { return }
        onPick?(imported)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        onPick = nil
    }

    private static func importAttachment(from url: URL) -> TeacherChatDraftAttachment? {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer {
            if hasAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        guard let data = try? Data(contentsOf: url) else { return nil }
        return TeacherChatDraftAttachment(
            fileName: url.lastPathComponent,
            mimeType: TeacherChatDraftAttachment.mimeType(for: url),
            data: data
        )
    }
}
