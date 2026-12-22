import Foundation

struct AttestationRequest: Encodable {
    let user_id: String
    let semestr: String?
}

struct AttestationResponse: Codable {
    let terms: [AttestationTerm]
    let attestations: [AttestationSection]
    let updated_at: String?
    let is_cached: Bool?
}

struct AttestationTerm: Codable, Identifiable, Hashable {
    var id: String { value }
    let value: String
    let label: String
    let is_selected: Bool
}

struct AttestationSection: Codable, Identifiable, Hashable {
    let title: String
    let entries: [AttestationEntry]

    var id: String { title }
}

struct AttestationEntry: Codable, Identifiable, Hashable {
    let index: String
    let discipline: String
    let grade: String
    let reason: String
    let teacher: String

    var id: String {
        "\(index)_\(discipline)_\(grade)"
    }
}
