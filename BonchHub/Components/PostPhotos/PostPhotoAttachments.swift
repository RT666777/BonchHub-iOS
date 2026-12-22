import Combine
import UIKit

@MainActor
final class PostPhotoAttachments: ObservableObject {
    struct Item: Identifiable, Equatable {
        enum State: Equatable {
            case preparing
            case uploading
            case failed(message: String)
            case ready(PostPhoto)
        }

        let id: UUID
        var state: State
        var media: ChatBubbleMedia?

        var progressKey: String { "post-photo:\(id.uuidString)" }

        var photoID: Int? {
            guard case let .ready(photo) = state else { return nil }
            return photo.id
        }

        var galleryPhoto: GalleryPhoto? {
            guard let media else { return nil }
            return GalleryPhoto(
                id: id.uuidString,
                url: media.fullURL,
                thumbnailURL: media.displayURL,
                video: media.video.map { GalleryVideo(source: $0.source, durationMs: $0.durationMs) }
            )
        }
    }

    enum Failure: LocalizedError {
        case uploadFailed

        var errorDescription: String? {
            "Не всё загрузилось. Нажмите на плитку, чтобы повторить, или уберите её."
        }
    }

    @Published private(set) var items: [Item]

    private let initialPhotoIDs: [Int]
    private let initialMediaKeys: [String]
    private let uploader: any PostPhotoUploading
    private let videoScope: VideoUploadClient.Scope?
    private var uploads: [UUID: PendingUpload] = [:]
    private var preparedWaiters: [CheckedContinuation<Void, Never>] = []

    private final class PendingUpload {
        let uploadData: Data?
        let videoSource: URL?
        let displayImage: UIImage
        let displayURL: URL
        var task: Task<PostPhoto, Error>?
        var uploadedAt: Date?
        var preparedVideo: PreparedVideo?
        var videoUploadState: VideoUploadState?

        init(uploadData: Data?, videoSource: URL? = nil, displayImage: UIImage, displayURL: URL) {
            self.uploadData = uploadData
            self.videoSource = videoSource
            self.displayImage = displayImage
            self.displayURL = displayURL
        }
    }

    private static let uploadFreshness: TimeInterval = 23 * 60 * 60

    init(photos: [PostPhoto], uploader: any PostPhotoUploading, videoScope: VideoUploadClient.Scope? = nil) {
        self.uploader = uploader
        self.videoScope = videoScope
        initialPhotoIDs = photos.map(\.id)
        initialMediaKeys = photos.map(\.mediaKey)
        items = photos.prefix(PostPhoto.maxCount).map { photo in
            Item(id: UUID(), state: .ready(photo), media: photo.media)
        }
    }

    var acceptsVideos: Bool { videoScope != nil }

    var remainingSlots: Int { max(0, PostPhoto.maxCount - items.count) }

    var hasChanges: Bool {
        var keys: [String] = []
        for item in items {
            guard case let .ready(photo) = item.state else { return true }
            keys.append(photo.mediaKey)
        }
        return keys != initialMediaKeys
    }

    var isEmpty: Bool { items.isEmpty }

    func beginPreparing(count: Int) {
        let accepted = min(count, remainingSlots)
        guard accepted > 0 else { return }
        items += (0..<accepted).map { _ in Item(id: UUID(), state: .preparing, media: nil) }
    }

    func add(_ prepared: PreparedPhoto) {
        let id: UUID
        if let index = items.firstIndex(where: { $0.state == .preparing }) {
            id = items[index].id
        } else {
            return
        }

        let displayURL = Self.temporaryDirectory.appendingPathComponent("\(id.uuidString).jpg")
        do {
            try FileManager.default.createDirectory(at: Self.temporaryDirectory, withIntermediateDirectories: true)
            guard let jpeg = prepared.displayImage.jpegData(compressionQuality: 0.9) else {
                throw PhotoPreparation.Failure.unreadable
            }
            try jpeg.write(to: displayURL, options: .atomic)
        } catch {
            items.removeAll { $0.id == id }
            resumePreparedWaitersIfNeeded()
            return
        }
        ImageCacheService.shared.store(prepared.displayImage, for: displayURL)

        uploads[id] = PendingUpload(
            uploadData: prepared.uploadData,
            displayImage: prepared.displayImage,
            displayURL: displayURL
        )
        update(id) { item in
            item.media = ChatBubbleMedia(
                displayURL: displayURL,
                fullURL: displayURL,
                pixelSize: CGSize(width: prepared.pixelWidth, height: prepared.pixelHeight),
                placeholder: nil,
                uploadProgressKey: item.progressKey
            )
        }
        startUpload(id)
        resumePreparedWaitersIfNeeded()
    }

    func addVideo(source: URL) {
        guard let index = items.firstIndex(where: { $0.state == .preparing }), videoScope != nil else {
            try? FileManager.default.removeItem(at: source)
            failPreparing()
            return
        }
        let id = items[index].id
        Task {
            let preview = await VideoPreparation.preview(of: source)
            guard let preview, self.items.contains(where: { $0.id == id && $0.state == .preparing }) else {
                try? FileManager.default.removeItem(at: source)
                self.items.removeAll { $0.id == id && $0.state == .preparing }
                self.resumePreparedWaitersIfNeeded()
                return
            }
            let displayURL = Self.temporaryDirectory.appendingPathComponent("\(id.uuidString).jpg")
            do {
                try FileManager.default.createDirectory(at: Self.temporaryDirectory, withIntermediateDirectories: true)
                guard let jpeg = preview.poster.jpegData(compressionQuality: 0.85) else { throw VideoPreparation.Failure.unreadable }
                try jpeg.write(to: displayURL, options: .atomic)
            } catch {
                try? FileManager.default.removeItem(at: source)
                self.items.removeAll { $0.id == id }
                self.resumePreparedWaitersIfNeeded()
                return
            }
            ImageCacheService.shared.store(preview.poster, for: displayURL)
            self.uploads[id] = PendingUpload(
                uploadData: nil,
                videoSource: source,
                displayImage: preview.poster,
                displayURL: displayURL
            )
            self.update(id) { item in
                item.media = ChatBubbleMedia(
                    displayURL: displayURL,
                    fullURL: displayURL,
                    pixelSize: preview.displaySize,
                    placeholder: nil,
                    uploadProgressKey: item.progressKey,
                    video: ChatBubbleVideo(
                        source: .file(source),
                        durationMs: preview.durationMs,
                        hasAudio: preview.hasAudio,
                        autoplays: false
                    )
                )
            }
            self.startUpload(id)
            self.resumePreparedWaitersIfNeeded()
        }
    }

    func failPreparing() {
        guard let index = items.firstIndex(where: { $0.state == .preparing }) else { return }
        items.remove(at: index)
        resumePreparedWaitersIfNeeded()
    }

    func remove(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items.remove(at: index)
        discardUpload(for: item)
        resumePreparedWaitersIfNeeded()
    }

    func move(from source: Int, to destination: Int) {
        guard items.indices.contains(source), items.indices.contains(destination), source != destination else { return }
        let item = items.remove(at: source)
        items.insert(item, at: destination)
    }

    func retry(_ id: UUID) {
        guard let item = items.first(where: { $0.id == id }), case .failed = item.state else { return }
        startUpload(id)
    }

    func discard() {
        for item in items { discardUpload(for: item) }
        items.removeAll()
        resumePreparedWaitersIfNeeded()
    }

    func invalidateUploads() {
        for (id, upload) in uploads {
            upload.task?.cancel()
            upload.task = nil
            upload.uploadedAt = nil
            upload.videoUploadState = nil
            update(id) { $0.state = .uploading }
        }
    }

    func uploadedPhotoIDs() async throws -> [Int] {
        await waitUntilPrepared()

        for item in items where uploads[item.id] != nil {
            guard let upload = uploads[item.id] else { continue }
            let isStale = upload.uploadedAt.map { Date().timeIntervalSince($0) > Self.uploadFreshness } ?? false
            if case .failed = item.state {
                startUpload(item.id)
            } else if isStale || upload.task == nil {
                startUpload(item.id)
            }
        }

        var ids: [Int] = []
        for item in items {
            if let photoID = item.photoID, uploads[item.id]?.task == nil {
                ids.append(photoID)
                continue
            }
            guard let task = uploads[item.id]?.task else { throw Failure.uploadFailed }
            do {
                ids.append(try await task.value.id)
            } catch {
                if error.isCancellation { throw CancellationError() }
                throw Failure.uploadFailed
            }
        }
        guard ids.count == items.count else { return try await uploadedPhotoIDs() }
        return ids
    }

    private func startUpload(_ id: UUID) {
        guard let upload = uploads[id] else { return }
        upload.task?.cancel()
        upload.uploadedAt = nil

        let progressKey = Item(id: id, state: .uploading).progressKey
        update(id) { $0.state = .uploading }
        ChatMediaUploadProgressCenter.shared.set(0, for: progressKey)

        let uploader = self.uploader
        let displayImage = upload.displayImage
        let report: @Sendable (Double) -> Void = { [weak self] fraction in
            Task { @MainActor [weak self] in
                guard let self,
                      self.items.first(where: { $0.id == id })?.state == .uploading else { return }
                ChatMediaUploadProgressCenter.shared.set(min(fraction, 0.95), for: progressKey)
            }
        }
        let task: Task<PostPhoto, Error>
        if let source = upload.videoSource, let scope = videoScope {
            task = Task { () throws -> PostPhoto in
                let prepared: PreparedVideo
                if let existing = upload.preparedVideo, FileManager.default.fileExists(atPath: existing.fileURL.path) {
                    prepared = existing
                } else {
                    prepared = try await VideoPreparation.prepare(source: source) { report($0 * 0.3) }
                    upload.preparedVideo = prepared
                }
                let payload = try await VideoUploadClient.shared.upload(
                    fileURL: prepared.fileURL,
                    scope: scope,
                    resuming: upload.videoUploadState,
                    onStarted: { upload.videoUploadState = $0 }
                ) { report(0.3 + $0 * 0.65) }
                guard let photo = payload.postPhoto else { throw VideoUploadError.unavailable }
                ImageCacheService.shared.store(displayImage, for: photo.previewURL)
                return photo
            }
        } else if let data = upload.uploadData {
            task = Task { () throws -> PostPhoto in
                let photo = try await uploader.uploadPhoto(jpegData: data, progress: report)
                ImageCacheService.shared.store(displayImage, for: photo.previewURL)
                return photo
            }
        } else {
            return
        }
        upload.task = task

        Task { [weak self] in
            let result: Result<PostPhoto, Error>
            do {
                result = .success(try await task.value)
            } catch {
                result = .failure(error)
            }
            guard let self, let upload = self.uploads[id], upload.task == task else { return }
            ChatMediaUploadProgressCenter.shared.set(nil, for: progressKey)
            switch result {
            case let .success(photo):
                upload.uploadedAt = Date()
                self.update(id) { $0.state = .ready(photo) }
            case let .failure(error):
                upload.task = nil
                guard !error.isCancellation else { return }
                self.update(id) { $0.state = .failed(message: Self.message(for: error)) }
            }
        }
    }

    private func discardUpload(for item: Item) {
        ChatMediaUploadProgressCenter.shared.set(nil, for: item.progressKey)
        guard let upload = uploads.removeValue(forKey: item.id) else { return }
        upload.task?.cancel()
        try? FileManager.default.removeItem(at: upload.displayURL)
        if let source = upload.videoSource {
            try? FileManager.default.removeItem(at: source)
        }
        if let prepared = upload.preparedVideo {
            VideoPreparation.discard(prepared)
        }
        if let state = upload.videoUploadState, case .ready = item.state {
            Task { await VideoUploadClient.shared.cancel(state) }
        }
    }

    private func update(_ id: UUID, _ change: (inout Item) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[index])
    }

    private func waitUntilPrepared() async {
        guard items.contains(where: { $0.state == .preparing }) else { return }
        await withCheckedContinuation { preparedWaiters.append($0) }
    }

    private func resumePreparedWaitersIfNeeded() {
        guard !items.contains(where: { $0.state == .preparing }) else { return }
        let waiters = preparedWaiters
        preparedWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }

    private static let temporaryDirectory = FileManager.default.temporaryDirectory
        .appendingPathComponent("post-photo-drafts", isDirectory: true)

    private static func message(for error: Error) -> String {
        if let notice = error.rateLimitNotice {
            return notice.message
        }
        if let localized = error as? LocalizedError, let description = localized.errorDescription {
            return description
        }
        return "Не удалось загрузить. Проверьте подключение."
    }
}
