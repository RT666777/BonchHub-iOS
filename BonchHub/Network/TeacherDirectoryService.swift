import Foundation

final class TeacherDirectoryService {
    static let shared = TeacherDirectoryService()
    
    private let client = APIClient.shared
    
    private init() {}
    
    func fetchTeachers() async throws -> [TeacherProfile] {
        let response: [TeacherResponse] = try await client.performRequest(
            endpoint: "get_teachers",
            method: "GET",
            body: nil as EmptyBody?
        )
        
        return response
            .map {
                $0.toTeacherProfile(isDetailed: false)
                    .sanitizedReviews { key, fullText in
                        TeacherReviewTextCache.saveText(fullText, forKey: key)
                    }
            }
            .sorted { lhs, rhs in
                lhs.fullName.localizedStandardCompare(rhs.fullName) == .orderedAscending
            }
    }
    
    func fetchTeacherDetails(id: Int) async throws -> TeacherProfile {
        let request = TeacherDetailsRequest(teacher_id: id)
        let response: TeacherResponse = try await client.performRequest(
            endpoint: "get_teacher_details",
            body: request
        )
        return response
            .toTeacherProfile(isDetailed: true)
            .sanitizedReviews { key, fullText in
                TeacherReviewTextCache.saveText(fullText, forKey: key)
            }
    }

    func fetchGroupTeachers(groupID: Int) async throws -> [GroupTeacherLink] {
        let response: GroupTeachersResponse = try await client.performRequest(
            endpoint: "get_group_teachers",
            body: GroupTeachersRequest(group: groupID)
        )

        return response.teachers.map {
            GroupTeacherLink(
                teacherID: $0.teacher_id,
                subjects: $0.subjects,
                lessonCount: $0.lessons_count
            )
        }
    }

    func fetchTeachersDay(_ day: Date) async throws -> TeachersDayResponse {
        try await client.performRequest(
            endpoint: "get_teachers_day",
            method: "GET",
            body: nil as EmptyBody?,
            queryItems: [
                URLQueryItem(name: "date", value: Formatters.makeServerDateFormatter().string(from: day))
            ],
            timeoutInterval: 20
        )
    }

    func fetchTeacherSchedule(id: Int, startDate: Date = Date()) async throws -> [TeacherScheduleDayResponse] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Europe/Moscow")
        formatter.dateFormat = "yyyy-MM-dd"

        let request = TeacherScheduleRequest(
            teacher_id: id,
            date: formatter.string(from: startDate)
        )

        return try await client.performRequest(
            endpoint: "get_teacher_schedule",
            body: request
        )
    }
}

enum TeacherReviewDateParser {
    private static let formatters: [DateFormatter] = {
        let formats = [
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm:ss.SSSSSS",
            "yyyy-MM-dd"
        ]
        
        return formats.map { format in
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone.current
            formatter.dateFormat = format
            return formatter
        }
    }()
    
    static func parse(_ rawValue: String?) -> Date {
        guard let rawValue else { return Date() }
        
        for formatter in formatters {
            if let date = formatter.date(from: rawValue) {
                return date
            }
        }
        
        return ISO8601DateFormatter().date(from: rawValue) ?? Date()
    }
}

private extension TeacherResponse {
    func toTeacherProfile(isDetailed: Bool) -> TeacherProfile {
        let mappedReviews = reviews
            .map { $0.toTeacherReview() }
            .sorted { lhs, rhs in
                if lhs.date != rhs.date {
                    return lhs.date > rhs.date
                }

                return lhs.id > rhs.id
            }
        let resolvedRating: Double
        
        if let rating {
            resolvedRating = rating
        } else if !mappedReviews.isEmpty {
            resolvedRating = Double(mappedReviews.reduce(0) { $0 + $1.rating }) / Double(mappedReviews.count)
        } else {
            resolvedRating = 0
        }
        
        return TeacherProfile(
            id: id,
            fullName: full_name,
            shortName: short_name,
            avatarURL: photo ?? photos.first,
            phone: phone?.nilIfBlank,
            email: email?.nilIfBlank,
            description: description?.nilIfBlank,
            department: department?.nilIfBlank,
            rating: resolvedRating,
            reviewsCount: max(reviews_count, mappedReviews.count),
            reviews: mappedReviews,
            hasLoadedDetails: isDetailed,
            aiSummary: ai_summary.flatMap { summary in
                let text = summary.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return nil }
                return TeacherAISummary(
                    text: text,
                    reviewsCount: summary.reviews_count,
                    tagsCount: summary.tags_count,
                    generatedAt: summary.generated_at.flatMap { ISO8601DateFormatter().date(from: $0) }
                )
            }
        )
    }
}

private extension TeacherReviewResponse {
    func toTeacherReview() -> TeacherReview {
        let resolvedAuthor = author?.nilIfBlank
            ?? email?.nilIfBlank
            ?? (is_anonymous == true ? "Анонимно" : "Студент")

        return TeacherReview(
            id: id,
            authorName: resolvedAuthor,
            rating: stars ?? 0,
            date: TeacherReviewDateParser.parse(review_date),
            text: review_text?.nilIfBlank ?? "Текст отзыва не указан.",
            title: nil,
            editedAt: edited_at.map { TeacherReviewDateParser.parse($0) },
            photos: photos?.compactMap(\.photo) ?? []
        )
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
