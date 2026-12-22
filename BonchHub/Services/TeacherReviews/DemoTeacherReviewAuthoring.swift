import UIKit

final class DemoTeacherReviewAuthoring: TeacherReviewAuthoring {
    static let shared = DemoTeacherReviewAuthoring()

    private let editsPerDay = 3
    private let recreateCooldownHours = 24
    private let day: TimeInterval = 24 * 60 * 60

    private var reviews: [Int: OwnTeacherReview] = [:]
    private var edits: [Int: [Date]] = [:]
    private var deletions: [Int: Date] = [:]
    private var nextReviewID = 900_000
    private var unattachedPhotos: [Int: PostPhoto] = [:]
    private var nextPhotoID = 950_000

    private init() {}

    var reviewsByTeacher: [Int: OwnTeacherReview] { reviews }

    func snapshot(teacherID: Int) async throws -> OwnTeacherReviewSnapshot {
        makeSnapshot(teacherID: teacherID, now: Date())
    }

    func create(teacherID: Int, content: TeacherReviewContent, photoIDs: [Int]) async throws -> OwnTeacherReviewSnapshot {
        let now = Date()
        if let existing = reviews[teacherID] {
            throw TeacherReviewAuthoringError.alreadyReviewed(reviewID: existing.id)
        }
        if let block = limits(teacherID: teacherID, now: now).activeCreateBlock(at: now) {
            throw TeacherReviewAuthoringError.recentlyDeleted(availableAt: block.availableAt)
        }
        let content = try validated(content)
        let photos = try attachablePhotos(photoIDs, current: [])

        nextReviewID += 1
        reviews[teacherID] = makeReview(
            id: nextReviewID,
            teacherID: teacherID,
            content: content,
            photos: photos,
            createdAt: now,
            editedAt: nil
        )
        photoIDs.forEach { unattachedPhotos[$0] = nil }
        return makeSnapshot(teacherID: teacherID, now: now)
    }

    func update(
        reviewID: Int,
        teacherID: Int,
        content: TeacherReviewContent,
        photoIDs: [Int]
    ) async throws -> OwnTeacherReviewSnapshot {
        let now = Date()
        guard let existing = reviews[teacherID], existing.id == reviewID else {
            throw TeacherReviewAuthoringError.reviewNotFound
        }
        let content = try validated(content)
        let photos = try attachablePhotos(photoIDs, current: existing.photos)
        guard content != existing.content || photos != existing.photos else {
            return makeSnapshot(teacherID: teacherID, now: now)
        }

        let limits = limits(teacherID: teacherID, now: now)
        guard limits.canEdit(at: now) else {
            throw TeacherReviewAuthoringError.editLimit(limit: editsPerDay, availableAt: limits.editAvailableAt)
        }

        edits[teacherID, default: []].append(now)
        reviews[teacherID] = makeReview(
            id: reviewID,
            teacherID: teacherID,
            content: content,
            photos: photos,
            createdAt: existing.createdAt,
            editedAt: now
        )
        photoIDs.forEach { unattachedPhotos[$0] = nil }
        return makeSnapshot(teacherID: teacherID, now: now)
    }

    func delete(reviewID: Int, teacherID: Int) async throws -> OwnTeacherReviewSnapshot {
        let now = Date()
        guard reviews[teacherID]?.id == reviewID else {
            throw TeacherReviewAuthoringError.reviewNotFound
        }
        reviews[teacherID] = nil
        deletions[teacherID] = now
        return makeSnapshot(teacherID: teacherID, now: now)
    }

    func uploadPhoto(
        jpegData: Data,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> PostPhoto {
        guard let image = UIImage(data: jpegData), let cgImage = image.cgImage else {
            throw TeacherReviewAuthoringError.refused("Не удалось прочитать фото.")
        }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("teacher-review-photos-demo", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileURL = directory.appendingPathComponent("\(UUID().uuidString).jpg")
        try jpegData.write(to: fileURL, options: .atomic)
        progress(1)

        nextPhotoID += 1
        let photo = PostPhoto(
            id: nextPhotoID,
            fullURL: fileURL,
            previewURL: fileURL,
            pixelWidth: cgImage.width,
            pixelHeight: cgImage.height,
            placeholder: nil
        )
        unattachedPhotos[photo.id] = photo
        return photo
    }

    private func attachablePhotos(_ photoIDs: [Int], current: [PostPhoto]) throws -> [PostPhoto] {
        guard photoIDs.count <= PostPhoto.maxCount, Set(photoIDs).count == photoIDs.count else {
            throw TeacherReviewAuthoringError.refused("К отзыву можно приложить не больше \(PostPhoto.maxCount) фото.")
        }
        let currentByID = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0) })
        return try photoIDs.map { photoID in
            guard let photo = currentByID[photoID] ?? unattachedPhotos[photoID] else {
                throw TeacherReviewAuthoringError.photoUnavailable
            }
            return photo
        }
    }

    private func validated(_ content: TeacherReviewContent) throws -> TeacherReviewContent {
        let content = content.normalized
        guard !content.text.isEmpty else { throw TeacherReviewAuthoringError.refused("Напишите текст отзыва.") }
        return content
    }

    private func limits(teacherID: Int, now: Date) -> TeacherReviewLimits {
        let recentEdits = (edits[teacherID] ?? []).filter { now.timeIntervalSince($0) < day }.sorted()
        edits[teacherID] = recentEdits

        let editsLeft = max(0, editsPerDay - recentEdits.count)
        let editAvailableAt = editsLeft == 0 && recentEdits.count >= editsPerDay
            ? recentEdits[recentEdits.count - editsPerDay].addingTimeInterval(day)
            : nil

        var createBlock: TeacherReviewLimits.CreateBlock?
        if reviews[teacherID] == nil, let deletedAt = deletions[teacherID] {
            let availableAt = deletedAt.addingTimeInterval(TimeInterval(recreateCooldownHours) * 60 * 60)
            if availableAt > now {
                createBlock = TeacherReviewLimits.CreateBlock(reason: .recentlyDeleted, availableAt: availableAt)
            }
        }

        return TeacherReviewLimits(
            editsPerDay: editsPerDay,
            editsLeft: editsLeft,
            editAvailableAt: editAvailableAt,
            createBlock: createBlock,
            recreateCooldownHours: recreateCooldownHours
        )
    }

    private func makeSnapshot(teacherID: Int, now: Date) -> OwnTeacherReviewSnapshot {
        OwnTeacherReviewSnapshot(
            teacherID: teacherID,
            review: reviews[teacherID],
            limits: limits(teacherID: teacherID, now: now)
        )
    }

    private func makeReview(
        id: Int,
        teacherID: Int,
        content: TeacherReviewContent,
        photos: [PostPhoto],
        createdAt: Date,
        editedAt: Date?
    ) -> OwnTeacherReview {
        OwnTeacherReview(
            id: id,
            teacherID: teacherID,
            content: content,
            authorName: content.isAnonymous ? "Анонимно" : "Студент Бонч",
            createdAt: createdAt,
            editedAt: editedAt,
            photos: photos
        )
    }
}
