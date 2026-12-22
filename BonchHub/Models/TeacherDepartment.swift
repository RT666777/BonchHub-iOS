import Foundation

nonisolated struct TeacherDepartment: Hashable, Identifiable, Sendable {
    let id: String
    let title: String
    let abbreviation: String?

    init?(_ rawValue: String?) {
        guard let rawValue else { return nil }
        let normalized = rawValue
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        guard !normalized.isEmpty else { return nil }

        id = normalized
        let (title, abbreviation) = Self.splitAbbreviation(normalized)
        self.title = Self.normalizedCase(title)
        self.abbreviation = abbreviation
    }

    var shortTitle: String { abbreviation ?? title }

    enum Kind: Int, CaseIterable, Sendable {
        case department
        case baseDepartment
        case other
    }

    var kind: Kind {
        if title.hasPrefix("Кафедра") { return .department }
        if title.hasPrefix("Базовая кафедра") { return .baseDepartment }
        return .other
    }

    func matches(_ query: String) -> Bool {
        title.localizedCaseInsensitiveContains(query)
            || (abbreviation?.localizedCaseInsensitiveContains(query) ?? false)
    }

    private static func splitAbbreviation(_ name: String) -> (String, String?) {
        guard name.hasSuffix(")"),
              let open = name.lastIndex(of: "(") else {
            return (name, nil)
        }
        let inner = name[name.index(after: open)..<name.index(before: name.endIndex)]
            .trimmingCharacters(in: .whitespaces)
        let title = name[..<open].trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty,
              !inner.isEmpty,
              inner.count <= 16,
              inner.contains(where: \.isUppercase) else {
            return (name, nil)
        }
        return (title, inner)
    }

    private static func normalizedCase(_ title: String) -> String {
        let prefix = "Кафедра "
        guard title.hasPrefix(prefix) else { return title }
        let rest = title.dropFirst(prefix.count)
        guard let first = rest.first, first.isUppercase else { return title }
        let second = rest.dropFirst().first
        guard second?.isLowercase == true else { return title }
        return prefix + first.lowercased() + rest.dropFirst()
    }
}

struct TeacherDepartmentCatalog {
    struct Entry: Identifiable {
        let department: TeacherDepartment
        let teacherCount: Int

        var id: TeacherDepartment.ID { department.id }
    }

    struct Section: Identifiable {
        let kind: TeacherDepartment.Kind
        let entries: [Entry]

        var id: TeacherDepartment.Kind { kind }
    }

    let entries: [Entry]
    let knownCount: Int
    let totalCount: Int

    init(teachers: [TeacherProfile]) {
        var counts: [TeacherDepartment.ID: (TeacherDepartment, Int)] = [:]
        var known = 0
        for teacher in teachers {
            guard let department = TeacherDepartment(teacher.department) else { continue }
            known += 1
            counts[department.id, default: (department, 0)].1 += 1
        }

        entries = counts.values
            .map { Entry(department: $0.0, teacherCount: $0.1) }
            .sorted { $0.department.title.localizedStandardCompare($1.department.title) == .orderedAscending }
        knownCount = known
        totalCount = teachers.count
    }

    var isEmpty: Bool { entries.isEmpty }

    func sections(matching query: String) -> [Section] {
        let matching = query.isEmpty ? entries : entries.filter { $0.department.matches(query) }
        return TeacherDepartment.Kind.allCases.compactMap { kind in
            let entries = matching.filter { $0.department.kind == kind }
            return entries.isEmpty ? nil : Section(kind: kind, entries: entries)
        }
    }

    func entry(for id: TeacherDepartment.ID) -> Entry? {
        entries.first { $0.id == id }
    }
}

extension TeacherProfile {
    var departmentID: TeacherDepartment.ID? {
        TeacherDepartment(department)?.id
    }
}
