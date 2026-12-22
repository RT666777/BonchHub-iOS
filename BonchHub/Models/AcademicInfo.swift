import Foundation

nonisolated enum AcademicField: String, CaseIterable, Identifiable, Hashable, Sendable {
    case group
    case course
    case faculty

    var id: String { rawValue }

    var title: String {
        switch self {
        case .group: return "Группа"
        case .course: return "Курс"
        case .faculty: return "Факультет"
        }
    }
}

nonisolated struct AcademicEntry: Equatable, Identifiable, Sendable {
    let field: AcademicField
    let value: String

    var id: AcademicField { field }
}

nonisolated struct AcademicValues: Equatable, Sendable {
    private(set) var storage: [AcademicField: String]

    init(_ storage: [AcademicField: String] = [:]) {
        self.storage = storage.compactMapValues(Self.clean)
    }

    init(wire: [String: String]) {
        var storage: [AcademicField: String] = [:]
        for (key, value) in wire {
            guard let field = AcademicField(rawValue: key) else { continue }
            storage[field] = value
        }
        self.init(storage)
    }

    var wire: [String: String] {
        Dictionary(uniqueKeysWithValues: storage.map { ($0.key.rawValue, $0.value) })
    }

    subscript(field: AcademicField) -> String? {
        storage[field]
    }

    var isEmpty: Bool { storage.isEmpty }

    var entries: [AcademicEntry] {
        AcademicField.allCases.compactMap { field in
            storage[field].map { AcademicEntry(field: field, value: $0) }
        }
    }

    private static func clean(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

nonisolated extension AcademicValues: Codable {
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(wire: try container.decode([String: String].self))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(wire)
    }
}

nonisolated struct AcademicInfo: Equatable, Sendable {
    var values: AcademicValues
    var visibleFields: Set<AcademicField>
    var syncedAt: Date?

    var publicEntries: [AcademicEntry] {
        values.entries.filter { visibleFields.contains($0.field) }
    }

    func isVisible(_ field: AcademicField) -> Bool {
        visibleFields.contains(field) && values[field] != nil
    }
}

nonisolated struct AcademicInfoDTO: Codable, Sendable {
    let values: AcademicValues
    let visible: [String]
    let synced_at: String?

    init(values: AcademicValues, visible: [String], synced_at: String?) {
        self.values = values
        self.visible = visible
        self.synced_at = synced_at
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        values = try container.decodeIfPresent(AcademicValues.self, forKey: .values) ?? AcademicValues()
        visible = try container.decodeIfPresent([String].self, forKey: .visible) ?? []
        synced_at = try container.decodeIfPresent(String.self, forKey: .synced_at)
    }

    init(_ info: AcademicInfo) {
        self.init(
            values: info.values,
            visible: AcademicField.allCases.filter(info.visibleFields.contains).map(\.rawValue),
            synced_at: info.syncedAt.map { Self.dateFormatter.string(from: $0) }
        )
    }

    var info: AcademicInfo {
        AcademicInfo(
            values: values,
            visibleFields: Set(visible.compactMap(AcademicField.init(rawValue:))),
            syncedAt: synced_at.flatMap(Self.date(from:))
        )
    }

    private static let dateFormatter = ISO8601DateFormatter()

    private static let fractionalDateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static func date(from string: String) -> Date? {
        dateFormatter.date(from: string) ?? fractionalDateFormatter.date(from: string)
    }
}

nonisolated struct UpdateAcademicVisibilityRequest: Encodable {
    let visible: [String]

    init(_ fields: Set<AcademicField>) {
        visible = AcademicField.allCases.filter(fields.contains).map(\.rawValue)
    }
}
