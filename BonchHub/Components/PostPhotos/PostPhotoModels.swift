import CoreGraphics
import Foundation

nonisolated struct PostPhoto: Identifiable, Hashable, Codable {
    let id: Int
    let fullURL: URL
    let previewURL: URL
    let pixelWidth: Int
    let pixelHeight: Int
    let placeholder: Data?
    var video: PostVideo? = nil

    static let maxCount = 4

    var pixelSize: CGSize {
        CGSize(width: max(pixelWidth, 1), height: max(pixelHeight, 1))
    }

    @MainActor var media: ChatBubbleMedia {
        media(autoplays: false)
    }

    @MainActor func media(autoplays: Bool) -> ChatBubbleMedia {
        ChatBubbleMedia(
            displayURL: previewURL,
            fullURL: fullURL,
            pixelSize: pixelSize,
            placeholder: placeholder,
            uploadProgressKey: nil,
            video: video.flatMap { $0.bubbleVideo(autoplays: autoplays) }
        )
    }

    var mediaRef: PostMediaRef {
        PostMediaRef(type: video == nil ? "photo" : "video", id: id)
    }

    var mediaKey: String {
        video == nil ? "photo-\(id)" : "video-\(id)"
    }
}

nonisolated struct PostVideo: Hashable, Codable {
    let streamURL: URL?
    let durationMs: Int
    let hasAudio: Bool
    var localFileURL: URL? = nil

    @MainActor func bubbleVideo(autoplays: Bool) -> ChatBubbleVideo? {
        let source: ChatVideoSource
        if let localFileURL {
            source = .file(localFileURL)
        } else if let streamURL {
            source = .remote(streamURL)
        } else {
            return nil
        }
        return ChatBubbleVideo(source: source, durationMs: durationMs, hasAudio: hasAudio, autoplays: autoplays)
    }
}

nonisolated struct PostMediaRef: Encodable, Hashable {
    let type: String
    let id: Int
}

nonisolated struct VideoMediaPayload: Decodable, Hashable {
    let id: Int
    let width: Int
    let height: Int
    let durationMs: Int?
    let hasAudio: Bool?
    let sizeBytes: Int?
    let placeholder: String?
    let posterUrl: String?
    let thumbnailUrl: String?
    let url: String?

    var postPhoto: PostPhoto? {
        guard let poster = posterUrl.flatMap(URL.init(string:)), width > 0, height > 0 else { return nil }
        return PostPhoto(
            id: id,
            fullURL: poster,
            previewURL: poster,
            pixelWidth: width,
            pixelHeight: height,
            placeholder: placeholder.flatMap { Data(base64Encoded: $0) },
            video: PostVideo(
                streamURL: url.flatMap(URL.init(string:)),
                durationMs: durationMs ?? 0,
                hasAudio: hasAudio ?? true
            )
        )
    }
}

nonisolated enum MediaItemPayload: Decodable, Hashable {
    case photo(PostPhotoPayload)
    case video(VideoMediaPayload)
    case unknown

    private enum CodingKeys: String, CodingKey { case type }

    init(from decoder: Decoder) throws {
        let type = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(String.self, forKey: .type)
        switch type {
        case "video": self = .video(try VideoMediaPayload(from: decoder))
        case "photo", nil: self = .photo(try PostPhotoPayload(from: decoder))
        default: self = .unknown
        }
    }

    var postPhoto: PostPhoto? {
        switch self {
        case let .photo(payload): payload.photo
        case let .video(payload): payload.postPhoto
        case .unknown: nil
        }
    }
}

extension PostPhotoPayload {
    nonisolated var photo: PostPhoto? {
        guard let fullURL = URL(string: url),
              let previewURL = URL(string: previewUrl),
              width > 0, height > 0 else {
            return nil
        }
        return PostPhoto(
            id: id,
            fullURL: fullURL,
            previewURL: previewURL,
            pixelWidth: width,
            pixelHeight: height,
            placeholder: placeholder.flatMap { Data(base64Encoded: $0) }
        )
    }
}
