import Combine
import Foundation

@MainActor
final class OwnTeacherReviewStore: ObservableObject {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed
    }

    @Published private(set) var snapshot: OwnTeacherReviewSnapshot?
    @Published private(set) var loadState: LoadState = .idle
    @Published private(set) var isWriting = false

    let teacherID: TeacherProfile.ID
    private weak var directory: TeacherDirectoryStore?
    private var authoring: (any TeacherReviewAuthoring)?

    init(teacherID: TeacherProfile.ID) {
        self.teacherID = teacherID
    }

    var review: OwnTeacherReview? { snapshot?.review }
    var limits: TeacherReviewLimits { snapshot?.limits ?? .unknown }

    func attach(to directory: TeacherDirectoryStore) {
        guard self.directory !== directory else { return }
        self.directory = directory
        authoring = directory.reviewAuthoring
    }

    func load() async {
        guard let authoring, loadState != .loading else { return }
        loadState = .loading
        do {
            snapshot = try await authoring.snapshot(teacherID: teacherID)
            loadState = .loaded
        } catch {
            guard !error.isCancellation else {
                loadState = snapshot == nil ? .idle : .loaded
                return
            }
            loadState = .failed
        }
    }

    var photoUploader: (any PostPhotoUploading)? { authoring }

    func create(_ content: TeacherReviewContent, photoIDs: [Int]) async throws {
        try await write { authoring in
            do {
                return try await authoring.create(
                    teacherID: self.teacherID,
                    content: content.normalized,
                    photoIDs: photoIDs
                )
            } catch TeacherReviewAuthoringError.alreadyReviewed(let reviewID) {
                await self.refreshAfterConflict()
                throw TeacherReviewAuthoringError.alreadyReviewed(reviewID: reviewID)
            }
        }
    }

    func update(_ content: TeacherReviewContent, photoIDs: [Int]) async throws {
        guard let review else { throw TeacherReviewAuthoringError.reviewNotFound }
        try await write { authoring in
            do {
                return try await authoring.update(
                    reviewID: review.id,
                    teacherID: self.teacherID,
                    content: content.normalized,
                    photoIDs: photoIDs
                )
            } catch TeacherReviewAuthoringError.reviewNotFound {
                await self.refreshAfterConflict()
                throw TeacherReviewAuthoringError.reviewNotFound
            }
        }
    }

    func delete() async throws {
        guard let review else { return }
        try await write { authoring in
            do {
                return try await authoring.delete(reviewID: review.id, teacherID: self.teacherID)
            } catch TeacherReviewAuthoringError.reviewNotFound {
                return try await authoring.snapshot(teacherID: self.teacherID)
            }
        }
    }

    private func write(
        _ operation: (any TeacherReviewAuthoring) async throws -> OwnTeacherReviewSnapshot
    ) async throws {
        guard let authoring else { throw TeacherReviewAuthoringError.unavailable }
        guard !isWriting else { throw CancellationError() }
        isWriting = true
        defer { isWriting = false }

        let before = review
        let after = try await operation(authoring)
        snapshot = after
        loadState = .loaded
        if before != after.review {
            directory?.applyOwnReviewChange(teacherID: teacherID, from: before, to: after.review)
        }
    }

    private func refreshAfterConflict() async {
        guard let authoring else { return }
        let before = review
        guard let fresh = try? await authoring.snapshot(teacherID: teacherID) else { return }
        snapshot = fresh
        loadState = .loaded
        if before != fresh.review {
            directory?.applyOwnReviewChange(teacherID: teacherID, from: before, to: fresh.review)
        }
    }
}
