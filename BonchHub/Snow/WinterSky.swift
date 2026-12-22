import Foundation

nonisolated enum WinterSky: CaseIterable {
    case night, dawn, day, dusk

    struct RGB: Equatable {
        var r, g, b: Double
        init(_ r: Double, _ g: Double, _ b: Double) { (self.r, self.g, self.b) = (r, g, b) }
    }

    static func at(hour: Int) -> WinterSky {
        switch hour {
        case 8..<11: .dawn
        case 11..<15: .day
        case 15..<19: .dusk
        default: .night
        }
    }

    static func now(_ calendar: Calendar = .current) -> WinterSky {
        at(hour: calendar.component(.hour, from: Date()))
    }

    func colors(isDark: Bool) -> (top: RGB, horizon: RGB) {
        switch (self, isDark) {
        case (.night, false): (RGB(0.68, 0.74, 0.92), RGB(0.84, 0.86, 0.96))
        case (.dawn, false): (RGB(0.66, 0.79, 0.95), RGB(0.95, 0.88, 0.90))
        case (.day, false): (RGB(0.66, 0.81, 0.95), RGB(0.85, 0.92, 0.98))
        case (.dusk, false): (RGB(0.72, 0.74, 0.93), RGB(0.95, 0.87, 0.92))
        case (.night, true): (RGB(0.035, 0.06, 0.15), RGB(0.10, 0.15, 0.29))
        case (.dawn, true): (RGB(0.06, 0.11, 0.23), RGB(0.26, 0.21, 0.32))
        case (.day, true): (RGB(0.08, 0.14, 0.24), RGB(0.18, 0.27, 0.38))
        case (.dusk, true): (RGB(0.07, 0.07, 0.19), RGB(0.27, 0.17, 0.33))
        }
    }
}
