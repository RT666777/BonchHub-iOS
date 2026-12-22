import CryptoKit
import Foundation

nonisolated struct VideoQuota: Decodable, Sendable {
    let limitBytes: Int
    let usedBytes: Int
    let remainingBytes: Int?
    let isUnlimited: Bool
    let maxVideoBytes: Int
}

nonisolated enum VideoUploadError: LocalizedError, Equatable {
    case refused(code: String, message: String)
    case unavailable

    var errorDescription: String? {
        switch self {
        case let .refused(_, message): message
        case .unavailable: "Не удалось загрузить видео. Проверьте подключение."
        }
    }

    var code: String? {
        if case let .refused(code, _) = self { return code }
        return nil
    }
}

@MainActor
final class VideoUploadClient {
    static let shared = VideoUploadClient()

    enum Scope: String {
        case feed, messaging, suggestion
    }

    private let client: APIClient
    private let partRetries = 3

    init(client: APIClient = .shared) {
        self.client = client
    }

    func quota() async throws -> VideoQuota {
        try await client.performRequest(endpoint: "media/videos/quota", method: "GET", body: Optional<String>.none, requiresAuthenticatedSession: true)
    }

    func upload(
        fileURL: URL,
        scope: Scope,
        resuming: VideoUploadState? = nil,
        onStarted: ((VideoUploadState) -> Void)? = nil,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> VideoMediaPayload {
        let (size, sha256) = try await Self.sizeAndHash(of: fileURL)
        guard size > 0 else { throw VideoPreparation.Failure.unreadable }

        var state: VideoUploadState
        var offset = 0
        if let resuming, resuming.sizeBytes == size, resuming.sha256 == sha256,
           let status = try? await status(of: resuming.uploadId) {
            if let video = status.video { return video }
            if status.status == "uploading" {
                state = resuming
                offset = status.receivedBytes
            } else {
                state = try await start(size: size, sha256: sha256, scope: scope)
                onStarted?(state)
            }
        } else {
            state = try await start(size: size, sha256: sha256, scope: scope)
            onStarted?(state)
        }

        var restarted = false
        while true {
            do {
                try await sendParts(of: fileURL, size: size, from: offset, uploadId: state.uploadId, progress: progress)
                return try await complete(uploadId: state.uploadId)
            } catch let error as VideoUploadError where error.code == "upload_not_found" && !restarted {
                restarted = true
                state = try await start(size: size, sha256: sha256, scope: scope)
                onStarted?(state)
                offset = 0
            } catch let error as VideoUploadError where error.code == "upload_incomplete" {
                offset = try await status(of: state.uploadId).receivedBytes
            }
        }
    }

    func cancel(_ state: VideoUploadState) async {
        _ = try? await client.performDataRequest(
            endpoint: "media/videos/uploads/\(state.uploadId)",
            method: "DELETE",
            body: Optional<String>.none
        )
    }

    private struct StartBody: Encodable {
        let scope: String
        let sizeBytes: Int
        let sha256: String
    }

    private struct StartResponse: Decodable {
        let uploadId: String
        let videoId: Int
    }

    private struct StatusResponse: Decodable {
        let status: String
        let receivedBytes: Int
        let video: VideoMediaPayload?
    }

    private struct PartResponse: Decodable {
        let receivedBytes: Int
    }

    private struct CompleteResponse: Decodable {
        let video: VideoMediaPayload
    }

    private func start(size: Int, sha256: String, scope: Scope) async throws -> VideoUploadState {
        do {
            let response: StartResponse = try await client.performRequest(
                endpoint: "media/videos/uploads",
                method: "POST",
                body: StartBody(scope: scope.rawValue, sizeBytes: size, sha256: sha256),
                successfulStatusCodes: [201],
                requiresAuthenticatedSession: true
            )
            return VideoUploadState(uploadId: response.uploadId, videoId: response.videoId, sizeBytes: size, sha256: sha256)
        } catch {
            throw Self.translated(error)
        }
    }

    private func status(of uploadId: String) async throws -> StatusResponse {
        do {
            return try await client.performRequest(
                endpoint: "media/videos/uploads/\(uploadId)",
                method: "GET",
                body: Optional<String>.none
            )
        } catch {
            throw Self.translated(error)
        }
    }

    private func sendParts(
        of fileURL: URL,
        size: Int,
        from start: Int,
        uploadId: String,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        var offset = start
        var failures = 0
        while offset < size {
            try Task.checkCancellation()
            let length = min(Self.partSize, size - offset)
            let part = try await Self.read(fileURL, offset: offset, length: length)
            let base = offset
            do {
                let data = try await client.performRawBodyRequest(
                    endpoint: "media/videos/uploads/\(uploadId)",
                    method: "PUT",
                    queryItems: [URLQueryItem(name: "offset", value: String(offset))],
                    body: part
                ) { fraction in
                    progress((Double(base) + fraction * Double(length)) / Double(size))
                }
                offset = try JSONDecoder().decode(PartResponse.self, from: data).receivedBytes
                failures = 0
            } catch {
                if error.isCancellation { throw CancellationError() }
                let translated = Self.translated(error)
                if case let .refused(code, _) = translated as? VideoUploadError, code == "offset_mismatch",
                   let received = Self.receivedBytes(in: error) {
                    offset = received
                    continue
                }
                if translated is URLError, failures < partRetries {
                    failures += 1
                    try await Task.sleep(for: .seconds(Double(1 << failures)))
                    continue
                }
                throw translated
            }
        }
        progress(1)
    }

    private func complete(uploadId: String) async throws -> VideoMediaPayload {
        for _ in 0..<60 {
            do {
                let response: CompleteResponse = try await client.performRequest(
                    endpoint: "media/videos/uploads/\(uploadId)/complete",
                    method: "POST",
                    body: Optional<String>.none,
                    timeoutInterval: 120
                )
                return response.video
            } catch {
                if error.isCancellation { throw CancellationError() }
                let translated = Self.translated(error)
                if (translated as? VideoUploadError)?.code == "processing" {
                    try await Task.sleep(for: .seconds(1.5))
                    if let video = try? await status(of: uploadId).video { return video }
                    continue
                }
                throw translated
            }
        }
        throw VideoUploadError.unavailable
    }

    nonisolated static let partSize = 4 * 1024 * 1024

    nonisolated private static func sizeAndHash(of url: URL) async throws -> (Int, String) {
        try await Task.detached(priority: .utility) {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            var hasher = SHA256()
            var size = 0
            while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
                hasher.update(data: chunk)
                size += chunk.count
            }
            let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
            return (size, digest)
        }.value
    }

    nonisolated private static func read(_ url: URL, offset: Int, length: Int) async throws -> Data {
        try await Task.detached(priority: .utility) {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            try handle.seek(toOffset: UInt64(offset))
            return try handle.read(upToCount: length) ?? Data()
        }.value
    }

    nonisolated private struct RefusalDTO: Decodable {
        struct Detail: Decodable {
            let code: String
            let message: String
            let receivedBytes: Int?
        }

        let detail: Detail
    }

    nonisolated private static func refusal(in error: Error) -> RefusalDTO.Detail? {
        guard case let .httpStatus(_, body) = error as? APIClientError,
              let data = body?.data(using: .utf8) else { return nil }
        return (try? JSONDecoder().decode(RefusalDTO.self, from: data))?.detail
    }

    nonisolated private static func receivedBytes(in error: Error) -> Int? {
        refusal(in: error)?.receivedBytes
    }

    nonisolated static func translated(_ error: Error) -> Error {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return CancellationError() }
        if error is VideoUploadError || error is VideoPreparation.Failure || error is URLError { return error }
        if case .rateLimited = error as? APIClientError { return error }
        if let detail = refusal(in: error) {
            return VideoUploadError.refused(code: detail.code, message: detail.message)
        }
        return VideoUploadError.unavailable
    }
}
