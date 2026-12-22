import Foundation

nonisolated struct VideoUploadState: Codable, Hashable, Sendable {
    let uploadId: String
    let videoId: Int
    let sizeBytes: Int
    let sha256: String
}
