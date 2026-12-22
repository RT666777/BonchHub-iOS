import Foundation

nonisolated struct TeacherTagsSnapshotDTO: Decodable, Sendable {
    struct Limits: Decodable, Sendable {
        let maxAgree: Int
        let maxDisagree: Int
        let maxCustomTags: Int
    }

    struct Counts: Decodable, Sendable {
        let agreeCount: Int
        let disagreeCount: Int
    }

    struct Tag: Decodable, Sendable {
        let id: String
        let title: String
        let category: String
        let status: String
        let agreeCount: Int
        let disagreeCount: Int
        let myVote: String?
        let authoredByMe: Bool?
        let splitsByLessonKind: Bool?
        let byLessonKind: [String: Counts]?
        let myVotes: [String: String?]?
    }

    let limits: Limits
    let lessonKinds: [String]?
    let tags: [Tag]

    var snapshot: TeacherTagsSnapshot {
        TeacherTagsSnapshot(
            entries: tags.compactMap(Self.entry),
            limits: TeacherTagLimits(
                maxAgree: limits.maxAgree,
                maxDisagree: limits.maxDisagree,
                maxCustomTags: limits.maxCustomTags
            ),
            lessonKinds: Set((lessonKinds ?? []).compactMap(TeacherTagLessonKind.init(rawValue:)))
        )
    }

    private static func entry(_ tag: Tag) -> TeacherTagEntry? {
        guard let category = TeacherTagCategory(rawValue: tag.category) else { return nil }
        let splits = tag.splitsByLessonKind ?? false

        var countsByKind: [TeacherTagLessonKind: TeacherTagCounts] = [:]
        var vote = tag.myVote.flatMap(TeacherTagVote.init(rawValue:)).map(TeacherTagSplitVote.both)
        if splits {
            for (raw, counts) in tag.byLessonKind ?? [:] {
                guard let kind = TeacherTagLessonKind(rawValue: raw) else { continue }
                countsByKind[kind] = TeacherTagCounts(agree: counts.agreeCount, disagree: counts.disagreeCount)
            }
            if let halves = tag.myVotes {
                var split = TeacherTagSplitVote()
                for kind in TeacherTagLessonKind.allCases {
                    split[kind] = halves[kind.rawValue]?.flatMap(TeacherTagVote.init(rawValue:))
                }
                vote = split
            }
        }

        return TeacherTagEntry(
            tag: TeacherTag(
                id: tag.id,
                title: tag.title,
                category: category,
                visibility: tag.status == "pending" ? .pendingReview : .public,
                splitsByLessonKind: splits
            ),
            totals: TeacherTagCounts(agree: tag.agreeCount, disagree: tag.disagreeCount),
            countsByKind: countsByKind,
            vote: vote,
            isAuthoredByMe: tag.authoredByMe ?? false
        )
    }
}

nonisolated struct TeacherTagVotesBody: Encodable, Sendable, Equatable {
    let votes: [String: String]
    let votesByLessonKind: [String: [String: String]]
    let newCustomTitles: [String]

    init(_ update: TeacherTagVotesUpdate) {
        var votes: [String: String] = [:]
        var halves: [String: [String: String]] = [:]
        for (tagID, vote) in update.votes where !vote.isEmpty {
            if vote.isUndivided, let value = vote.lecture {
                votes[tagID] = value.rawValue
            } else {
                var byKind: [String: String] = [:]
                for kind in TeacherTagLessonKind.allCases {
                    if let value = vote[kind] { byKind[kind.rawValue] = value.rawValue }
                }
                halves[tagID] = byKind
            }
        }
        self.votes = votes
        votesByLessonKind = halves
        newCustomTitles = update.newCustomTitles
    }
}

nonisolated struct TeacherTagsRefusalDTO: Decodable, Sendable {
    struct Detail: Decodable, Sendable {
        let code: String
        let message: String
        let limit: Int?
        let problem: String?
        let title: String?
    }

    let detail: Detail

    static func decode(from body: String?) -> TeacherTagsRefusalDTO? {
        guard let data = body?.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(TeacherTagsRefusalDTO.self, from: data)
    }

    var error: TeacherTagsRepositoryError {
        switch detail.code {
        case "agree_limit":
            detail.limit.map { .limitReached(.agree($0)) } ?? .refused(detail.message)
        case "disagree_limit":
            detail.limit.map { .limitReached(.disagree($0)) } ?? .refused(detail.message)
        case "custom_tag_limit":
            detail.limit.map { .limitReached(.customTags($0)) } ?? .refused(detail.message)
        case "invalid_title":
            Self.titleProblem(detail.problem).map { .invalidTitle($0) } ?? .refused(detail.message)
        case "title_blocked":
            detail.title.map { .titleBlocked($0) } ?? .refused(detail.message)
        case "tag_not_found":
            .tagNotFound
        case "duplicate_title":
            .duplicateTitle
        case "invalid_category":
            .invalidCategory
        default:
            .refused(detail.message)
        }
    }

    private static func titleProblem(_ code: String?) -> TeacherTagTitle.Problem? {
        switch code {
        case "too_short": .tooShort
        case "too_long": .tooLong
        case "no_letters": .noLetters
        case "unsupported_characters": .unsupportedCharacters
        default: nil
        }
    }
}
