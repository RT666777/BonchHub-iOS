import Foundation

nonisolated enum WinterMood: Sendable {
    case scene
    case backdrop
    case quiet
    case chat
}

nonisolated struct SnowFrame {
    struct Look: Sendable {
        var mood: WinterMood = .backdrop
        var isDark = false
        var isLush = false
        var groundY: Double?
    }

    static let flakeStride = 12
    static let groundStride = 4
    static let groundDepth = 30.0

    var flakes: [Float] = []
    var ground: [Float] = []

    var flakeCount: Int { flakes.count / Self.flakeStride }
    var groundVertexCount: Int { ground.count / Self.groundStride }

    init(_ snow: SnowSimulation, look: Look) {
        flakes.reserveCapacity((snow.flakes.count + snow.dust.count) * Self.flakeStride)
        for flake in snow.flakes {
            let visibility = Self.visibility(of: flake, height: snow.height, look: look)
            guard visibility > 0.01 else { continue }
            append(flake, visibility: visibility, height: snow.height, look: look)
        }
        guard look.mood == .scene, let groundY = look.groundY else { return }
        for speck in snow.dust {
            let left = 1 - speck.age / speck.life
            let r = Float(speck.size / 2)
            flakes += [Float(speck.x), Float(speck.y), r, 0, 0, r,
                       Float(0.9 * min(1, left * 2)), 0.7, 0, 0, 0.5, Self.coolness(y: speck.y, height: snow.height, look: look)]
        }
        let step = snow.width / Double(snow.ground.count - 1)
        for (i, height) in snow.ground.enumerated() {
            let x = Float(Double(i) * step)
            let total = Float(height + Self.groundDepth)
            ground += [x, Float(groundY - height), 0, total]
            ground += [x, Float(groundY + Self.groundDepth), total, total]
        }
    }

    static func visibility(of flake: SnowSimulation.Flake, height: Double, look: Look) -> Double {
        let share: Double
        let bottom: Double
        switch look.mood {
        case .scene: (share, bottom) = (1, 0.5)
        case .backdrop: (share, bottom) = (0.8, 0.45)
        case .quiet: (share, bottom) = (0.5, 0.35)
        case .chat: (share, bottom) = (0.5, 0.7)
        }
        if look.isLush {
            return 1
        }
        guard flake.rank < share else { return 0 }
        if look.mood == .chat { return flake.z < 0.62 ? 0.6 * fade(flake.y / height, to: bottom) : 0 }
        if look.mood == .scene, let groundY = look.groundY {
            guard flake.y > groundY else { return 1 }
            guard flake.z < 0.62 else { return max(0, 1 - (flake.y - groundY) / 24) }
            return 0.75 * fade(flake.y / height, to: 0.6)
        }
        return fade(flake.y / height, to: bottom)
    }

    private static func fade(_ t: Double, to bottom: Double) -> Double {
        let c = min(max((t - 0.2) / 0.7, 0), 1)
        return 1 - (1 - bottom) * c * c * (3 - 2 * c)
    }

    static func coolness(y: Double, height: Double, look: Look) -> Float {
        guard !look.isDark else { return 0 }
        let sky: Double
        switch look.mood {
        case .chat: return 1
        case .scene: sky = (look.groundY ?? height * 0.25) - 10
        case .backdrop: sky = height * 0.22
        case .quiet: sky = height * 0.12
        }
        return Float(min(max((y - sky * 0.92) / max(sky * 0.3, 1), 0), 1))
    }

    private mutating func append(_ flake: SnowSimulation.Flake, visibility: Double, height: Double, look: Look) {
        let radius = flake.size / 2
        let facing = cos(flake.tumble)
        let squash = flake.kind == .crystal ? max(0.42, abs(facing)) : 0.8 + 0.2 * abs(facing)
        let c = cos(flake.spin), s = sin(flake.spin)
        let glint = flake.kind == .crystal ? pow(max(0, facing), 26) : 0
        flakes += [
            Float(flake.x), Float(flake.y),
            Float(c * radius), Float(s * radius),
            Float(-s * radius * squash), Float(c * radius * squash),
            Float(SnowTuning.alpha(flake.z) * visibility),
            Float(flake.kind == .crystal ? glint : SnowTuning.softness(flake.z)),
            flake.kind.rawValue, Float(flake.look.0), Float(flake.look.1),
            Self.coolness(y: flake.y, height: height, look: look),
        ]
    }
}
