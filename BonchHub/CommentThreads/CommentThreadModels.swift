import Foundation

struct ThreadComment: Identifiable, Hashable, Codable {
    var serverID: Int?
    let threadID: Int
    let clientCommentID: String?
    let authorUserID: String?
    let authorName: String
    let body: String
    var createdAt: Date
    let isAnonymous: Bool
    var isDeleted: Bool
    var isMine: Bool
    var isPending: Bool
    var photo: CommentPhoto?
    var reactions: ReactionSummary

    init(
        serverID: Int?,
        threadID: Int,
        clientCommentID: String?,
        authorUserID: String?,
        authorName: String,
        body: String,
        createdAt: Date,
        isAnonymous: Bool,
        isDeleted: Bool,
        isMine: Bool,
        isPending: Bool,
        photo: CommentPhoto? = nil,
        reactions: ReactionSummary = .none
    ) {
        self.serverID = serverID
        self.threadID = threadID
        self.clientCommentID = clientCommentID
        self.authorUserID = authorUserID
        self.authorName = authorName
        self.body = body
        self.createdAt = createdAt
        self.isAnonymous = isAnonymous
        self.isDeleted = isDeleted
        self.isMine = isMine
        self.isPending = isPending
        self.photo = photo
        self.reactions = reactions
    }

    var id: String {
        if let clientCommentID {
            return "c:\(clientCommentID)"
        }
        return "s:\(serverID ?? 0)"
    }

    static func pending(
        threadID: Int,
        clientCommentID: String,
        authorUserID: String,
        body: String,
        isAnonymous: Bool,
        photo: CommentPhoto?
    ) -> ThreadComment {
        ThreadComment(
            serverID: nil,
            threadID: threadID,
            clientCommentID: clientCommentID,
            authorUserID: authorUserID,
            authorName: "Вы",
            body: body,
            createdAt: Date(),
            isAnonymous: isAnonymous,
            isDeleted: false,
            isMine: true,
            isPending: true,
            photo: photo
        )
    }

    private enum CodingKeys: String, CodingKey {
        case threadID = "reviewID"
        case serverID, clientCommentID, authorUserID, authorName, body, createdAt
        case isAnonymous, isDeleted, isMine, isPending, photo, reactions
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        serverID = try container.decodeIfPresent(Int.self, forKey: .serverID)
        threadID = try container.decode(Int.self, forKey: .threadID)
        clientCommentID = try container.decodeIfPresent(String.self, forKey: .clientCommentID)
        authorUserID = try container.decodeIfPresent(String.self, forKey: .authorUserID)
        authorName = try container.decode(String.self, forKey: .authorName)
        body = try container.decode(String.self, forKey: .body)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        isAnonymous = try container.decode(Bool.self, forKey: .isAnonymous)
        isDeleted = try container.decode(Bool.self, forKey: .isDeleted)
        isMine = try container.decode(Bool.self, forKey: .isMine)
        isPending = try container.decode(Bool.self, forKey: .isPending)
        photo = try container.decodeIfPresent(CommentPhoto.self, forKey: .photo)
        reactions = try container.decodeIfPresent(ReactionSummary.self, forKey: .reactions) ?? .none
    }
}

struct CommentPhoto: Hashable, Codable {
    enum Source: Hashable, Codable {
        case remote(id: Int, fullURL: URL, previewURL: URL, placeholder: Data?)
        case local(draftID: UUID, displayURL: URL)
    }

    let source: Source
    let pixelWidth: Int
    let pixelHeight: Int

    var displayURL: URL {
        switch source {
        case let .remote(_, _, previewURL, _):
            return previewURL
        case let .local(_, displayURL):
            return displayURL
        }
    }

    var fullURL: URL {
        switch source {
        case let .remote(_, fullURL, _, _):
            return fullURL
        case let .local(_, displayURL):
            return displayURL
        }
    }

    var placeholder: Data? {
        guard case let .remote(_, _, _, placeholder) = source else { return nil }
        return placeholder
    }

    var draftID: UUID? {
        guard case let .local(draftID, _) = source else { return nil }
        return draftID
    }
}

struct CommentUploadedPhoto: Hashable {
    let photoID: Int
    let photo: CommentPhoto
}

struct ReactionCount: Hashable, Codable {
    let emoji: String
    var count: Int
}

struct ReactionSummary: Hashable, Codable {
    var counts: [ReactionCount]
    var mine: String?
    var version: Int
    var isMineKnown: Bool

    static let none = ReactionSummary(counts: [], mine: nil, version: 0, isMineKnown: true)

    var isEmpty: Bool { counts.isEmpty }
}

struct ReviewSocialSummary: Hashable {
    let commentsCount: Int
    let reactions: ReactionSummary
}

enum CommentsCountPhrase {
    static func text(for count: Int) -> String {
        let remainderOfTen = count % 10
        let remainderOfHundred = count % 100
        let noun: String
        if remainderOfTen == 1, remainderOfHundred != 11 {
            noun = "комментарий"
        } else if (2...4).contains(remainderOfTen), !(12...14).contains(remainderOfHundred) {
            noun = "комментария"
        } else {
            noun = "комментариев"
        }
        return "\(count) \(noun)"
    }
}

struct CommentReactionUpdate: Hashable {
    let threadID: Int
    let commentID: Int
    let reactions: ReactionSummary
}

struct CommentThreadPage {
    let comments: [ThreadComment]
    let nextBeforeID: Int?
    let hasMore: Bool
}

struct CommentDeletion {
    let threadID: Int
    let commentID: Int
    let commentsCount: Int
}
