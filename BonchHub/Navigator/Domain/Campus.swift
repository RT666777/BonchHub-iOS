import Foundation

nonisolated enum Campus: String, CaseIterable, Codable, Hashable, Sendable {
    case bolshevikov = "b22"
    case moika = "m61"

    var title: String {
        switch self {
        case .bolshevikov: return "Университет"
        case .moika: return "Колледж"
        }
    }

    var address: String {
        switch self {
        case .bolshevikov: return "пр. Большевиков, 22"
        case .moika: return "наб. реки Мойки, 61"
        }
    }

    var hasServerOverlay: Bool { self == .bolshevikov }

    var graphResource: String { "\(rawValue)_graph" }
    var placesResource: String { "\(rawValue)_places" }

    func planResource(for floor: Floor) -> String {
        "\(rawValue)_floor_\(floor.rawValue)_plan"
    }
}
