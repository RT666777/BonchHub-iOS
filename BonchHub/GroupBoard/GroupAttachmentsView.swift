import QuickLook
import SwiftUI
import UIKit

struct GroupAttachmentsView: View {
    let attachments: [TaskSharedAttachment]

    @State private var viewer: PhotoViewerItem?
    @State private var previewed: PreviewedGroupFile?
    @State private var loadingID: Int?
    @State private var errorMessage: String?
    @State private var task: Task<Void, Never>?

    private var photos: [TaskSharedAttachment] { attachments.filter(\.isPhoto) }
    private var files: [TaskSharedAttachment] { attachments.filter { !$0.isPhoto } }

    private struct PhotoViewerItem: Identifiable {
        let index: Int
        var id: Int { index }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !photos.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                            Button {
                                viewer = PhotoViewerItem(index: index)
                            } label: {
                                GroupPhotoThumbnail(photo: photo)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Фото \(index + 1) из \(photos.count)")
                        }
                    }
                }
            }
            ForEach(files) { file in
                Button {
                    open(file)
                } label: {
                    GroupFileRow(file: file, isLoading: loadingID == file.id)
                }
                .buttonStyle(.plain)
            }
        }
        .fullScreenCover(item: $viewer) { item in
            GroupPhotoViewer(photos: photos, startIndex: item.index)
        }
        .sheet(item: $previewed) { file in
            QuickLookPreview(file: file) { previewed = nil }
                .ignoresSafeArea()
        }
        .alert("Не удалось открыть файл", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func open(_ file: TaskSharedAttachment) {
        if loadingID == file.id {
            task?.cancel()
            loadingID = nil
            return
        }
        guard let url = URL(string: file.url) else { return }
        if url.isFileURL {
            previewed = PreviewedGroupFile(id: "\(file.id)", title: file.fileName, localURL: url)
            return
        }
        loadingID = file.id
        task?.cancel()
        task = Task {
            await APIClient.shared.ensureFreshAccessToken()
            let request = APIClient.shared.prepareRequest(url: url, method: "GET")
            do {
                let outcome = try await GroupFileDownload.perform(request: request, fileName: file.fileName, remoteURL: url)
                guard !Task.isCancelled else { return }
                loadingID = nil
                if case let .preview(localURL) = outcome {
                    previewed = PreviewedGroupFile(id: "\(file.id)", title: file.fileName, localURL: localURL)
                } else {
                    errorMessage = "Сервер вернул не файл. Попробуйте позже."
                }
            } catch {
                guard !error.isCancellation else { return }
                loadingID = nil
                errorMessage = "Проверьте подключение и попробуйте снова."
            }
        }
    }
}

struct GroupPhotoThumbnail: View {
    let photo: TaskSharedAttachment
    var side: CGFloat = 76

    var body: some View {
        let url = URL(string: photo.previewUrl ?? photo.url)
        CachedAsyncImage(url: url, pixelSize: CGSize(width: side * 3, height: side * 3)) { phase in
            switch phase {
            case let .success(image, _):
                image.resizable().scaledToFill()
            case .empty:
                placeholder.overlay(ProgressView())
            case .failure:
                placeholder.overlay(Image(systemName: "photo").foregroundStyle(.secondary))
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
    }

    private var placeholder: some View {
        Color(UIColor.tertiarySystemFill)
    }
}

struct GroupFileRow: View {
    let file: TaskSharedAttachment
    var isLoading = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(tint.opacity(0.15))
                if isLoading {
                    ProgressView()
                } else {
                    Image(systemName: symbol)
                        .foregroundStyle(tint)
                }
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.fileName)
                    .lineLimit(2)
                    .foregroundStyle(.primary)
                Text(ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Открыть файл")
    }

    private var fileExtension: String {
        (file.fileName as NSString).pathExtension.lowercased()
    }

    private var symbol: String {
        switch fileExtension {
        case "pdf": return "doc.richtext.fill"
        case "doc", "docx", "txt": return "doc.text.fill"
        case "xls", "xlsx": return "tablecells.fill"
        case "ppt", "pptx": return "rectangle.on.rectangle.angled.fill"
        case "zip": return "doc.zipper"
        default: return "doc.fill"
        }
    }

    private var tint: Color {
        switch fileExtension {
        case "pdf": return .red
        case "doc", "docx": return .blue
        case "xls", "xlsx": return .green
        case "ppt", "pptx": return .orange
        default: return .gray
        }
    }
}

struct GroupPhotoViewer: View {
    let photos: [TaskSharedAttachment]
    let startIndex: Int

    @Environment(\.dismiss) private var dismiss
    @State private var selection = 0

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            TabView(selection: $selection) {
                ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                    ZoomableRemoteImage(url: URL(string: photo.url))
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: photos.count > 1 ? .automatic : .never))
            .ignoresSafeArea()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .padding()
            .accessibilityLabel("Закрыть")
        }
        .onAppear { selection = startIndex }
        .statusBarHidden()
    }
}

private struct ZoomableRemoteImage: View {
    let url: URL?
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1

    var body: some View {
        CachedAsyncImage(url: url) { phase in
            switch phase {
            case let .success(image, _):
                image
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .gesture(
                        MagnificationGesture()
                            .onChanged { value in scale = max(1, min(lastScale * value, 4)) }
                            .onEnded { _ in lastScale = scale }
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.spring) {
                            scale = scale > 1 ? 1 : 2
                            lastScale = scale
                        }
                    }
            case .empty:
                ProgressView().tint(.white)
            case .failure:
                Image(systemName: "photo").foregroundStyle(.white.opacity(0.6))
            }
        }
    }
}
