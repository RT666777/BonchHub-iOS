import SwiftUI
import PhotosUI

private enum RoomPhotosViewCache {
    static var photosByRoom: [String: [RoomPhotoResponse]] = [:]
}

struct RoomPhotosView: View {
    nonisolated enum Style {
        case card
        case embedded
    }

    let roomName: String
    let style: Style
    
    @State private var photos: [RoomPhotoResponse] = []
    @State private var isLoading = true
    @State private var isUploading = false
    @State private var canSuggestPhotos = true
    
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var showSuccessMessage = false
    @State private var errorMessage: String? = nil
    
    @State private var isShowingGallery = false
    @State private var selectedPhotoIndex = 0
    @State private var hiddenPhotoIndex: Int? = nil
    @State private var thumbnailFrames = ThumbnailFrameRegistry()
    @State private var hasLoadedInitialData = false
    @StateObject private var transitionCoordinator = PhotoTransitionCoordinator()
    
    @Environment(\.scenePhase) private var scenePhase
    
    private var userId: String {
        UserDefaults.standard.string(forKey: "lastUserId") ?? ""
    }

    init(roomName: String, style: Style = .card) {
        self.roomName = roomName
        self.style = style

        let cachedPhotos = RoomPhotosViewCache.photosByRoom[roomName] ?? []
        _photos = State(initialValue: cachedPhotos)
        _isLoading = State(initialValue: cachedPhotos.isEmpty)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if style == .card {
                    Image(systemName: "photo.on.rectangle")
                        .foregroundColor(.blue)
                }
                Text(style == .card ? "Фотографии аудитории" : "Фотографии")
                    .font(.headline)

                if style == .embedded { suggestPhotoButton }

                Spacer(minLength: 0)

                if style == .card { suggestPhotoButton }
            }
            .padding(.horizontal, style == .card ? 20 : 20)
            .padding(.vertical, style == .card ? 20 : 10)

            if style == .card { Divider() }
            
            if showSuccessMessage {
                Text("Фотография отправлена на модерацию")
                    .font(.footnote)
                    .foregroundColor(.green)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
            }
            
            if let error = errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundColor(.red)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
            }
            
            if isLoading {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .padding(20)
            } else if photos.isEmpty {
                Text("Пока нет фотографий. \(canSuggestPhotos ? "Предложите первую!" : "")")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 20)
                    .padding(.vertical, style == .card ? 20 : 4)
            } else {
                photoStrip
            }
        }
        .modifier(RoomPhotosChrome(style: style))
        .task {
            guard !hasLoadedInitialData else { return }
            hasLoadedInitialData = true
            await fetchPhotos(showLoader: photos.isEmpty)
            await fetchUserStatus()
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            if let newItem {
                Task {
                    await handlePhotoSelection(newItem)
                }
            }
        }
        .transparentFullScreenOverlay(isPresented: $isShowingGallery) { isShowing in
            FullScreenPhotoGallery(
                photos: galleryPhotos,
                selectedIndex: $selectedPhotoIndex,
                isShowing: isShowing,
                hiddenPhotoIndex: $hiddenPhotoIndex,
                thumbnailFrame: { thumbnailFrames.frame(at: $0) },
                transitionCoordinator: transitionCoordinator,
                makeReportContext: reportContext(for:),
                header: PhotoViewerHeader(title: roomName)
            )
        }
        .onChange(of: isShowingGallery) { _, newValue in
            if !newValue {
                hiddenPhotoIndex = nil
                transitionCoordinator.cleanup()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                isShowingGallery = false
            }
        }
    }
    
    private var galleryPhotos: [GalleryPhoto] {
        photos.compactMap { photo in
            URL(string: photo.photo_url).map { GalleryPhoto(id: String(photo.id), url: $0) }
        }
    }

    private func reportContext(for galleryPhoto: GalleryPhoto) -> ReportContext? {
        guard let photo = photos.first(where: { String($0.id) == galleryPhoto.id }) else { return nil }
        return ReportContext(
            subject: "Жалоба на фото аудитории",
            locationType: "room_photo",
            locationId: String(photo.id),
            metadata: [
                "room_name": .string(photo.room_name),
                "photo_url": .string(photo.photo_url),
                "screen": .string("room_photo_gallery")
            ],
            descriptionPlaceholder: "Опишите, что не так с этой фотографией...",
            footerText: "Жалоба отправит фото на повторную проверку модерацией.",
            successMessage: "Спасибо, фотография будет проверена модерацией."
        )
    }

    @ViewBuilder
    private var photoStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                        CachedAsyncImage(url: URL(string: photo.photo_url)) { phase in
                            switch phase {
                            case .empty:
                                Rectangle()
                                    .fill(Color.gray.opacity(0.2))
                                    .frame(width: 120, height: 120)
                                    .overlay(ProgressView())
                            case .success(let image, _):
                                image
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 120, height: 120)
                                    .clipped()
                                    .contentShape(Rectangle())
                                    .background(ThumbnailFrameReporter(index: index, registry: thumbnailFrames))
                                    .opacity(hiddenPhotoIndex == index ? 0.01 : 1)
                                    .onTapGesture {
                                        selectedPhotoIndex = index
                                        startOpenTransition(for: index)
                                    }
                            case .failure:
                                Rectangle()
                                    .fill(Color.gray.opacity(0.2))
                                    .frame(width: 120, height: 120)
                                    .overlay(Image(systemName: "photo").foregroundColor(.gray))
                            }
                        }
                        .cornerRadius(12)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 15)
            }
            .onChange(of: selectedPhotoIndex) { _, index in
                guard isShowingGallery, photos.indices.contains(index) else { return }
                proxy.scrollTo(photos[index].id, anchor: .center)
            }
        }
    }

    @ViewBuilder
    private var suggestPhotoButton: some View {
        if canSuggestPhotos {
            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                if isUploading {
                    ProgressView()
                        .scaleEffect(0.8)
                } else {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(style == .card ? Color.blue : Color.accentColor)
                        .font(.title3)
                }
            }
            .padding(10)
            .contentShape(Rectangle())
            .padding(-10)
            .disabled(isUploading)
            .accessibilityLabel("Предложить фотографию")
        }
    }

    private func startOpenTransition(for index: Int) {
        guard photos.indices.contains(index),
              let url = URL(string: photos[index].photo_url) else { return }

        if let image = ImageCacheService.shared.memoryImage(for: url) {
            triggerAnimation(with: image, index: index)
        } else {
            Task {
                if let restoredImage = await ImageCacheService.shared.image(for: url) {
                    await MainActor.run {
                        triggerAnimation(with: restoredImage, index: index)
                    }
                } else {
                    await MainActor.run { openWithoutTransition() }
                }
            }
        }
    }

    private func openWithoutTransition() {
        hiddenPhotoIndex = nil
        isShowingGallery = true
    }

    private func triggerAnimation(with image: UIImage, index: Int) {
        guard let fromFrame = thumbnailFrames.frame(at: index) else {
            openWithoutTransition()
            return
        }

        let toFrame = FullScreenImageGeometry.fullscreenFrame(for: image.size)

        hiddenPhotoIndex = index

        transitionCoordinator.animateOpen(image: image, fromFrame: fromFrame, toFrame: toFrame) {
        }

        isShowingGallery = true
    }

    private func fetchPhotos(showLoader: Bool) async {
        if showLoader {
            isLoading = true
        }

        do {
            let fetchedPhotos = try await RoomService.shared.fetchRoomPhotos(roomName: roomName)
            photos = fetchedPhotos
            RoomPhotosViewCache.photosByRoom[roomName] = fetchedPhotos
        } catch {
            print("Failed to fetch room photos: \(error)")
        }

        if showLoader {
            isLoading = false
        }
    }
    
    private func fetchUserStatus() async {
        guard !userId.isEmpty else { return }
        do {
            let user = try await UserService().fetchUserInfo(userId: userId)
            canSuggestPhotos = user.can_suggest_photos ?? true
        } catch {
            print("Failed to fetch user status: \(error)")
        }
    }
    
    private func handlePhotoSelection(_ item: PhotosPickerItem) async {
        guard !userId.isEmpty else {
            errorMessage = "Необходимо авторизоваться."
            return
        }
        
        isUploading = true
        errorMessage = nil
        showSuccessMessage = false
        
        do {
            if let data = try await item.loadTransferable(type: Data.self) {
                try await RoomService.shared.suggestRoomPhoto(
                    userId: userId,
                    roomName: roomName,
                    fileData: data,
                    fileName: "photo.jpg",
                    mimeType: "image/jpeg"
                )
                showSuccessMessage = true
                await fetchPhotos(showLoader: false)
            } else {
                errorMessage = "Не удалось загрузить фотографию."
            }
        } catch {
            if let urlError = error as? URLError, urlError.code == .badServerResponse {
                 errorMessage = "Ошибка сервера. Возможно вы забанены."
            } else {
                 errorMessage = "Ошибка при загрузке: \(error.localizedDescription)"
            }
        }
        selectedPhotoItem = nil
        isUploading = false
    }
}

private struct RoomPhotosChrome: ViewModifier {
    let style: RoomPhotosView.Style

    func body(content: Content) -> some View {
        switch style {
        case .card:
            content
                .background(Color(UIColor.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 5)
        case .embedded:
            content
        }
    }
}
