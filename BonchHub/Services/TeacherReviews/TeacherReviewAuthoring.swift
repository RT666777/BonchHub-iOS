import Foundation

protocol PostPhotoUploading {
    func uploadPhoto(
        jpegData: Data,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> PostPhoto
}

protocol TeacherReviewAuthoring: PostPhotoUploading {
    func snapshot(teacherID: Int) async throws -> OwnTeacherReviewSnapshot
    func create(teacherID: Int, content: TeacherReviewContent, photoIDs: [Int]) async throws -> OwnTeacherReviewSnapshot
    func update(
        reviewID: Int,
        teacherID: Int,
        content: TeacherReviewContent,
        photoIDs: [Int]
    ) async throws -> OwnTeacherReviewSnapshot
    func delete(reviewID: Int, teacherID: Int) async throws -> OwnTeacherReviewSnapshot
}

struct RemoteTeacherReviewAuthoring: TeacherReviewAuthoring {
    private static let timeout: TimeInterval = 20

    func snapshot(teacherID: Int) async throws -> OwnTeacherReviewSnapshot {
        try await request(
            "teacher_reviews/mine",
            method: "GET",
            queryItems: [URLQueryItem(name: "teacherId", value: String(teacherID))]
        )
    }

    func create(teacherID: Int, content: TeacherReviewContent, photoIDs: [Int]) async throws -> OwnTeacherReviewSnapshot {
        try await request(
            "teacher_reviews",
            method: "POST",
            body: CreateBody(
                teacherId: teacherID,
                text: content.text,
                stars: content.rating,
                isAnonymous: content.isAnonymous,
                photoIds: photoIDs
            ),
            successfulStatusCodes: [201]
        )
    }

    func update(
        reviewID: Int,
        teacherID: Int,
        content: TeacherReviewContent,
        photoIDs: [Int]
    ) async throws -> OwnTeacherReviewSnapshot {
        try await request(
            "teacher_reviews/\(reviewID)",
            method: "PUT",
            body: ContentBody(
                text: content.text,
                stars: content.rating,
                isAnonymous: content.isAnonymous,
                photoIds: photoIDs
            )
        )
    }

    func delete(reviewID: Int, teacherID: Int) async throws -> OwnTeacherReviewSnapshot {
        try await request("teacher_reviews/\(reviewID)", method: "DELETE")
    }

    func uploadPhoto(
        jpegData: Data,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> PostPhoto {
        do {
            let response: UploadedPhotoDTO = try await APIClient.shared.performMultipartUpload(
                endpoint: "teacher_reviews/photos",
                files: [
                    MultipartFormFile(
                        fieldName: "file",
                        fileName: "photo.jpg",
                        mimeType: "image/jpeg",
                        data: jpegData
                    )
                ],
                successfulStatusCodes: [201],
                progress: progress
            )
            guard let photo = response.photo.photo else { throw URLError(.cannotParseResponse) }
            return photo
        } catch {
            throw Self.authoringError(for: error)
        }
    }

    private func request<Body: Encodable>(
        _ endpoint: String,
        method: String,
        body: Body? = nil as NoBody?,
        queryItems: [URLQueryItem]? = nil,
        successfulStatusCodes: Set<Int> = [200]
    ) async throws -> OwnTeacherReviewSnapshot {
        do {
            let response: SnapshotDTO = try await APIClient.shared.performRequest(
                endpoint: endpoint,
                method: method,
                body: body,
                queryItems: queryItems,
                timeoutInterval: Self.timeout,
                successfulStatusCodes: successfulStatusCodes,
                requiresAuthenticatedSession: true
            )
            return response.snapshot(receivedAt: Date())
        } catch {
            throw Self.authoringError(for: error)
        }
    }

    static func authoringError(for error: Error) -> Error {
        if error.isCancellation { return CancellationError() }
        if error is URLError || error is DecodingError { return TeacherReviewAuthoringError.unavailable }

        guard let apiError = error as? APIClientError else { return error }
        switch apiError {
        case .missingSession, .sessionExpired:
            return TeacherReviewAuthoringError.signInRequired
        case .unsupported:
            return TeacherReviewAuthoringError.unavailable
        case .rateLimited:
            return apiError
        case let .httpStatus(status, body):
            if let refusal = RefusalDTO.decode(from: body) {
                return refusal.error
            }
            switch status {
            case 401: return TeacherReviewAuthoringError.signInRequired
            case 404: return TeacherReviewAuthoringError.reviewNotFound
            default: return TeacherReviewAuthoringError.unavailable
            }
        }
    }
}

private struct NoBody: Encodable {}

private struct ContentBody: Encodable {
    let text: String
    let stars: Int
    let isAnonymous: Bool
    let photoIds: [Int]
}

private struct CreateBody: Encodable {
    let teacherId: Int
    let text: String
    let stars: Int
    let isAnonymous: Bool
    let photoIds: [Int]
}

private struct SnapshotDTO: Decodable {
    let teacherId: Int
    let review: ReviewDTO?
    let limits: LimitsDTO

    func snapshot(receivedAt now: Date) -> OwnTeacherReviewSnapshot {
        OwnTeacherReviewSnapshot(
            teacherID: teacherId,
            review: review.map(\.review),
            limits: limits.limits(receivedAt: now)
        )
    }
}

private struct ReviewDTO: Decodable {
    let id: Int
    let teacherId: Int
    let text: String
    let stars: Int?
    let isAnonymous: Bool
    let author: String?
    let createdAt: String?
    let editedAt: String?
    let photos: [PostPhotoPayload]?

    var review: OwnTeacherReview {
        OwnTeacherReview(
            id: id,
            teacherID: teacherId,
            content: TeacherReviewContent(text: text, rating: stars ?? 0, isAnonymous: isAnonymous),
            authorName: author?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
                ?? (isAnonymous ? "Анонимно" : "Студент"),
            createdAt: TeacherReviewDateParser.parse(createdAt),
            editedAt: editedAt.map { TeacherReviewDateParser.parse($0) },
            photos: photos?.compactMap(\.photo) ?? []
        )
    }
}

private struct UploadedPhotoDTO: Decodable {
    let photoId: Int
    let photo: PostPhotoPayload
}

private struct LimitsDTO: Decodable {
    let editsPerDay: Int
    let editsLeft: Int
    let editAvailableInSeconds: Int?
    let createBlockedReason: String?
    let createAvailableInSeconds: Int?
    let recreateCooldownHours: Int

    func limits(receivedAt now: Date) -> TeacherReviewLimits {
        let createBlock: TeacherReviewLimits.CreateBlock?
        if let seconds = createAvailableInSeconds {
            createBlock = TeacherReviewLimits.CreateBlock(
                reason: createBlockedReason == "create_limit" ? .dailyLimit : .recentlyDeleted,
                availableAt: now.addingTimeInterval(TimeInterval(seconds))
            )
        } else {
            createBlock = nil
        }

        return TeacherReviewLimits(
            editsPerDay: editsPerDay,
            editsLeft: editsLeft,
            editAvailableAt: editAvailableInSeconds.map { now.addingTimeInterval(TimeInterval($0)) },
            createBlock: createBlock,
            recreateCooldownHours: recreateCooldownHours
        )
    }
}

private struct RefusalDTO: Decodable {
    struct Detail: Decodable {
        let code: String
        let message: String?
        let reviewId: Int?
    }

    let detail: Detail

    static func decode(from body: String?) -> Detail? {
        guard let data = body?.data(using: .utf8) else { return nil }
        return (try? JSONDecoder().decode(RefusalDTO.self, from: data))?.detail
    }
}

private extension RefusalDTO.Detail {
    var error: TeacherReviewAuthoringError {
        switch code {
        case "already_reviewed": return .alreadyReviewed(reviewID: reviewId)
        case "review_not_found": return .reviewNotFound
        case "not_review_author": return .notAuthor
        case "photo_unavailable": return .photoUnavailable
        default:
            if let message, !message.isEmpty { return .refused(message) }
            return .unavailable
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
