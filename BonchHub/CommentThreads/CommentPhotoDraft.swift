import UIKit

@MainActor
final class CommentPhotoDraft {
    enum State: Equatable {
        case uploading(progress: Double)
        case uploaded
        case failed(message: String)
    }

    let id = UUID()
    let displayImage: UIImage
    let pixelWidth: Int
    let pixelHeight: Int
    let displayURL: URL

    private(set) var state: State = .uploading(progress: 0) {
        didSet {
            guard state != oldValue else { return }
            ChatMediaUploadProgressCenter.shared.set(progressValue, for: progressKey)
            for observer in observers.values { observer(state) }
        }
    }

    var progressKey: String { Self.progressKey(for: id) }

    static func progressKey(for draftID: UUID) -> String {
        "comment-draft:\(draftID.uuidString)"
    }

    private let uploadData: Data
    private let uploader: any CommentPhotoUploading
    private var uploadTask: Task<CommentUploadedPhoto, Error>?
    private var observers: [UUID: (State) -> Void] = [:]

    init(prepared: PreparedPhoto, uploader: any CommentPhotoUploading) throws {
        displayImage = prepared.displayImage
        pixelWidth = prepared.pixelWidth
        pixelHeight = prepared.pixelHeight
        uploadData = prepared.uploadData
        self.uploader = uploader

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("comment-drafts", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        displayURL = directory.appendingPathComponent("\(id.uuidString).jpg")
        guard let jpeg = prepared.displayImage.jpegData(compressionQuality: 0.9) else {
            throw PhotoPreparation.Failure.unreadable
        }
        try jpeg.write(to: displayURL, options: .atomic)
        ImageCacheService.shared.store(prepared.displayImage, for: displayURL)
    }

    var pendingPhoto: CommentPhoto {
        CommentPhoto(
            source: .local(draftID: id, displayURL: displayURL),
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight
        )
    }

    func startUpload() {
        if case .uploading = state, uploadTask != nil { return }
        if state == .uploaded { return }

        state = .uploading(progress: 0)
        ChatMediaUploadProgressCenter.shared.set(0, for: progressKey)
        let data = uploadData
        let uploader = self.uploader
        let displayImage = self.displayImage
        let task = Task { [weak self] () throws -> CommentUploadedPhoto in
            let uploaded = try await uploader.uploadPhoto(jpegData: data) { fraction in
                Task { @MainActor in self?.reportProgress(fraction) }
            }
            ImageCacheService.shared.store(displayImage, for: uploaded.photo.displayURL)
            return uploaded
        }
        uploadTask = task

        Task { [weak self] in
            do {
                _ = try await task.value
                self?.state = .uploaded
            } catch {
                guard let self, !error.isCancellation else { return }
                self.uploadTask = nil
                self.state = .failed(message: Self.message(for: error))
            }
        }
    }

    func uploadedPhoto() async throws -> CommentUploadedPhoto {
        if uploadTask == nil {
            startUpload()
        }
        guard let uploadTask else { throw CancellationError() }
        return try await uploadTask.value
    }

    func cancel() {
        uploadTask?.cancel()
        uploadTask = nil
        observers.removeAll()
        ChatMediaUploadProgressCenter.shared.set(nil, for: progressKey)
    }

    func removeTemporaryFile() {
        try? FileManager.default.removeItem(at: displayURL)
    }

    @discardableResult
    func observe(_ observer: @escaping (State) -> Void) -> UUID {
        let token = UUID()
        observers[token] = observer
        observer(state)
        return token
    }

    func removeObserver(_ token: UUID) {
        observers[token] = nil
    }

    private func reportProgress(_ fraction: Double) {
        guard case .uploading = state else { return }
        state = .uploading(progress: min(fraction, 0.95))
    }

    private var progressValue: Double? {
        switch state {
        case let .uploading(progress):
            return progress
        case .uploaded, .failed:
            return nil
        }
    }

    private static func message(for error: Error) -> String {
        if let apiError = error as? APIClientError, let description = apiError.errorDescription {
            return description
        }
        if let localized = error as? LocalizedError, let description = localized.errorDescription {
            return description
        }
        return "Не удалось загрузить фото. Проверьте подключение."
    }
}
