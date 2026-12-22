import Foundation

struct TeacherReviewContent: Equatable {
    var text: String
    var rating: Int
    var isAnonymous: Bool

    var normalized: TeacherReviewContent {
        TeacherReviewContent(
            text: text.trimmingCharacters(in: .whitespacesAndNewlines),
            rating: rating,
            isAnonymous: isAnonymous
        )
    }
}

struct OwnTeacherReview: Identifiable, Equatable {
    let id: Int
    let teacherID: Int
    let content: TeacherReviewContent
    let authorName: String
    let createdAt: Date
    let editedAt: Date?
    let photos: [PostPhoto]

    var listReview: TeacherReview {
        TeacherReview(
            id: id,
            authorName: authorName,
            rating: content.rating,
            date: createdAt,
            text: content.text,
            editedAt: editedAt,
            photos: photos
        )
    }
}

struct TeacherReviewLimits: Equatable {
    enum CreateBlockReason: Equatable {
        case recentlyDeleted
        case dailyLimit
    }

    struct CreateBlock: Equatable {
        let reason: CreateBlockReason
        let availableAt: Date
    }

    let editsPerDay: Int
    let editsLeft: Int
    let editAvailableAt: Date?
    let createBlock: CreateBlock?
    let recreateCooldownHours: Int

    func canEdit(at now: Date = Date()) -> Bool {
        if editsLeft > 0 { return true }
        guard let editAvailableAt else { return false }
        return editAvailableAt <= now
    }

    func activeCreateBlock(at now: Date = Date()) -> CreateBlock? {
        guard let createBlock, createBlock.availableAt > now else { return nil }
        return createBlock
    }

    static let unknown = TeacherReviewLimits(
        editsPerDay: 0,
        editsLeft: 1,
        editAvailableAt: nil,
        createBlock: nil,
        recreateCooldownHours: 24
    )
}

struct OwnTeacherReviewSnapshot: Equatable {
    let teacherID: Int
    let review: OwnTeacherReview?
    let limits: TeacherReviewLimits
}

enum TeacherReviewAuthoringError: LocalizedError, Equatable {
    case alreadyReviewed(reviewID: Int?)
    case editLimit(limit: Int?, availableAt: Date?)
    case createLimit(limit: Int?, availableAt: Date?)
    case recentlyDeleted(availableAt: Date?)
    case reviewNotFound
    case notAuthor
    case photoUnavailable
    case signInRequired
    case refused(String)
    case unavailable

    var errorDescription: String? {
        switch self {
        case .alreadyReviewed:
            return "Вы уже оставили отзыв об этом преподавателе. Его можно изменить или удалить."
        case let .editLimit(limit, availableAt):
            let head = limit.map { "Отзыв можно менять не больше \(RussianPlural.counted($0, "раза", "раз", "раз")) в сутки." }
                ?? "Лимит правок на сегодня исчерпан."
            return [head, availableAt.map { "Следующая правка — \(RetryMomentFormatter.phrase(until: $0))." }]
                .compactMap { $0 }
                .joined(separator: " ")
        case let .createLimit(limit, availableAt):
            let head = limit.map { "За сутки можно оставить не больше \(RussianPlural.counted($0, "отзыва", "отзывов", "отзывов"))." }
                ?? "Лимит новых отзывов на сегодня исчерпан."
            return [head, availableAt.map { "Следующий — \(RetryMomentFormatter.phrase(until: $0))." }]
                .compactMap { $0 }
                .joined(separator: " ")
        case let .recentlyDeleted(availableAt):
            let when = availableAt.map { RetryMomentFormatter.phrase(until: $0) } ?? "позже"
            return "Отзыв об этом преподавателе недавно удалён. Новый можно оставить \(when)."
        case .reviewNotFound:
            return "Отзыв уже удалён."
        case .notAuthor:
            return "Менять можно только свой отзыв."
        case .photoUnavailable:
            return "Одно из фото больше недоступно. Уберите его и добавьте заново."
        case .signInRequired:
            return "Войдите в профиль, чтобы оставлять отзывы."
        case let .refused(message):
            return message
        case .unavailable:
            return "Не удалось связаться с сервером. Проверьте подключение и попробуйте ещё раз."
        }
    }
}

