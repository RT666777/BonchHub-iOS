import Foundation

nonisolated struct TeacherReview: Identifiable, Hashable, Codable {
    let id: Int
    let authorName: String
    let rating: Int
    let date: Date
    let text: String
    let title: String?
    let textCacheKey: String?
    let hasHiddenText: Bool
    let editedAt: Date?
    let photos: [PostPhoto]

    private enum CodingKeys: String, CodingKey {
        case id
        case authorName
        case rating
        case date
        case text
        case title
        case textCacheKey
        case hasHiddenText
        case editedAt
        case photos
    }
    
    init(
        id: Int,
        authorName: String,
        rating: Int,
        date: Date,
        text: String,
        title: String? = nil,
        textCacheKey: String? = nil,
        hasHiddenText: Bool = false,
        editedAt: Date? = nil,
        photos: [PostPhoto] = []
    ) {
        self.id = id
        self.authorName = authorName
        self.rating = min(max(rating, 0), 5)
        self.date = date
        self.text = text
        self.title = title
        self.textCacheKey = textCacheKey
        self.hasHiddenText = hasHiddenText
        self.editedAt = editedAt
        self.photos = photos
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        authorName = try container.decode(String.self, forKey: .authorName)
        rating = min(max(try container.decode(Int.self, forKey: .rating), 0), 5)
        date = try container.decode(Date.self, forKey: .date)
        text = try container.decode(String.self, forKey: .text)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        textCacheKey = try container.decodeIfPresent(String.self, forKey: .textCacheKey)
        hasHiddenText = try container.decodeIfPresent(Bool.self, forKey: .hasHiddenText) ?? false
        editedAt = try container.decodeIfPresent(Date.self, forKey: .editedAt)
        photos = try container.decodeIfPresent([PostPhoto].self, forKey: .photos) ?? []
    }

    func sanitizedPreview(
        teacherID: Int,
        previewLimit: Int = 280,
        saveFullText: (String, String) -> Void
    ) -> TeacherReview {
        let fullText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let cacheKey = TeacherReview.textCacheKey(teacherID: teacherID, reviewID: id)

        if textCacheKey == cacheKey {
            if !hasHiddenText {
                saveFullText(cacheKey, fullText.isEmpty ? text : fullText)
            }
            return self
        }

        let preview = TeacherReview.makePreview(from: fullText, limit: previewLimit)
        let shouldHideFullText = preview != fullText

        saveFullText(cacheKey, fullText.isEmpty ? text : fullText)

        return TeacherReview(
            id: id,
            authorName: authorName,
            rating: rating,
            date: date,
            text: preview,
            title: title,
            textCacheKey: cacheKey,
            hasHiddenText: shouldHideFullText,
            editedAt: editedAt,
            photos: photos
        )
    }

    static func textCacheKey(teacherID: Int, reviewID: Int) -> String {
        "teacher_\(teacherID)_review_\(reviewID)"
    }

    static func makePreview(from text: String, limit: Int = 280) -> String {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.count > limit else {
            return normalized.isEmpty ? text : normalized
        }

        let endIndex = normalized.index(normalized.startIndex, offsetBy: limit)
        let prefix = String(normalized[..<endIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
        return prefix + "..."
    }
}

nonisolated struct TeacherAISummary: Hashable, Codable, Sendable {
    let text: String
    let reviewsCount: Int
    let tagsCount: Int
    let generatedAt: Date?

    static let minimumReviews = 5
}

nonisolated struct TeacherProfile: Identifiable, Hashable, Codable {
    let id: Int
    let fullName: String
    let shortName: String?
    let avatarURL: String?
    let phone: String?
    let email: String?
    let description: String?
    let department: String?
    var rating: Double
    var reviewsCount: Int
    var reviews: [TeacherReview]
    var hasLoadedDetails: Bool
    var aiSummary: TeacherAISummary?
    
    init(
        id: Int,
        fullName: String,
        shortName: String? = nil,
        avatarURL: String? = nil,
        phone: String? = nil,
        email: String? = nil,
        description: String? = nil,
        department: String? = nil,
        rating: Double = 0,
        reviewsCount: Int = 0,
        reviews: [TeacherReview] = [],
        hasLoadedDetails: Bool = false,
        aiSummary: TeacherAISummary? = nil
    ) {
        self.id = id
        self.fullName = fullName
        self.shortName = shortName
        self.avatarURL = avatarURL
        self.phone = phone
        self.email = email
        self.description = description
        self.department = department
        self.rating = rating
        self.reviewsCount = reviewsCount
        self.reviews = reviews
        self.hasLoadedDetails = hasLoadedDetails
        self.aiSummary = aiSummary
    }
    
    var averageRating: Double {
        guard hasLoadedDetails else { return rating }
        guard !reviews.isEmpty else { return rating }
        let total = reviews.reduce(0) { $0 + $1.rating }
        return Double(total) / Double(reviews.count)
    }
    
    var averageRatingText: String {
        guard reviewCount > 0 else { return "0.0" }
        return averageRating.formatted(.number.precision(.fractionLength(1)))
    }
    
    var reviewCount: Int {
        hasLoadedDetails ? reviews.count : reviewsCount
    }

    var sortedReviewsByNewest: [TeacherReview] {
        reviews.sorted { lhs, rhs in
            if lhs.date != rhs.date {
                return lhs.date > rhs.date
            }

            return lhs.id > rhs.id
        }
    }

    var summarySnapshot: TeacherProfile {
        TeacherProfile(
            id: id,
            fullName: fullName,
            shortName: shortName,
            avatarURL: avatarURL,
            phone: phone,
            email: email,
            description: description,
            department: department,
            rating: rating,
            reviewsCount: max(reviewsCount, reviews.count),
            reviews: [],
            hasLoadedDetails: false
        )
    }
    
    func updatingSummary(from summary: TeacherProfile) -> TeacherProfile {
        TeacherProfile(
            id: id,
            fullName: summary.fullName,
            shortName: summary.shortName,
            avatarURL: summary.avatarURL,
            phone: phone ?? summary.phone,
            email: email ?? summary.email,
            description: description ?? summary.description,
            department: summary.department ?? department,
            rating: summary.rating,
            reviewsCount: summary.reviewsCount,
            reviews: sortedReviewsByNewest,
            hasLoadedDetails: hasLoadedDetails,
            aiSummary: aiSummary
        )
    }

    func applyingOwnReview(_ review: TeacherReview, previousRating: Int?) -> TeacherProfile {
        var updated = self

        if hasLoadedDetails {
            if let index = updated.reviews.firstIndex(where: { $0.id == review.id }) {
                updated.reviews[index] = review
            } else {
                updated.reviews.append(review)
            }
            updated.reviews = updated.sortedReviewsByNewest
            updated.reviewsCount = updated.reviews.count
            updated.rating = Self.average(of: updated.reviews)
            return updated
        }

        let count = max(reviewsCount, 0)
        let total = rating * Double(count)
        if let previousRating, count > 0 {
            updated.rating = (total - Double(previousRating) + Double(review.rating)) / Double(count)
        } else {
            updated.reviewsCount = count + 1
            updated.rating = (total + Double(review.rating)) / Double(count + 1)
        }
        return updated
    }

    func removingReview(id reviewID: TeacherReview.ID, rating removedRating: Int) -> TeacherProfile {
        var updated = self

        if hasLoadedDetails {
            updated.reviews.removeAll { $0.id == reviewID }
            updated.reviewsCount = updated.reviews.count
            updated.rating = Self.average(of: updated.reviews)
            return updated
        }

        let count = max(reviewsCount, 0)
        guard count > 1 else {
            updated.reviewsCount = 0
            updated.rating = 0
            return updated
        }
        updated.reviewsCount = count - 1
        updated.rating = (rating * Double(count) - Double(removedRating)) / Double(count - 1)
        return updated
    }

    private static func average(of reviews: [TeacherReview]) -> Double {
        guard !reviews.isEmpty else { return 0 }
        return Double(reviews.reduce(0) { $0 + $1.rating }) / Double(reviews.count)
    }

    func sanitizedReviews(
        previewLimit: Int = 280,
        saveFullText: (String, String) -> Void
    ) -> TeacherProfile {
        var sanitizedTeacher = self
        sanitizedTeacher.reviews = reviews.map { review in
            review.sanitizedPreview(
                teacherID: id,
                previewLimit: previewLimit,
                saveFullText: saveFullText
            )
        }
        return sanitizedTeacher
    }
}

nonisolated struct GroupTeacherLink: Codable, Hashable {
    let teacherID: Int
    let subjects: [String]
    let lessonCount: Int
}
