import Foundation

nonisolated enum RussianPlural {
    static func form(_ count: Int, _ one: String, _ few: String, _ many: String) -> String {
        let magnitude = abs(count)

        if (11 ... 14).contains(magnitude % 100) { return many }

        switch magnitude % 10 {
        case 1: return one
        case 2 ... 4: return few
        default: return many
        }
    }

    static func counted(_ count: Int, _ one: String, _ few: String, _ many: String) -> String {
        "\(count) \(form(count, one, few, many))"
    }
}
