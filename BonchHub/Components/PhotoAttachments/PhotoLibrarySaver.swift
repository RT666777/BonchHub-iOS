import Photos
import UIKit

@MainActor
enum PhotoLibrarySaver {
    static func save(imageAt url: URL) async -> GalleryActionOutcome {
        switch await authorization() {
        case .authorized, .limited:
            break
        case .denied, .restricted:
            return .failure("Разрешите приложению добавлять фото: Настройки → Конфиденциальность → Фото.")
        case .notDetermined:
            return .none
        @unknown default:
            return .failure("Нет доступа к «Фото».")
        }

        guard let image = await ImageCacheService.shared.image(for: url) else {
            return .failure("Фото не загрузилось. Проверьте подключение и попробуйте ещё раз.")
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
            return .done("Фото сохранено")
        } catch {
            return .failure("Не удалось сохранить фото.")
        }
    }

    static func save(video: GalleryVideo) async -> GalleryActionOutcome {
        switch await authorization() {
        case .authorized, .limited:
            break
        case .denied, .restricted:
            return .failure("Разрешите приложению добавлять видео: Настройки → Конфиденциальность → Фото.")
        case .notDetermined:
            return .none
        @unknown default:
            return .failure("Нет доступа к «Фото».")
        }

        guard let url = await GalleryVideoPlaybackScope.url(for: video.source) else {
            return .failure("Видео не загрузилось. Проверьте подключение и попробуйте ещё раз.")
        }
        let fileURL: URL
        var downloaded: URL?
        if url.isFileURL {
            fileURL = url
        } else {
            do {
                let (temporary, response) = try await URLSession.shared.download(from: url)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                let pathExtension = response.mimeType == "video/quicktime" ? "mov" : "mp4"
                let destination = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(pathExtension)")
                try FileManager.default.moveItem(at: temporary, to: destination)
                downloaded = destination
                fileURL = destination
            } catch {
                return .failure("Видео не загрузилось. Проверьте подключение и попробуйте ещё раз.")
            }
        }
        defer {
            if let downloaded { try? FileManager.default.removeItem(at: downloaded) }
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileURL)
            }
            return .done("Видео сохранено")
        } catch {
            return .failure("Не удалось сохранить видео.")
        }
    }

    private static func authorization() async -> PHAuthorizationStatus {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        guard status == .notDetermined else { return status }
        return await PHPhotoLibrary.requestAuthorization(for: .addOnly)
    }
}
