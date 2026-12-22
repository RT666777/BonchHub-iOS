import Foundation

struct AuthSessionResponse: Codable {
    let access_token: String
    let token_type: String
    let user_id: String
    let refresh_token: String?
    let expires_in: Int?

    init(
        access_token: String,
        token_type: String,
        user_id: String,
        refresh_token: String? = nil,
        expires_in: Int? = nil
    ) {
        self.access_token = access_token
        self.token_type = token_type
        self.user_id = user_id
        self.refresh_token = refresh_token
        self.expires_in = expires_in
    }
}

struct RefreshTokenRequest: Encodable {
    let refresh_token: String
}

struct LogoutRequest: Encodable {
    let refresh_token: String?
    let device_token: String?
}

struct LogoutResponse: Decodable {
    let status: String
    let scope: String?
}

struct AuthSessionSummary: Decodable, Identifiable {
    let sessionId: Int
    let deviceLabel: String?
    let createdIp: String?
    let createdAt: String?
    let lastUsedAt: String?
    let expiresAt: String?

    var id: Int { sessionId }
}

struct LinkLKSutRequest: Encodable {
    let user_id: String
    let login: String
    let password: String
}

struct LinkLKSutResponse: Decodable {
    let message: String
}

struct UnlinkLKSutRequest: Encodable {
    let user_id: String
}

struct LKMidenResponse: Decodable {
    let miden: String
}

struct GetLKMidenRequest: Encodable {
    let user_id: String
}

struct AutomarkResponse: Decodable {
    let automark: Int
    let subjects: [AutomarkSubjectSelection]?
}

struct UpdateAutomarkRequest: Encodable {
    let user_id: String
    let automark: Bool
}

struct UpdateAutomarkSubjectsRequest: Encodable {
    let user_id: String
    let subjects: [AutomarkSubjectSelection]
}

struct AutomarkSkip: Codable, Hashable {
    let lesson_date: String
    let lesson_start: String
    let subject: String?

    var key: String { "\(lesson_date)|\(lesson_start)" }
}

struct SetAutomarkSkipRequest: Encodable {
    let user_id: String
    let lesson_date: String
    let lesson_start: String
    let subject: String?
    let skip: Bool
}

struct GetAutomarkSkipsResponse: Decodable {
    let skips: [AutomarkSkip]
}

struct AttendanceSubjectsResponse: Decodable {
    struct Subject: Decodable {
        let name: String
        let types: [String]?
    }

    let subjects: [Subject]
}

struct GetAutomarkSubjectsResponse: Decodable {
    let subjects: [AutomarkSubjectSelection]
}

struct AutomarkSubjectSelection: Codable, Hashable, Identifiable {
    let subject: String
    let type: String?

    private enum CodingKeys: String, CodingKey {
        case subject
        case type
    }

    var id: String {
        if let type {
            return "\(subject)|\(type)"
        }
        return subject
    }

    init(subject: String, type: String? = nil) {
        self.subject = subject
        self.type = type
    }

    init(from decoder: Decoder) throws {
        if let container = try? decoder.singleValueContainer(),
           let subject = try? container.decode(String.self) {
            self.subject = subject
            self.type = nil
            return
        }

        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.subject = try container.decode(String.self, forKey: .subject)
        self.type = try container.decodeIfPresent(String.self, forKey: .type)
    }

    func encode(to encoder: Encoder) throws {
        guard let type else {
            var container = encoder.singleValueContainer()
            try container.encode(subject)
            return
        }

        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(subject, forKey: .subject)
        try container.encode(type, forKey: .type)
    }
}

struct CourseResponse: Decodable {
    let course: Int?
}

struct SemesterInfoResponse: Decodable {
    let course: Int?
    let semester: Int?
}

struct SubjectsResponse: Decodable {
    let subjects: [String]
}
