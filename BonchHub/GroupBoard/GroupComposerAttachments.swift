import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

@MainActor
@Observable
final class GroupComposerAttachments {
    struct Item: Identifiable, Equatable {
        enum State: Equatable {
            case uploading(Double)
            case uploaded(TaskSharedAttachment)
            case failed(String)
        }

        let id: UUID
        let fileName: String
        let isPhoto: Bool
        var preview: UIImage?
        var state: State

        var attachment: TaskSharedAttachment? {
            if case let .uploaded(attachment) = state { return attachment }
            return nil
        }
    }

    static let limit = 10
    static let maxFileBytes = 20 * 1024 * 1024

    private(set) var items: [Item] = []

    init(existing: [TaskSharedAttachment] = []) {
        items = existing.map {
            Item(id: UUID(), fileName: $0.fileName, isPhoto: $0.isPhoto, preview: nil, state: .uploaded($0))
        }
    }

    var remaining: Int { max(0, Self.limit - items.count) }
    var isUploading: Bool { items.contains { if case .uploading = $0.state { return true } else { return false } } }
    var hasFailures: Bool { items.contains { if case .failed = $0.state { return true } else { return false } } }
    var attachmentIDs: [Int] { items.compactMap(\.attachment?.id) }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
    }

    func addPhoto(data: Data) {
        guard remaining > 0 else { return }
        let id = UUID()
        guard let prepared = try? PhotoPreparation.prepare(data: data) else {
            items.append(Item(id: id, fileName: "Фото", isPhoto: true, preview: nil, state: .failed("Не удалось прочитать фото")))
            return
        }
        items.append(Item(id: id, fileName: "Фото.jpg", isPhoto: true, preview: prepared.displayImage, state: .uploading(0)))
        upload(id: id, data: prepared.uploadData, fileName: "Фото.jpg", mimeType: "image/jpeg")
    }

    func addFile(url: URL) {
        guard remaining > 0 else { return }
        let id = UUID()
        let name = url.lastPathComponent
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            items.append(Item(id: id, fileName: name, isPhoto: false, preview: nil, state: .failed("Не удалось прочитать файл")))
            return
        }
        guard data.count <= Self.maxFileBytes else {
            items.append(Item(id: id, fileName: name, isPhoto: false, preview: nil, state: .failed("Больше 20 МБ")))
            return
        }
        let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        items.append(Item(id: id, fileName: name, isPhoto: false, preview: nil, state: .uploading(0)))
        upload(id: id, data: data, fileName: name, mimeType: type)
    }

    private func upload(id: UUID, data: Data, fileName: String, mimeType: String) {
        Task {
            do {
                let attachment = try await GroupBoardStore.shared.upload(
                    data: data, fileName: fileName, mimeType: mimeType
                ) { [self] fraction in
                    Task { @MainActor in self.update(id, .uploading(fraction)) }
                }
                update(id, .uploaded(attachment))
            } catch {
                update(id, .failed((error as? LocalizedError)?.errorDescription ?? "Не загрузилось"))
            }
        }
    }

    private func update(_ id: UUID, _ state: Item.State) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        if case .uploading = state, case .uploaded = items[index].state { return }
        items[index].state = state
    }

    static let fileTypes: [UTType] = {
        var types: [UTType] = [.pdf, .plainText, .zip]
        for ext in ["doc", "docx", "xls", "xlsx", "ppt", "pptx"] {
            if let type = UTType(filenameExtension: ext) { types.append(type) }
        }
        return types
    }()
}

struct GroupComposerAttachmentsSection: View {
    @Bindable var model: GroupComposerAttachments

    @State private var photoSelection: [PhotosPickerItem] = []
    @State private var importsFile = false

    private let side: CGFloat = 76

    var body: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(model.items) { item in
                        tile(item)
                    }
                    if model.remaining > 0 {
                        PhotosPicker(
                            selection: $photoSelection,
                            maxSelectionCount: model.remaining,
                            matching: .images
                        ) {
                            addTile(title: "Фото", symbol: "photo.on.rectangle")
                        }
                        .buttonStyle(.plain)
                        Button {
                            importsFile = true
                        } label: {
                            addTile(title: "Файл", symbol: "paperclip")
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 16)
            }
            .listRowInsets(EdgeInsets())
            .animation(.snappy, value: model.items)
        } header: {
            Text(model.items.isEmpty ? "Вложения" : "Вложения · \(model.items.count) из \(GroupComposerAttachments.limit)")
        } footer: {
            if let failure = model.items.compactMap(\.failureMessage).first {
                Text(failure).foregroundStyle(.red)
            }
        }
        .onChange(of: photoSelection) { _, selection in
            guard !selection.isEmpty else { return }
            photoSelection = []
            Task {
                for item in selection {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        model.addPhoto(data: data)
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $importsFile,
            allowedContentTypes: GroupComposerAttachments.fileTypes,
            allowsMultipleSelection: true
        ) { result in
            guard case let .success(urls) = result else { return }
            for url in urls.prefix(model.remaining) { model.addFile(url: url) }
        }
    }

    private func addTile(title: String, symbol: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .medium))
            Text(title)
                .font(.caption.weight(.medium))
        }
        .foregroundStyle(.tint)
        .frame(width: side, height: side)
        .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityLabel("Добавить: \(title.lowercased())")
    }

    private func tile(_ item: GroupComposerAttachments.Item) -> some View {
        ZStack {
            if let preview = item.preview {
                Image(uiImage: preview).resizable().scaledToFill()
            } else if let attachment = item.attachment, attachment.isPhoto {
                GroupPhotoThumbnail(photo: attachment, side: side)
            } else {
                VStack(spacing: 4) {
                    Image(systemName: item.isPhoto ? "photo" : "doc.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                    Text(item.fileName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 6)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(UIColor.tertiarySystemFill))
            }

            switch item.state {
            case let .uploading(fraction):
                Color.black.opacity(0.35)
                ProgressView(value: fraction)
                    .progressViewStyle(.circular)
                    .tint(.white)
            case .failed:
                Color.red.opacity(0.25)
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.white)
            case .uploaded:
                EmptyView()
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(alignment: .topTrailing) {
            Button {
                model.remove(item.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Color.black.opacity(0.6))
                    .font(.system(size: 20))
            }
            .buttonStyle(.plain)
            .padding(4)
            .accessibilityLabel("Убрать «\(item.fileName)»")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(item.fileName)
    }
}

extension GroupComposerAttachments.Item {
    var failureMessage: String? {
        if case let .failed(message) = state { return "\(fileName): \(message)" }
        return nil
    }
}
