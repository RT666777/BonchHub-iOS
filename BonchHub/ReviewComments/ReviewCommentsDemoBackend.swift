import Foundation
import UIKit

@MainActor
final class ReviewCommentsDemoBackend: ReviewCommentsBackend {
    static let shared = ReviewCommentsDemoBackend()

    private var commentsByReviewID: [Int: [StoredComment]]
    private var nextID: Int
    private var uploadedPhotos: [Int: CommentPhoto] = [:]
    private var nextPhotoID = 1
    private var reviewReactions: [Int: ReactionSummary]

    private init() {
        let stored = Self.load()
        commentsByReviewID = stored
        reviewReactions = Self.loadReviewReactions()
        nextID = (stored.values.flatMap { $0 }.map(\.id).max() ?? 0) + 1
    }

    func page(reviewID: Int, beforeID: Int?, limit: Int) async throws -> CommentThreadPage {
        seedSampleCommentsIfEmpty(reviewID: reviewID)
        return CommentThreadPage(
            comments: (commentsByReviewID[reviewID] ?? []).map(\.comment),
            nextBeforeID: nil,
            hasMore: false
        )
    }

    func create(
        reviewID: Int,
        body: String,
        isAnonymous: Bool,
        clientCommentID: String,
        photoID: Int?
    ) async throws -> ThreadComment {
        if let existing = commentsByReviewID[reviewID]?
            .first(where: { $0.comment.clientCommentID == clientCommentID }) {
            return existing.comment
        }

        let stored = StoredComment(
            id: nextID,
            comment: ThreadComment(
                serverID: nextID,
                threadID: reviewID,
                clientCommentID: clientCommentID,
                authorUserID: APIClient.shared.authenticatedUserId ?? DemoModeStore.reviewUserId,
                authorName: "Вы",
                body: body,
                createdAt: Date(),
                isAnonymous: isAnonymous,
                isDeleted: false,
                isMine: true,
                isPending: false,
                photo: photoID.flatMap { uploadedPhotos.removeValue(forKey: $0) }
            )
        )
        nextID += 1
        commentsByReviewID[reviewID, default: []].append(stored)
        save()
        return stored.comment
    }

    func delete(commentID: Int) async throws -> CommentDeletion {
        guard let reviewID = commentsByReviewID.first(where: { _, stored in
            stored.contains { $0.id == commentID }
        })?.key else {
            throw APIClientError.httpStatus(404, body: nil)
        }

        commentsByReviewID[reviewID] = commentsByReviewID[reviewID]?.map { stored in
            guard stored.id == commentID else { return stored }
            var updated = stored
            updated.comment.isDeleted = true
            updated.comment.photo = nil
            updated.comment.reactions = .none
            return updated
        }
        save()

        return CommentDeletion(
            threadID: reviewID,
            commentID: commentID,
            commentsCount: liveCount(for: reviewID)
        )
    }

    func social(teacherID: Int, reviewIDs: [Int]) async throws -> [Int: ReviewSocialSummary] {
        seedSampleReviewReactionsIfNeeded(reviewIDs: reviewIDs)
        return Dictionary(uniqueKeysWithValues: reviewIDs.map { reviewID in
            (reviewID, ReviewSocialSummary(
                commentsCount: liveCount(for: reviewID),
                reactions: reviewReactions[reviewID] ?? .none
            ))
        })
    }

    func setReviewReaction(reviewID: Int, emoji: String?) async throws -> ReactionSummary {
        let reactions = Self.settingMine(
            emoji.map(ChatReactionCatalog.canonical),
            on: reviewReactions[reviewID] ?? .none
        )
        reviewReactions[reviewID] = reactions
        saveReviewReactions()
        return reactions
    }

    func setReaction(commentID: Int, emoji: String?) async throws -> CommentReactionUpdate {
        guard let reviewID = commentsByReviewID.first(where: { _, stored in
            stored.contains { $0.id == commentID }
        })?.key,
              let index = commentsByReviewID[reviewID]?.firstIndex(where: { $0.id == commentID }),
              var comment = commentsByReviewID[reviewID]?[index].comment else {
            throw APIClientError.httpStatus(404, body: nil)
        }
        guard !comment.isDeleted else {
            throw APIClientError.httpStatus(409, body: nil)
        }

        comment.reactions = Self.settingMine(
            emoji.map(ChatReactionCatalog.canonical),
            on: comment.reactions
        )
        let reactions = comment.reactions
        commentsByReviewID[reviewID]?[index].comment = comment
        save()

        return CommentReactionUpdate(threadID: reviewID, commentID: commentID, reactions: reactions)
    }

    private static func settingMine(_ wanted: String?, on current: ReactionSummary) -> ReactionSummary {
        var reactions = current
        if reactions.mine != wanted {
            if let previous = reactions.mine,
               let previousIndex = reactions.counts.firstIndex(where: { $0.emoji == previous }) {
                reactions.counts[previousIndex].count -= 1
            }
            if let wanted {
                if let wantedIndex = reactions.counts.firstIndex(where: { $0.emoji == wanted }) {
                    reactions.counts[wantedIndex].count += 1
                } else {
                    reactions.counts.append(ReactionCount(emoji: wanted, count: 1))
                }
            }
            reactions.counts = reactions.counts.filter { $0.count > 0 }
            reactions.counts = reactions.counts.enumerated()
                .sorted { lhs, rhs in
                    lhs.element.count != rhs.element.count
                        ? lhs.element.count > rhs.element.count
                        : lhs.offset < rhs.offset
                }
                .map(\.element)
            reactions.mine = wanted
            reactions.version += 1
        }
        reactions.isMineKnown = true
        return reactions
    }

    func uploadPhoto(
        jpegData: Data,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> CommentUploadedPhoto {
        guard let directory = Self.photosDirectory,
              let image = UIImage(data: jpegData),
              let cgImage = image.cgImage else {
            throw URLError(.cannotCreateFile)
        }

        let fileURL = directory.appendingPathComponent("\(UUID().uuidString).jpg")
        try jpegData.write(to: fileURL, options: .atomic)
        progress(1)

        let photoID = nextPhotoID
        nextPhotoID += 1
        let photo = CommentPhoto(
            source: .remote(id: photoID, fullURL: fileURL, previewURL: fileURL, placeholder: nil),
            pixelWidth: cgImage.width,
            pixelHeight: cgImage.height
        )
        uploadedPhotos[photoID] = photo
        return CommentUploadedPhoto(photoID: photoID, photo: photo)
    }

    private func seedSampleCommentsIfEmpty(reviewID: Int) {
        guard commentsByReviewID[reviewID] == nil else { return }

        let now = Date()
        let samples: [(name: String, text: String, offset: TimeInterval, reactions: [ReactionCount])] = [
            ("Аноним", "Полностью согласен с отзывом, у нас было так же.", -7_200, [
                ReactionCount(emoji: "👍", count: 4),
                ReactionCount(emoji: "🔥", count: 1)
            ]),
            ("Аноним", "И лабораторные принимает быстро, без очередей.", -7_100, []),
            ("Мария", "А мне показалось, что материала многовато на одну пару.", -3_600, [
                ReactionCount(emoji: "🤔", count: 2)
            ])
        ]

        commentsByReviewID[reviewID] = samples.map { sample in
            let stored = StoredComment(
                id: nextID,
                comment: ThreadComment(
                    serverID: nextID,
                    threadID: reviewID,
                    clientCommentID: nil,
                    authorUserID: "demo-\(sample.name)",
                    authorName: sample.name,
                    body: sample.text,
                    createdAt: now.addingTimeInterval(sample.offset),
                    isAnonymous: sample.name == "Аноним",
                    isDeleted: false,
                    isMine: false,
                    isPending: false,
                    reactions: ReactionSummary(
                        counts: sample.reactions,
                        mine: nil,
                        version: sample.reactions.isEmpty ? 0 : 1,
                        isMineKnown: true
                    )
                )
            )
            nextID += 1
            return stored
        }
        save()
    }

    private func seedSampleReviewReactionsIfNeeded(reviewIDs: [Int]) {
        let missing = reviewIDs.filter { reviewReactions[$0] == nil }
        guard !missing.isEmpty else { return }

        let samples: [[ReactionCount]] = [
            [ReactionCount(emoji: "👍", count: 7), ReactionCount(emoji: "🔥", count: 2)],
            [],
            [ReactionCount(emoji: "❤", count: 3)],
            [ReactionCount(emoji: "🤔", count: 2), ReactionCount(emoji: "👍", count: 1)],
            [
                ReactionCount(emoji: "👍", count: 24),
                ReactionCount(emoji: "🔥", count: 11),
                ReactionCount(emoji: "❤", count: 9),
                ReactionCount(emoji: "🎓", count: 6),
                ReactionCount(emoji: "🤡", count: 4),
                ReactionCount(emoji: "🤔", count: 3),
                ReactionCount(emoji: "🎓", count: 2),
                ReactionCount(emoji: "🙏", count: 1)
            ]
        ]
        for reviewID in missing {
            let counts = samples[abs(reviewID) % samples.count]
            reviewReactions[reviewID] = ReactionSummary(
                counts: counts,
                mine: nil,
                version: counts.isEmpty ? 0 : 1,
                isMineKnown: true
            )
        }
        saveReviewReactions()
    }

    private func liveCount(for reviewID: Int) -> Int {
        commentsByReviewID[reviewID]?.filter { !$0.comment.isDeleted }.count ?? 0
    }

    private struct StoredComment: Codable {
        let id: Int
        var comment: ThreadComment
    }

    private static var storeURL: URL? {
        guard let baseURL = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first else {
            return nil
        }
        let directory = baseURL.appendingPathComponent("review_comments", isDirectory: true)
        if !FileManager.default.fileExists(atPath: directory.path) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory.appendingPathComponent("demo_comments.json")
    }

    private static var photosDirectory: URL? {
        guard let storeURL else { return nil }
        let directory = storeURL.deletingLastPathComponent().appendingPathComponent("photos", isDirectory: true)
        if !FileManager.default.fileExists(atPath: directory.path) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory
    }

    private static func load() -> [Int: [StoredComment]] {
        guard let url = storeURL, let data = try? Data(contentsOf: url) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let flat = try? decoder.decode([StoredComment].self, from: data) else { return [:] }
        let relocated = flat.map { stored -> StoredComment in
            var stored = stored
            stored.comment.photo = stored.comment.photo.map(relocatedPhoto)
            return stored
        }
        return Dictionary(grouping: relocated, by: \.comment.threadID)
            .mapValues { $0.sorted { $0.id < $1.id } }
    }

    private static func relocatedPhoto(_ photo: CommentPhoto) -> CommentPhoto {
        guard case let .remote(id, fullURL, _, placeholder) = photo.source,
              fullURL.isFileURL,
              let directory = photosDirectory else {
            return photo
        }
        let current = directory.appendingPathComponent(fullURL.lastPathComponent)
        return CommentPhoto(
            source: .remote(id: id, fullURL: current, previewURL: current, placeholder: placeholder),
            pixelWidth: photo.pixelWidth,
            pixelHeight: photo.pixelHeight
        )
    }

    private static var reviewReactionsURL: URL? {
        storeURL?.deletingLastPathComponent().appendingPathComponent("demo_review_reactions.json")
    }

    private static func loadReviewReactions() -> [Int: ReactionSummary] {
        guard let url = reviewReactionsURL,
              let data = try? Data(contentsOf: url),
              let byKey = try? JSONDecoder().decode([String: ReactionSummary].self, from: data) else {
            return [:]
        }
        return Dictionary(uniqueKeysWithValues: byKey.compactMap { key, value in
            Int(key).map { ($0, value) }
        })
    }

    private func saveReviewReactions() {
        guard let url = Self.reviewReactionsURL else { return }
        let byKey = Dictionary(uniqueKeysWithValues: reviewReactions.map { (String($0.key), $0.value) })
        guard let data = try? JSONEncoder().encode(byKey) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func save() {
        guard let url = Self.storeURL else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let flat = commentsByReviewID.values.flatMap { $0 }
        guard let data = try? encoder.encode(flat) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
