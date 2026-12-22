import Foundation

nonisolated struct ScheduleRoomLocator {
    enum Failure: Hashable, Error {
        case otherCampus(String)
        case notMapped(String)
        case ambiguousWing(String)
        case empty
    }

    private static let campusMarkers = ["б22", "большевик"]

    private let byNumberAndWing: [String: MapNode]

    private let byNumber: [String: [MapNode]]

    init(map: BuildingMap) {
        var byNumberAndWing: [String: MapNode] = [:]
        var byNumber: [String: [MapNode]] = [:]

        for node in map.nodes {
            guard case .room(let wing?, let number) = node.kind else { continue }
            byNumberAndWing[MapSearchIndex.normalize("\(number)/\(wing)")] = node
            byNumber[MapSearchIndex.normalize(number), default: []].append(node)
        }

        self.byNumberAndWing = byNumberAndWing
        self.byNumber = byNumber
    }

    func locate(scheduleRoom raw: String) -> Result<MapNode, Failure> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.empty) }

        let lowered = trimmed.lowercased()
        let mentionsAddress = lowered.contains("пр.") || lowered.contains("наб.")
            || lowered.contains("ул.")
        let mentionsCampus = Self.campusMarkers.contains { lowered.contains($0) }

        if mentionsAddress, !mentionsCampus {
            return .failure(.otherCampus(trimmed))
        }

        let parts = trimmed
            .components(separatedBy: CharacterSet(charactersIn: ";,"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        let sharedWing = parts.lazy.compactMap(Self.trailingWing).first

        var sawAmbiguousNumber = false
        for part in parts {
            guard let number = Self.roomNumber(in: part) else { continue }

            if let node = byNumberAndWing[number] { return .success(node) }

            if let sharedWing,
               let node = byNumberAndWing[MapSearchIndex.normalize("\(number)/\(sharedWing)")] {
                return .success(node)
            }

            switch byNumber[number] {
            case .some(let nodes) where nodes.count == 1:
                return .success(nodes[0])
            case .some:
                sawAmbiguousNumber = true
            case .none:
                break
            }
        }

        return .failure(sawAmbiguousNumber ? .ambiguousWing(trimmed) : .notMapped(trimmed))
    }

    private static func roomNumber(in part: String) -> String? {
        let token = part
            .components(separatedBy: .whitespaces)
            .first { $0.rangeOfCharacter(from: .decimalDigits) != nil } ?? part
        let number = MapSearchIndex.normalize(token)
        return number.isEmpty ? nil : number
    }

    private static func trailingWing(in part: String) -> String? {
        guard let slash = part.lastIndex(of: "/") else { return nil }
        let tail = part[part.index(after: slash)...].trimmingCharacters(in: .whitespaces)
        guard !tail.isEmpty, tail.allSatisfy(\.isNumber) else { return nil }
        return tail
    }

    static func message(for failure: Failure) -> String {
        switch failure {
        case .empty:
            return "Для этой пары не указана аудитория."
        case .otherCampus(let room):
            return "Пара идёт по другому адресу (\(room)). Из расписания на карте открываются только аудитории на пр. Большевиков, 22."
        case .notMapped(let room):
            return "Аудитории «\(room)» нет на схеме корпуса."
        case .ambiguousWing(let room):
            return "В записи «\(room)» не указан корпус, а такой номер есть в обоих."
        }
    }
}
