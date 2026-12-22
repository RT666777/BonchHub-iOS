import CoreGraphics
import simd

nonisolated enum ProfileCardEdgeUniforms {
    enum Slot: Int, CaseIterable {
        case layerW, layerH, pixelScale, anchorX, anchorY
        case cardW, cardH, cornerRadius, thickness
        case toCard00, toCard01, toCard02, toCard10, toCard11, toCard12, toCard20, toCard21, toCard22
        case pressZ, perspective, darkTheme
        case headerBottom, footerTop
        case lightX, lightY, lightZ
        case alphaScale
    }

    static var count: Int { Slot.allCases.count }

    static func toCard(tilt: CGPoint) -> simd_double3x3 {
        let a = -Double(tilt.x) * .pi / 180
        let b = Double(tilt.y) * .pi / 180
        let ca = cos(a), sa = sin(a), cb = cos(b), sb = sin(b)
        return simd_double3x3(rows: [
            SIMD3(ca, 0, sa),
            SIMD3(sb * sa, cb, -sb * ca),
            SIMD3(-cb * sa, sb, cb * ca),
        ])
    }

    static func make(
        layer: CGSize,
        scale: CGFloat,
        anchor: CGPoint,
        card: CGSize,
        cornerRadius: CGFloat,
        pose: ProfileCardTilt.Pose,
        dark: Bool,
        headerBottom: CGFloat,
        footerTop: CGFloat,
        toLight: SIMD3<Double>,
        strength: CGFloat
    ) -> [Float] {
        var u = [Float](repeating: 0, count: count)
        func set(_ slot: Slot, _ value: some BinaryFloatingPoint) { u[slot.rawValue] = Float(value) }

        set(.layerW, layer.width)
        set(.layerH, layer.height)
        set(.pixelScale, scale)
        set(.anchorX, anchor.x)
        set(.anchorY, anchor.y)
        set(.cardW, card.width)
        set(.cardH, card.height)
        set(.cornerRadius, cornerRadius)
        set(.thickness, ProfileCardTilt.thickness)

        let rotation = toCard(tilt: pose.tilt)
        let rows: [(Slot, Slot, Slot)] = [
            (.toCard00, .toCard01, .toCard02), (.toCard10, .toCard11, .toCard12), (.toCard20, .toCard21, .toCard22),
        ]
        for (index, row) in rows.enumerated() {
            let values = rotation.transpose[index]
            set(row.0, values.x)
            set(row.1, values.y)
            set(row.2, values.z)
        }

        set(.pressZ, ProfileCardTilt.pressDepth * pose.press)
        set(.perspective, ProfileCardTilt.perspectiveDistance)
        set(.darkTheme, dark ? 1.0 : 0.0)
        set(.headerBottom, headerBottom)
        set(.footerTop, footerTop)
        let light = simd_normalize(rotation * toLight)
        set(.lightX, light.x)
        set(.lightY, light.y)
        set(.lightZ, light.z)
        set(.alphaScale, min(1, strength))
        return u
    }
}
