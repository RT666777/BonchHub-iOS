import Foundation

nonisolated enum PreferenceValue: Codable, Equatable, Sendable {
    case null, bool(Bool), number(Double), string(String), array([PreferenceValue]), object([String: PreferenceValue])
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([PreferenceValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: PreferenceValue].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }
    var string: String? { if case .string(let v) = self { return v }; return nil }
    var array: [PreferenceValue] { if case .array(let v) = self { return v }; return [] }
}
nonisolated struct PreferenceEntry: Codable, Sendable {
    var value: PreferenceValue
    var version: Int
    var operationId: String
}
nonisolated struct PreferenceOperation: Codable, Sendable {
    var id = UUID().uuidString
    var key: String
    var baseVersion: Int
    var value: PreferenceValue
}
nonisolated struct PreferencesSnapshot: Codable, Sendable {
    var ownerId: String
    var entries: [String: PreferenceEntry]
}
nonisolated struct PreferencesPatch: Encodable, Sendable {
    var ownerId: String
    var operations: [PreferenceOperation]
}

nonisolated struct AccountPreferencesState: Codable {
    var entries: [String: PreferenceEntry] = [:]
    var pending: [String: PreferenceOperation] = [:]
    var superseded: [String: Set<String>]?
    var localProjection: [String: PreferenceValue]?
    var values: [String: PreferenceValue] {
        var result = entries.mapValues(\.value)
        for (key, op) in pending { result[key] = op.value }
        return result.filter { $0.value != .null }
    }
    mutating func capture(before: [String: PreferenceValue], after: [String: PreferenceValue]) {
        for key in Set(before.keys).union(after.keys) where before[key] != after[key] {
            if let previous = pending[key] {
                if superseded == nil { superseded = [:] }
                superseded?[key, default: []].insert(previous.id)
            }
            pending[key] = PreferenceOperation(key: key, baseVersion: entries[key]?.version ?? 0, value: after[key] ?? .null)
        }
    }
    mutating func receive(_ snapshot: PreferencesSnapshot, sent: [PreferenceOperation] = []) {
        entries = snapshot.entries
        for key in pending.keys {
            if let entry = entries[key], superseded?[key]?.contains(entry.operationId) == true {
                pending[key]?.baseVersion = entry.version
            }
        }
        for op in sent {
            if pending[op.key]?.id == op.id {
                if let entry = entries[op.key], superseded?[op.key]?.contains(entry.operationId) == true,
                   entry.version != op.baseVersion {
                    continue
                }
                pending.removeValue(forKey: op.key)
                superseded?.removeValue(forKey: op.key)
            } else if pending[op.key] != nil {
                pending[op.key]?.baseVersion = entries[op.key]?.version ?? 0
            }
        }
    }
}
