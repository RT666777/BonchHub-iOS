import Foundation

nonisolated struct RemoteTeacherTagsRepository: TeacherTagsRepository {
    private static let timeout: TimeInterval = 15

    func snapshot(teacherID: Int, voterID: String?) async throws -> TeacherTagsSnapshot {
        let response: SnapshotDTO = try await request("teacher_tags/\(teacherID)", method: "GET")
        return response.snapshot
    }

    func replaceVotes(
        _ update: TeacherTagVotesUpdate,
        teacherID: Int,
        voterID: String
    ) async throws -> TeacherTagsSnapshot {
        let response: SnapshotDTO = try await request(
            "teacher_tags/\(teacherID)/votes",
            method: "PUT",
            body: TeacherTagVotesBody(update),
            requiresSession: true
        )
        return response.snapshot
    }

    func report(
        tagID: String,
        reason: TeacherTagReportReason,
        teacherID: Int,
        voterID: String
    ) async throws -> TeacherTagsSnapshot {
        let response: SnapshotDTO = try await request(
            "teacher_tags/\(teacherID)/reports",
            method: "POST",
            body: ReportBody(tagId: tagID, reason: reason.rawValue),
            requiresSession: true
        )
        return response.snapshot
    }

    private func request<Response: Decodable & Sendable, Body: Encodable & Sendable>(
        _ endpoint: String,
        method: String,
        body: Body? = nil as NoBody?,
        requiresSession: Bool = false,
        successfulStatusCodes: Set<Int> = [200]
    ) async throws -> Response {
        do {
            return try await APIClient.shared.performRequest(
                endpoint: endpoint,
                method: method,
                body: body,
                timeoutInterval: Self.timeout,
                successfulStatusCodes: successfulStatusCodes,
                requiresAuthenticatedSession: requiresSession
            )
        } catch {
            throw Self.repositoryError(for: error)
        }
    }

    private func write<Body: Encodable & Sendable>(
        _ endpoint: String,
        method: String = "POST",
        body: Body?,
        successfulStatusCodes: Set<Int> = [200]
    ) async throws {
        let _: StatusDTO = try await request(
            endpoint,
            method: method,
            body: body,
            requiresSession: true,
            successfulStatusCodes: successfulStatusCodes
        )
    }

    static func repositoryError(for error: Error) -> Error {
        if error is CancellationError { return error }
        if let urlError = error as? URLError {
            return urlError.code == .cancelled ? CancellationError() : TeacherTagsRepositoryError.unavailable
        }
        if error is DecodingError { return TeacherTagsRepositoryError.unavailable }

        guard let apiError = error as? APIClientError else { return error }
        switch apiError {
        case .missingSession, .sessionExpired, .rateLimited:
            return apiError
        case .unsupported:
            return TeacherTagsRepositoryError.unavailable
        case .httpStatus(_, let body):
            return RefusalDTO.decode(from: body)?.error ?? TeacherTagsRepositoryError.unavailable
        }
    }
}

private nonisolated struct NoBody: Encodable, Sendable {}

private nonisolated struct ReportBody: Encodable, Sendable {
    let tagId: String
    let reason: String
}

private nonisolated struct StatusDTO: Decodable, Sendable {
    let status: String?
}

private typealias SnapshotDTO = TeacherTagsSnapshotDTO
private typealias RefusalDTO = TeacherTagsRefusalDTO
