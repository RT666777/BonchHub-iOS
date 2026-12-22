import Foundation

nonisolated struct TeacherLesson: Identifiable, Codable, Equatable, Hashable, Sendable {

    struct StudentGroup: Codable, Equatable, Hashable, Sendable, Identifiable {
        let id: Int
        let name: String
        let room: String

        var displayName: String {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Группа \(id)" : trimmed
        }
    }

    let date: Date
    let number: String
    let time: String
    let subject: String
    let type: LessonType
    let groups: [StudentGroup]

    var id: String {
        let dateInt = Int(date.timeIntervalSince1970)
        let slot = startTime.isEmpty ? number : startTime
        return "\(dateInt)-\(slot)-\(subject)-\(type.rawValue)"
    }

    var startTime: String { LessonTime.start(of: time) }
    var endTime: String { LessonTime.end(of: time) }
    var timeRangeText: String { LessonTime.displayRange(of: time) }
    var fullStartDate: Date? { LessonTime.moment(startTime, on: date) }
    var fullEndDate: Date? { LessonTime.moment(endTime, on: date) }

    var rooms: [String] {
        var seen = Set<String>()
        return groups.compactMap { group in
            let room = group.room.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !room.isEmpty, seen.insert(room).inserted else { return nil }
            return room
        }
    }

    var hasSplitRooms: Bool { rooms.count > 1 }

    var roomsText: String { rooms.joined(separator: "; ") }

    var groupsText: String {
        groups.map(\.displayName).joined(separator: ", ")
    }

    var groupsCountText: String {
        RussianPlural.counted(groups.count, "группа", "группы", "групп")
    }
}

extension LessonType {
    nonisolated func sessionCountText(_ count: Int) -> String? {
        let forms: (String, String, String)
        switch self {
        case .credit: forms = ("зачёт", "зачёта", "зачётов")
        case .exam: forms = ("экзамен", "экзамена", "экзаменов")
        case .consultation: forms = ("консультация", "консультации", "консультаций")
        case .lecture, .practice, .lab, .unknown: return nil
        }
        if count == 1 { return forms.0 }
        return RussianPlural.counted(count, forms.0, forms.1, forms.2)
    }
}
