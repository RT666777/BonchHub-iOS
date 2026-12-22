import Foundation

nonisolated enum LessonTime {
    private static let separators = CharacterSet(charactersIn: "-–—")

    static func start(of raw: String) -> String {
        guard !raw.isEmpty else { return "" }

        return normalized(raw.components(separatedBy: separators).first?
            .trimmingCharacters(in: .whitespaces) ?? "")
    }

    static func end(of raw: String) -> String {
        guard !raw.isEmpty else { return "" }

        let parts = raw.components(separatedBy: separators)
        return parts.count > 1 ? normalized(parts[1].trimmingCharacters(in: .whitespaces)) : ""
    }

    static func moment(_ time: String, on day: Date) -> Date? {
        let parts = normalized(time).split(separator: ":")
        guard parts.count == 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1]) else { return nil }

        return Calendar.currentRu.date(bySettingHour: hour, minute: minute, second: 0, of: day)
    }

    private static func normalized(_ time: String) -> String {
        let parts = time.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return time }
        return "\(parts[0]):\(parts[1])"
    }

    static func displayRange(of raw: String) -> String {
        let start = start(of: raw)
        let end = end(of: raw)

        switch (start.isEmpty, end.isEmpty) {
        case (false, false): return "\(start) — \(end)"
        case (false, true): return start
        case (true, false): return end
        case (true, true): return ""
        }
    }
}
