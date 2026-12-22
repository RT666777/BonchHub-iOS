import Combine
import CoreTransferable
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor
final class SuggestionAttachments: ObservableObject {
    static let maxPhotos = UploadLimits.suggestionImageCount
    static let maxVideos = UploadLimits.suggestionVideoCount

    struct Item: Identifiable, Equatable {
        enum Content: Equatable {
            case loading(isVideo: Bool)
            case photo(Data, preview: UIImage)
            case video(poster: UIImage?, durationMs: Int, state: VideoState)
        }

        enum VideoState: Equatable {
            case uploading(Double)
            case ready(videoID: Int)
            case failed(String)
        }

        let id = UUID()
        var content: Content

        var isVideo: Bool {
            switch content {
            case let .loading(isVideo): isVideo
            case .photo: false
            case .video: true
            }
        }
    }

    @Published private(set) var items: [Item] = []
    @Published var notice: String?

    private final class VideoUpload {
        let source: URL
        var prepared: PreparedVideo?
        var serverState: VideoUploadState?
        var task: Task<Int, Error>?

        init(source: URL) {
            self.source = source
        }
    }

    private var uploads: [UUID: VideoUpload] = [:]
    private var isSent = false

    var photoCount: Int { items.filter { !$0.isVideo }.count }
    var videoCount: Int { items.filter(\.isVideo).count }
    var remainingPhotos: Int { max(0, Self.maxPhotos - photoCount) }
    var remainingVideos: Int { max(0, Self.maxVideos - videoCount) }
    var canAddMore: Bool { remainingPhotos > 0 || remainingVideos > 0 }

    var pickerFilter: PHPickerFilter {
        switch (remainingPhotos > 0, remainingVideos > 0) {
        case (true, false): .images
        case (false, true): .videos
        default: .any(of: [.images, .videos])
        }
    }

    var pickerLimit: Int { max(1, remainingPhotos + remainingVideos) }

    var pendingVideoProgress: Double? {
        var fractions: [Double] = []
        for item in items {
            switch item.content {
            case .loading(isVideo: true): fractions.append(0)
            case let .video(_, _, .uploading(fraction)): fractions.append(fraction)
            default: break
            }
        }
        guard !fractions.isEmpty else { return nil }
        return fractions.reduce(0, +) / Double(fractions.count)
    }

    var photoData: [Data] {
        items.compactMap { item in
            if case let .photo(data, _) = item.content { return data }
            return nil
        }
    }

    func add(_ pickerItems: [PhotosPickerItem]) {
        var photosLeft = remainingPhotos
        var videosLeft = remainingVideos
        var skipped = 0
        for pickerItem in pickerItems {
            let isVideo = pickerItem.supportedContentTypes.contains { $0.conforms(to: .movie) }
            if isVideo ? videosLeft == 0 : photosLeft == 0 {
                skipped += 1
                continue
            }
            if isVideo { videosLeft -= 1 } else { photosLeft -= 1 }
            let item = Item(content: .loading(isVideo: isVideo))
            items.append(item)
            Task { await load(pickerItem, into: item.id, isVideo: isVideo) }
        }
        if skipped > 0 {
            notice = "Можно приложить до \(Self.maxPhotos) фото и \(Self.maxVideos) видео — лишнее не добавлено."
        }
    }

    private func load(_ pickerItem: PhotosPickerItem, into id: UUID, isVideo: Bool) async {
        if isVideo {
            guard let movie = try? await pickerItem.loadTransferable(type: PickedMovie.self) else {
                fail(id, "Не удалось прочитать видео. Если оно в iCloud, проверьте интернет.")
                return
            }
            guard contains(id) else {
                try? FileManager.default.removeItem(at: movie.url)
                return
            }
            let preview = await VideoPreparation.preview(of: movie.url)
            guard contains(id) else {
                try? FileManager.default.removeItem(at: movie.url)
                return
            }
            guard let preview else {
                try? FileManager.default.removeItem(at: movie.url)
                fail(id, "Не удалось прочитать видео. Попробуйте другое.")
                return
            }
            update(id) { $0.content = .video(poster: preview.poster, durationMs: preview.durationMs, state: .uploading(0)) }
            uploads[id] = VideoUpload(source: movie.url)
            startUpload(id)
        } else {
            guard let data = try? await pickerItem.loadTransferable(type: Data.self),
                  let photo = await Self.preparePhoto(data) else {
                fail(id, "Не удалось прочитать фото. Попробуйте другое.")
                return
            }
            update(id) { $0.content = .photo(photo.data, preview: photo.preview) }
        }
    }

    nonisolated private static func preparePhoto(_ data: Data) async -> (data: Data, preview: UIImage)? {
        let limit = await UploadLimits.suggestionImageBytes
        return await Task.detached(priority: .userInitiated) { () -> (data: Data, preview: UIImage)? in
            guard let prepared = try? PhotoPreparation.prepare(data: data) else { return nil }
            if prepared.uploadData.count <= limit {
                return (prepared.uploadData, prepared.displayImage)
            }
            for quality in [0.7, 0.55] as [CGFloat] {
                if let smaller = prepared.displayImage.jpegData(compressionQuality: quality), smaller.count <= limit {
                    return (smaller, prepared.displayImage)
                }
            }
            return nil
        }.value
    }

    private func fail(_ id: UUID, _ message: String) {
        items.removeAll { $0.id == id }
        notice = message
    }

    private func startUpload(_ id: UUID) {
        guard let upload = uploads[id] else { return }
        update(id) { item in
            if case let .video(poster, duration, _) = item.content {
                item.content = .video(poster: poster, durationMs: duration, state: .uploading(0))
            }
        }
        let report: @Sendable (Double) -> Void = { [weak self] fraction in
            Task { @MainActor [weak self] in self?.setProgress(fraction, for: id) }
        }
        let isDemo = DemoModeStore.isEnabled
        let task = Task { () throws -> Int in
            if isDemo {
                for step in 1...10 {
                    try await Task.sleep(for: .milliseconds(120))
                    report(Double(step) / 10)
                }
                return 0
            }
            let prepared: PreparedVideo
            if let existing = upload.prepared, FileManager.default.fileExists(atPath: existing.fileURL.path) {
                prepared = existing
            } else {
                prepared = try await VideoPreparation.prepare(source: upload.source) { report($0 * 0.3) }
                upload.prepared = prepared
            }
            let payload = try await VideoUploadClient.shared.upload(
                fileURL: prepared.fileURL,
                scope: .suggestion,
                resuming: upload.serverState,
                onStarted: { upload.serverState = $0 }
            ) { report(0.3 + $0 * 0.7) }
            return payload.id
        }
        upload.task = task

        Task { [weak self] in
            let result: Result<Int, Error>
            do {
                result = .success(try await task.value)
            } catch {
                result = .failure(error)
            }
            guard let self, let current = self.uploads[id], current.task == task else { return }
            switch result {
            case let .success(videoID):
                self.setVideoState(.ready(videoID: videoID), for: id)
            case let .failure(error):
                current.task = nil
                guard !error.isCancellation else { return }
                let message = Self.message(for: error)
                self.setVideoState(.failed(message), for: id)
                self.notice = message
            }
        }
    }

    private func setProgress(_ fraction: Double, for id: UUID) {
        guard let item = items.first(where: { $0.id == id }),
              case let .video(_, _, .uploading(current)) = item.content else { return }
        let rounded = (min(fraction, 0.99) * 100).rounded(.down) / 100
        guard rounded > current else { return }
        setVideoState(.uploading(rounded), for: id)
    }

    private func setVideoState(_ state: Item.VideoState, for id: UUID) {
        update(id) { item in
            if case let .video(poster, duration, _) = item.content {
                item.content = .video(poster: poster, durationMs: duration, state: state)
            }
        }
    }

    func retry(_ id: UUID) {
        guard let item = items.first(where: { $0.id == id }),
              case .video(_, _, .failed) = item.content else { return }
        notice = nil
        startUpload(id)
    }

    func uploadedVideoIDs() async throws -> [Int] {
        while items.contains(where: { if case .loading = $0.content { true } else { false } }) {
            try await Task.sleep(for: .milliseconds(150))
        }
        var ids: [Int] = []
        for item in items where item.isVideo {
            if case .video(_, _, .failed) = item.content {
                startUpload(item.id)
            }
            guard let upload = uploads[item.id] else { continue }
            if case let .video(_, _, .ready(videoID)) = items.first(where: { $0.id == item.id })?.content {
                ids.append(videoID)
                continue
            }
            guard let task = upload.task else { throw Failure.videoNotUploaded }
            do {
                ids.append(try await task.value)
            } catch {
                if error.isCancellation { throw error }
                throw Failure.videoFailed(Self.message(for: error))
            }
        }
        return ids
    }

    enum Failure: LocalizedError {
        case videoNotUploaded
        case videoFailed(String)

        var errorDescription: String? {
            switch self {
            case .videoNotUploaded: "Видео не загрузилось. Нажмите на него, чтобы повторить, или уберите."
            case let .videoFailed(message): message
            }
        }
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        discardUpload(id)
    }

    func markSent() {
        isSent = true
    }

    func discardAll() {
        for id in Array(uploads.keys) {
            discardUpload(id)
        }
        items.removeAll()
    }

    private func discardUpload(_ id: UUID) {
        guard let upload = uploads.removeValue(forKey: id) else { return }
        upload.task?.cancel()
        try? FileManager.default.removeItem(at: upload.source)
        if let prepared = upload.prepared {
            VideoPreparation.discard(prepared)
        }
        if !isSent, let state = upload.serverState {
            Task { await VideoUploadClient.shared.cancel(state) }
        }
    }

    private func contains(_ id: UUID) -> Bool {
        items.contains { $0.id == id }
    }

    private func update(_ id: UUID, _ change: (inout Item) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[index])
    }

    private static func message(for error: Error) -> String {
        if let notice = error.rateLimitNotice {
            return notice.message
        }
        if let localized = error as? LocalizedError, let description = localized.errorDescription {
            return description
        }
        return "Не удалось загрузить видео. Проверьте подключение."
    }
}

struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            PickedMovie(url: try PhotoAttachmentPicker.copyToDrafts(received.file))
        }
    }
}
