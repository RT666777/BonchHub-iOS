import Foundation

nonisolated struct RouteOptions: Hashable, Codable, Sendable {
    enum Mode: String, Codable, CaseIterable, Sendable {
        case optimal
        case stairs
        case elevator

        var title: String {
            switch self {
            case .optimal: return "Оптимальный"
            case .stairs: return "Лестницы"
            case .elevator: return "Лифт"
            }
        }

        var summary: String {
            switch self {
            case .optimal: return "И лестницы, и лифты"
            case .stairs: return "Без ожидания лифта"
            case .elevator: return "Без ступенек"
            }
        }

        var symbolName: String {
            switch self {
            case .optimal: return "figure.walk"
            case .stairs: return "figure.stairs"
            case .elevator: return "arrow.up.arrow.down"
            }
        }

        var accessibilityDescription: String {
            switch self {
            case .optimal: return "Самый быстрый путь: и лестницы, и лифты"
            case .stairs: return "Только лестницы, без лифтов"
            case .elevator: return "Только лифты — маршрут без лестниц"
            }
        }
    }

    var mode: Mode = .optimal
    var avoidsOutdoor = false

    func allows(_ kind: MapEdgeKind) -> Bool {
        switch kind {
        case .walk:
            return true
        case .outdoor:
            return !avoidsOutdoor
        case .stairs:
            return mode != .elevator
        case .elevator, .boarding:
            return mode != .stairs
        }
    }
}
