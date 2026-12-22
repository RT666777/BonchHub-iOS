import Foundation

nonisolated struct SnowSimulation {
    enum Kind: Float { case flake = 0, crystal = 1 }

    struct Flake {
        var x, y: Double
        var vx = 0.0, vy = 0.0
        let z: Double
        let kind: Kind
        let size: Double
        let fall: Double
        let rank: Double
        let look: (Double, Double)
        var phase: Double
        let swayRate: Double
        let swayAmount: Double
        var spin: Double
        let spinRate: Double
        var tumble: Double
        let tumbleRate: Double
    }

    struct Dust {
        var x, y, vx, vy: Double
        var age = 0.0
        let life: Double
        let size: Double
    }

    struct Gust {
        let start: Double
        let strength: Double
        static let frontSpeed = 950.0
        static let rise = 0.22
        static let decay = 1.5

        func speed(atX x: Double, width: Double, time: Double) -> Double {
            let travelled = strength > 0 ? x : width - x
            let age = time - start - max(0, travelled) / Self.frontSpeed
            guard age > 0 else { return 0 }
            let t = min(age / Self.rise, 1)
            return strength * t * t * (3 - 2 * t) * exp(-age / Self.decay)
        }
    }

    private(set) var width: Double
    private(set) var height: Double
    private(set) var time = 0.0
    private(set) var flakes: [Flake] = []
    private(set) var dust: [Dust] = []
    private(set) var gusts: [Gust] = []
    private(set) var ground: [Double]
    var groundY: Double?

    private var random: SnowRandom
    private var nextGust: Double

    static let dustLimit = 90

    init(width: Double, height: Double, seed: UInt64) {
        self.width = width
        self.height = height
        random = SnowRandom(state: seed)
        nextGust = 7
        ground = (0..<SnowTuning.groundColumns).map(Self.restingHeight)
        populate()
    }

    mutating func resize(width: Double, height: Double) {
        guard width > 0, height > 0, width != self.width || height != self.height else { return }
        self.width = width
        self.height = height
        populate()
    }

    mutating func addGust(strength: Double) {
        gusts.append(Gust(start: time, strength: strength))
        if gusts.count > 4 { gusts.removeFirst() }
    }

    mutating func puff(x: Double, y: Double, spread: Double, count: Int) {
        for _ in 0..<count {
            let side = random.next(-1, 1)
            addDust(x: x + side * spread / 2, y: y + random.next(-3, 3),
                    vx: side * random.next(8, 34), vy: random.next(-26, 6))
        }
    }

    mutating func shakeGround() {
        guard let groundY else { return }
        let step = width / Double(ground.count - 1)
        for i in ground.indices {
            let rest = Self.restingHeight(i) * 0.6
            let loose = ground[i] - rest
            guard loose > 0.4 else { continue }
            ground[i] = rest
            if random.next(0, 1) < min(1, loose / 5) {
                addDust(x: Double(i) * step, y: groundY + 2,
                        vx: random.next(-14, 14), vy: random.next(6, 40))
            }
        }
    }

    private mutating func addDust(x: Double, y: Double, vx: Double, vy: Double) {
        guard dust.count < Self.dustLimit else { return }
        dust.append(Dust(x: x, y: y, vx: vx, vy: vy, life: random.next(0.7, 1.7), size: random.next(1.4, 3.8)))
    }

    mutating func step(_ dt: Double) {
        guard dt > 0 else { return }
        time += dt
        if time >= nextGust {
            nextGust = time + random.next(13, 28)
            addGust(strength: random.next(45, 105) * (random.next(0, 1) < 0.5 ? -1 : 1))
        }
        gusts.removeAll { time - $0.start > 9 + width / Gust.frontSpeed }

        for i in flakes.indices {
            var f = flakes[i]
            let before = f.y
            let wind = wind(x: f.x, y: f.y)
            let share = SnowTuning.windShare(f.z)
            f.phase += f.swayRate * dt
            let targetX = wind.x * share + sin(f.phase) * f.swayAmount + sin(f.phase * 2.31 + 1) * f.swayAmount * 0.4
            let targetY = f.fall * (1 + 0.14 * cos(f.phase * 2)) + wind.y * share
            let follow = 1 - exp(-dt / SnowTuning.inertia(f.z))
            f.vx += (targetX - f.vx) * follow
            f.vy += (targetY - f.vy) * follow
            f.x += f.vx * dt
            f.y += f.vy * dt
            let stir = 1 + abs(f.vx) / 70
            f.spin += f.spinRate * stir * dt
            f.tumble += f.tumbleRate * stir * dt

            let margin = f.size
            if f.x < -margin { f.x += width + 2 * margin }
            if f.x > width + margin { f.x -= width + 2 * margin }
            if let groundY, Self.lands(f), before < groundY, f.y >= groundY - groundHeight(at: f.x) {
                settle(x: f.x, amount: 0.9 + f.size * 0.16)
                f.y = -margin
                f.x = random.next(0, width)
            } else if f.y > height + margin {
                f.y = -margin
                f.x = random.next(0, width)
            }
            flakes[i] = f
        }
        stepDust(dt)
        stepGround(dt)
    }

    static func lands(_ flake: Flake) -> Bool { flake.z > 0.3 && flake.z < 0.85 }

    func wind(x: Double, y: Double) -> (x: Double, y: Double) {
        var u = 9 * sin(time * 0.11 + 0.7) + 5 * sin(time * 0.27 + 2)
        let a = x * 0.011 + time * 0.21, b = y * 0.008 - time * 0.16
        let c = x * 0.023 - time * 0.33, d = y * 0.019 + time * 0.24
        u += 9 * sin(a) * cos(b) + 5 * sin(c) * cos(d)
        var v = -6 * cos(a) * sin(b) - 3 * cos(c) * sin(d)
        for gust in gusts {
            let speed = gust.speed(atX: x, width: width, time: time)
            u += speed
            v += abs(speed) * 0.16 * sin(x * 0.02 + time * 2.2)
        }
        return (u, v)
    }

    private mutating func stepDust(_ dt: Double) {
        for i in dust.indices {
            let air = wind(x: dust[i].x, y: dust[i].y)
            let follow = 1 - exp(-dt / 0.45)
            dust[i].vx += (air.x - dust[i].vx) * follow
            dust[i].vy += (42 - dust[i].vy) * follow
            dust[i].x += dust[i].vx * dt
            dust[i].y += dust[i].vy * dt
            dust[i].age += dt
        }
        dust.removeAll { $0.age >= $0.life }
    }

    static func restingHeight(_ column: Int) -> Double {
        let t = Double(column) / Double(SnowTuning.groundColumns - 1)
        return SnowTuning.groundBase + 2.3 * sin(t * 6.4 + 0.6) + 1.2 * sin(t * 14.3 + 2)
    }

    func groundHeight(at x: Double) -> Double {
        let position = min(max(x / width, 0), 1) * Double(ground.count - 1)
        let i = min(Int(position), ground.count - 2)
        let t = position - Double(i)
        return ground[i] * (1 - t) + ground[i + 1] * t
    }

    private mutating func settle(x: Double, amount: Double) {
        let center = min(max(x / width, 0), 1) * Double(ground.count - 1)
        for i in max(0, Int(center) - 3)...min(ground.count - 1, Int(center) + 4) {
            let d = (Double(i) - center) / 1.5
            ground[i] = min(SnowTuning.groundLimit, ground[i] + amount * 0.09 * exp(-d * d))
        }
    }

    private mutating func stepGround(_ dt: Double) {
        let old = ground
        let sink = dt / SnowTuning.groundSettling
        let spread = min(dt * 0.12, 0.25)
        for i in ground.indices {
            let left = old[max(i - 1, 0)], right = old[min(i + 1, old.count - 1)]
            ground[i] += (left + right - 2 * old[i]) * spread + (Self.restingHeight(i) - old[i]) * sink
        }
    }

    private mutating func populate() {
        let scale = max(0.6, width * height / SnowTuning.referenceArea)
        let count = min(SnowTuning.flakeCountLimit, Int(Double(SnowTuning.flakeCount) * scale))
        let crystals = Int((Double(SnowTuning.crystalCount) * min(scale, 2)).rounded())
        let near = Int((Double(SnowTuning.nearCount) * min(scale, 2)).rounded())
        flakes = (0..<count).map { index in
            let kind: Kind = index < crystals ? .crystal : .flake
            let z: Double
            if index < crystals {
                z = random.next(0.72, 0.8)
            } else if index < crystals + near {
                z = random.next(0.92, 1)
            } else if random.next(0, 1) < SnowTuning.farShare {
                z = random.next(0, 0.35)
            } else {
                z = random.next(0.35, 0.62)
            }
            let direction: Double = random.next(0, 1) < 0.5 ? -1 : 1
            return Flake(
                x: random.next(0, width), y: random.next(0, height),
                z: z, kind: kind,
                size: SnowTuning.size(z) * random.next(0.85, 1.15),
                fall: SnowTuning.fallSpeed(z) * random.next(0.85, 1.15),
                rank: random.next(0, 1),
                look: (random.next(0, 1), random.next(0, 1)),
                phase: random.next(0, 2 * .pi),
                swayRate: random.next(0.7, 1.6),
                swayAmount: 5 + 13 * z * random.next(0.6, 1.2),
                spin: random.next(0, 2 * .pi),
                spinRate: direction * random.next(0.15, 0.5),
                tumble: random.next(0, 2 * .pi),
                tumbleRate: random.next(0.5, 1.2)
            )
        }
    }
}

nonisolated struct SnowRandom {
    var state: UInt64

    mutating func next(_ low: Double, _ high: Double) -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return low + (high - low) * Double(z >> 11) / Double(1 << 53)
    }
}
