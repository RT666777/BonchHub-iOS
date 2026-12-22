import UIKit

enum ProfileExpansionCurve {
    static func ramp(_ x: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
        min(max((x - a) / (b - a), 0.0), 1.0)
    }

    static func smooth(_ x: CGFloat) -> CGFloat {
        x * x * (3.0 - 2.0 * x)
    }

    static func lead(_ x: CGFloat) -> CGFloat {
        x + 0.8 * x * (1.0 - x)
    }

    static func crossfade(_ t: CGFloat) -> (source: CGFloat, destination: CGFloat) {
        (1.0 - smooth(ramp(t, 0.5, 0.7)), smooth(ramp(t, 0.3, 0.5)))
    }

    static func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }

    static func mix(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: mix(a.x, b.x, t), y: mix(a.y, b.y, t))
    }
}

struct ProfileExpansionClock: Equatable {
    var time: CGFloat
    var isOpening: Bool

    func phase(_ open: (CGFloat, CGFloat), _ close: (CGFloat, CGFloat)) -> CGFloat {
        if isOpening {
            return ProfileExpansionCurve.smooth(ProfileExpansionCurve.ramp(time, open.0, open.1))
        }
        return 1.0 - ProfileExpansionCurve.smooth(ProfileExpansionCurve.ramp(1.0 - time, close.0, close.1))
    }
}

struct ProfileExpansionSpring: Equatable {
    let dampingRatio: CGFloat
    let response: CGFloat

    init(duration: CGFloat, bounce: CGFloat) {
        response = duration
        dampingRatio = bounce >= 0.0 ? (bounce == 0.0 ? 1.0 : 1.0 - bounce) : 1.0 / (1.0 + bounce)
    }

    static let open = ProfileExpansionSpring(duration: 0.44, bounce: 0.28)
    static let close = open
    static let poseReturn = ProfileExpansionSpring(duration: 0.4, bounce: 0.12)

    func advance(value: CGFloat, velocity: CGFloat, target: CGFloat, time: CGFloat) -> (value: CGFloat, velocity: CGFloat) {
        let omega = 2.0 * .pi / response
        let x0 = value - target
        if dampingRatio < 1.0 {
            let zeta = dampingRatio
            let omegaD = omega * (1.0 - zeta * zeta).squareRoot()
            let decay = exp(-zeta * omega * time)
            let a = x0
            let b = (velocity + zeta * omega * x0) / omegaD
            let cosine = cos(omegaD * time)
            let sine = sin(omegaD * time)
            let x = decay * (a * cosine + b * sine)
            let v = decay * ((b * omegaD - zeta * omega * a) * cosine - (a * omegaD + zeta * omega * b) * sine)
            return (target + x, v)
        }
        let decay = exp(-omega * time)
        let a = x0
        let b = velocity + omega * x0
        return (target + (a + b * time) * decay, (b - omega * (a + b * time)) * decay)
    }

    func samples(from: CGFloat, velocity: CGFloat = 0.0, to target: CGFloat) -> [CGFloat] {
        let step = 1.0 / ProfileExpansionTimeline.samplesPerSecond
        var values: [CGFloat] = [from]
        var time = step
        while time < 5.0 {
            let state = advance(value: from, velocity: velocity, target: target, time: time)
            values.append(state.value)
            if abs(state.value - target) < 0.0005 && abs(state.velocity) < 0.01 {
                break
            }
            time += step
        }
        values[values.count - 1] = target
        return values
    }
}

struct ProfileExpansionTimeline {
    static let samplesPerSecond: CGFloat = 120.0

    var times: [CGFloat]
    var poses: [ProfileExpansionCardPose]
    var isOpening: Bool

    var duration: CFTimeInterval {
        CFTimeInterval(CGFloat(max(times.count - 1, 1)) / Self.samplesPerSecond)
    }
}

struct ProfileExpansionLabelGeometry: Equatable {
    var sourceCenter: CGPoint
    var sourceSize: CGSize
    var destinationCenter: CGPoint
    var destinationWidth: CGFloat
}

struct ProfileExpansionGeometry: Equatable {
    var screenSize: CGSize
    var screenCornerRadius: CGFloat
    var origin: CGRect
    var companion: CGRect?
    var companionPhotoDiameter: CGFloat = 38.0
    var card: CGRect?
    var photo: CGRect?
    var photoCornerRadius: CGFloat = 11.0
    var labels: [ProfileExpansionLabelGeometry]
    var pageEdge: CGFloat

    var dropMergeSpacing: CGFloat {
        let maximum: CGFloat = 30.0
        guard let companion else { return maximum }
        let dx = max(0.0, companion.minX - origin.maxX, origin.minX - companion.maxX)
        let dy = max(0.0, companion.minY - origin.maxY, origin.minY - companion.maxY)
        return min(maximum, (dx * dx + dy * dy).squareRoot())
    }

    var companionRing: CGFloat {
        guard let companion else { return 0.0 }
        return max(0.0, (companion.width - companionPhotoDiameter) * 0.5)
    }

    var cardStartScale: CGFloat {
        guard let card, card.width > 0, card.height > 0 else { return 1.0 }
        return min(origin.width / card.width, origin.height / card.height)
    }
}

struct ProfileExpansionCardPose: Equatable {
    var dx: CGFloat
    var dy: CGFloat
    var anchor: CGPoint
    var weight: CGFloat

    static let none = ProfileExpansionCardPose(dx: 0, dy: 0, anchor: .zero, weight: 0)
    static let minScale: CGFloat = 0.45

    var isActive: Bool {
        (dx != 0.0 || dy != 0.0) && weight > 0.0
    }

    func scale(width: CGFloat) -> CGFloat {
        let s = max(1.0 - 0.7 * max(dx, 0.0) / max(1.0, width), Self.minScale)
        return 1.0 - (1.0 - s) * weight
    }

    func fade(width: CGFloat) -> CGFloat {
        min(max(dx, 0.0) / (max(1.0, width) * 0.35), 1.0) * weight
    }

    func transform(width: CGFloat) -> CGAffineTransform {
        guard isActive else { return .identity }
        let s = scale(width: width)
        return CGAffineTransform(translationX: anchor.x + dx * weight, y: anchor.y + dy * weight)
            .scaledBy(x: s, y: s)
            .translatedBy(x: -anchor.x, y: -anchor.y)
    }

    func released(_ weight: CGFloat) -> ProfileExpansionCardPose {
        var pose = self
        pose.weight = weight
        return pose
    }

    static func releasedWeight(time: CGFloat) -> CGFloat {
        let t = min(max(time, 0.0), 1.0)
        return t * (2.0 - t)
    }

    static func commits(dx: CGFloat, velocity: CGFloat, width: CGFloat) -> Bool {
        let projected = dx + velocity * 0.998 / (1.0 - 0.998) / 1000.0
        return dx > width * 0.3 || (projected > width * 0.5 && velocity > 300.0)
    }
}

struct ProfileExpansionLabelFrame: Equatable {
    var center: CGPoint
    var scale: CGFloat
    var alpha: CGFloat
}

struct ProfileExpansionFrame: Equatable {
    var card: CGRect
    var cardCornerRadius: CGFloat
    var ring: CGRect?
    var ringCornerRadius: CGFloat
    var photo: CGRect?
    var photoCornerRadius: CGFloat
    var flyerCenter: CGPoint
    var flyerScale: CGFloat
    var flyerAlpha: CGFloat
    var labels: [ProfileExpansionLabelFrame]
    var background: CGFloat
    var glass: CGFloat
    var list: CGFloat
    var page: CGFloat
    var companionContent: CGFloat
}

struct ProfileExpansionChoreography {
    static let swing: CGFloat = 140.0

    let geometry: ProfileExpansionGeometry
    let duration: CGFloat
    private(set) var impactMoment: CGFloat?

    init(geometry: ProfileExpansionGeometry, duration: CGFloat) {
        self.geometry = geometry
        self.duration = duration
        guard geometry.companion != nil, geometry.photo != nil else { return }
        for i in 0 ... 600 {
            let time = CGFloat(i) / 600.0
            let frame = self.frame(ProfileExpansionClock(time: time, isOpening: true), wobble: 0.0)
            guard let ring = frame.ring else { break }
            if ring.minX - frame.card.maxX <= 6.0 {
                if ring.maxY > frame.card.minY && ring.minY < frame.card.maxY {
                    impactMoment = time
                }
                break
            }
        }
    }

    func wobble(_ clock: ProfileExpansionClock) -> CGFloat {
        guard clock.isOpening, let moment = impactMoment else { return 0.0 }
        let tau = (clock.time - moment) * duration
        guard tau > 0.0 else { return 0.0 }
        return -7.0 * exp(-7.0 * tau) * sin(26.0 * tau)
    }

    private var landing: CGFloat {
        guard let photo = geometry.photo, geometry.companionPhotoDiameter > 0 else { return 0.0 }
        return (photo.width - geometry.companionPhotoDiameter) / geometry.companionPhotoDiameter
    }

    func frame(_ clock: ProfileExpansionClock) -> ProfileExpansionFrame {
        frame(clock, wobble: wobble(clock))
    }

    private func frame(_ clock: ProfileExpansionClock, wobble: CGFloat) -> ProfileExpansionFrame {
        typealias C = ProfileExpansionCurve
        let g = geometry
        let t = min(max(clock.time, -0.06), 1.06)
        let fill = max(t, 0.0)
        let fillC = min(fill, 1.0)
        let bounce = 1.0 + landing * min(t, 0.0)
        let rise = Self.swing * min(t, 0.0)
        let q = 1.0 - t
        let slide = 1.0 - q * q
        let lift = pow(fill, 2.4)

        let start = g.origin
        let edge = C.lead(fill)
        let minX = C.mix(start.minX, 0.0, edge)
        let maxX = C.mix(start.maxX, g.screenSize.width, edge)
        let minY = C.mix(start.minY, 0.0, edge)
        let maxY = C.mix(start.maxY, g.screenSize.height, fill)
        var card = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        let hit = wobble * (1.0 - fillC * 0.7)
        card = card.offsetBy(dx: hit, dy: 0.0).insetBy(dx: abs(hit) * 0.35, dy: -abs(hit) * 0.3)
        let shrink = bounce - 1.0
        card = card
            .insetBy(dx: -card.width * shrink * 0.5, dy: -card.height * shrink * 0.5)
            .offsetBy(dx: 0.0, dy: rise)
        let cardCornerRadius = min(min(card.width, card.height) * 0.5, g.screenCornerRadius)

        let flight = edge
        let cardRest = g.card ?? .zero
        let restCenter = CGPoint(x: cardRest.midX, y: cardRest.midY)
        let flyerScale = C.mix(g.cardStartScale, 1.0, flight)
        let flyerCenter = C.mix(CGPoint(x: start.midX, y: start.midY), restCenter, flight)
        func onFlyer(_ point: CGPoint) -> CGPoint {
            CGPoint(
                x: flyerCenter.x + (point.x - restCenter.x) * flyerScale,
                y: flyerCenter.y + (point.y - restCenter.y) * flyerScale
            )
        }

        var ring: CGRect?
        var photo: CGRect?
        var photoCornerRadius: CGFloat = 0.0
        var ringCornerRadius: CGFloat = 0.0
        if let companion = g.companion, let rest = g.photo {
            let targetCenter = onFlyer(CGPoint(x: rest.midX, y: rest.midY))
            let width = C.mix(g.companionPhotoDiameter, rest.width * flyerScale, t)
            let height = C.mix(g.companionPhotoDiameter, rest.height * flyerScale, t)
            let center = CGPoint(
                x: C.mix(companion.midX, targetCenter.x, slide),
                y: C.mix(companion.midY, targetCenter.y, lift)
            )
            let photoRect = CGRect(x: center.x - width * 0.5, y: center.y - height * 0.5, width: max(width, 0.01), height: max(height, 0.01))
            photo = photoRect
            photoCornerRadius = min(
                min(photoRect.width, photoRect.height) * 0.5,
                C.mix(g.companionPhotoDiameter * 0.5, g.photoCornerRadius * flyerScale, fillC)
            )
            let inset = g.companionRing * (1.0 - fillC)
            ring = photoRect.insetBy(dx: -inset, dy: -inset)
            ringCornerRadius = photoCornerRadius + inset
        } else if let companion = g.companion {
            ring = companion
            ringCornerRadius = min(companion.width, companion.height) * 0.5
        }

        let sway = wobble * (1.0 - fillC)
        let (sourceAlpha, _) = C.crossfade(fill)
        let seat = C.smooth(C.ramp(fill, 0.0, 0.5))
        var labels: [ProfileExpansionLabelFrame] = []
        for label in g.labels {
            let target = g.card != nil ? onFlyer(label.destinationCenter) : CGPoint(x: label.sourceCenter.x, y: label.sourceCenter.y)
            var center = C.mix(label.sourceCenter, target, seat)
            center.x += sway
            let targetWidth = g.card != nil ? label.destinationWidth * flyerScale : label.sourceSize.width
            let width = C.mix(label.sourceSize.width, targetWidth, seat)
            let pivot = CGPoint(x: card.midX, y: card.midY)
            center = CGPoint(x: pivot.x + (center.x - pivot.x) * bounce, y: pivot.y + (center.y - pivot.y) * bounce + rise)
            labels.append(ProfileExpansionLabelFrame(
                center: center,
                scale: width / max(1.0, label.sourceSize.width) * bounce,
                alpha: g.card != nil ? sourceAlpha : 1.0 - clock.phase((0.05, 0.35), (0.6, 1.0))
            ))
        }

        let page: CGFloat
        if let rest = g.card {
            page = onFlyer(CGPoint(x: rest.midX, y: rest.maxY)).y - rest.maxY
        } else {
            page = C.mix(start.maxY, g.pageEdge, fill) - g.pageEdge
        }

        let glass = 1.0 - C.smooth(C.ramp(fill, 0.75, 0.97))
        return ProfileExpansionFrame(
            card: card,
            cardCornerRadius: cardCornerRadius,
            ring: ring,
            ringCornerRadius: ringCornerRadius,
            photo: photo,
            photoCornerRadius: photoCornerRadius,
            flyerCenter: flyerCenter,
            flyerScale: flyerScale,
            flyerAlpha: clock.phase((0.05, 0.6), (0.35, 0.8)),
            labels: labels,
            background: clock.phase((0.06, 0.45), (0.4, 0.9)),
            glass: glass,
            list: clock.phase((0.45, 0.9), g.card != nil ? (0.1, 0.55) : (0.3, 0.85)),
            page: page,
            companionContent: g.photo != nil ? 1.0 - C.smooth(C.ramp(fill, 0.0, 0.3)) : glass
        )
    }
}
