import Foundation

nonisolated struct UserMessagePhoto: Codable, Hashable, Identifiable {
    enum Source: Codable, Hashable {
        case remote(id: Int, full: URL, preview: URL, thumbnail: URL)
        case outbox(fileName: String)
    }

    let source: Source
    let pixelWidth: Int
    let pixelHeight: Int
    let placeholder: Data?
    var video: UserMessageVideo? = nil

    var id: String {
        switch source {
        case let .remote(id, _, _, _):
            return video == nil ? "remote-\(id)" : "remote-video-\(id)"
        case let .outbox(fileName):
            return "outbox-\(fileName)"
        }
    }

    var mediaType: String { video == nil ? "photo" : "video" }

    var serverId: Int? {
        if case let .remote(id, _, _, _) = source { return id }
        return nil
    }

    var fullURL: URL {
        switch source {
        case let .remote(_, full, _, _):
            return full
        case let .outbox(fileName):
            return UserMessagingPhotoOutbox.fileURL(for: fileName)
        }
    }

    var previewURL: URL {
        switch source {
        case let .remote(_, _, preview, _):
            return preview
        case let .outbox(fileName):
            return UserMessagingPhotoOutbox.fileURL(for: UserMessagingPhotoOutbox.previewFileName(for: fileName))
        }
    }

    var thumbnailURL: URL {
        switch source {
        case let .remote(_, _, _, thumbnail):
            return thumbnail
        case let .outbox(fileName):
            return UserMessagingPhotoOutbox.fileURL(for: UserMessagingPhotoOutbox.previewFileName(for: fileName))
        }
    }

    var uploadProgressKey: String? {
        if case let .outbox(fileName) = source {
            return UserMessagingPhotoOutbox.progressKey(for: fileName)
        }
        return nil
    }
}

nonisolated struct UserMessageVideo: Codable, Hashable {
    let durationMs: Int
    let hasAudio: Bool
    var outboxFileName: String? = nil

    var localFileURL: URL? {
        outboxFileName.map(UserMessagingPhotoOutbox.fileURL(for:))
    }
}

nonisolated struct PendingMessageVideo: Codable, Hashable {
    let durationMs: Int
    let hasAudio: Bool
    var uploadState: VideoUploadState?
}

nonisolated struct PendingMessagePhoto: Codable, Hashable {
    let fileName: String
    let pixelWidth: Int
    let pixelHeight: Int
    var uploaded: UserMessagePhoto?
    var uploadedAt: Date?
    var video: PendingMessageVideo?

    var localPhoto: UserMessagePhoto {
        UserMessagePhoto(
            source: .outbox(fileName: fileName),
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            placeholder: nil,
            video: video.map { video in
                UserMessageVideo(
                    durationMs: video.durationMs,
                    hasAudio: video.hasAudio,
                    outboxFileName: UserMessagingPhotoOutbox.playableVideoFileName(for: fileName)
                )
            }
        )
    }

    func usableUpload(now: Date = Date()) -> UserMessagePhoto? {
        guard let uploaded, let uploadedAt,
              now.timeIntervalSince(uploadedAt) < UserMessagingPhotoOutbox.uploadLifetime else {
            return nil
        }
        return uploaded
    }
}

nonisolated enum UserMessagePhotoText {
    static let maximumPhotos = 10

    static func label(count: Int) -> String {
        count <= 1 ? "Фото" : "Альбом: \(count) фото"
    }

    static func label(photos: Int, videos: Int) -> String {
        guard videos > 0 else { return label(count: photos) }
        if photos == 0, videos == 1 { return "Видео" }
        let parts = (photos > 0 ? ["\(photos) фото"] : []) + ["\(videos) видео"]
        return "Альбом: " + parts.joined(separator: ", ")
    }

    static func label(for album: [UserMessagePhoto]) -> String {
        let videos = album.filter { $0.video != nil }.count
        return label(photos: album.count - videos, videos: videos)
    }

    static func summary(count: Int, caption: String?) -> String {
        let trimmed = caption?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? label(count: count) : trimmed
    }

    static func summary(album: [UserMessagePhoto], caption: String?) -> String {
        let trimmed = caption?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? label(for: album) : trimmed
    }
}
