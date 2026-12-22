import SwiftUI
import UIKit

enum AvatarPlaceholderStyle {
    private static let palette: [(UIColor, UIColor)] = [
        (UIColor(rgb: 0x57A4FF), UIColor(rgb: 0x2F7CF6)),
        (UIColor(rgb: 0x44C0A5), UIColor(rgb: 0x16937B)),
        (UIColor(rgb: 0xFF9962), UIColor(rgb: 0xF2780C)),
        (UIColor(rgb: 0x9A7DFF), UIColor(rgb: 0x6B56D9)),
        (UIColor(rgb: 0xFF7AA2), UIColor(rgb: 0xED4D7A)),
        (UIColor(rgb: 0xF26B67), UIColor(rgb: 0xD94B43)),
        (UIColor(rgb: 0x3DC0D3), UIColor(rgb: 0x1B93A4))
    ]

    static func swiftUIGradient(for publicName: String) -> LinearGradient {
        let colors = uiColors(for: publicName).map(Color.init(uiColor:))
        return LinearGradient(
            gradient: Gradient(colors: colors),
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static func cgColors(for publicName: String) -> [CGColor] {
        uiColors(for: publicName).map(\.cgColor)
    }

    static func nameColor(for publicName: String) -> UIColor {
        nameColors[stableColorIndex(for: publicName, paletteSize: nameColors.count)]
    }

    private static let nameColors: [UIColor] = palette.map { pair in
        UIColor { traitCollection in
            traitCollection.userInterfaceStyle == .dark ? pair.0 : pair.1
        }
    }

    private static func uiColors(for publicName: String) -> [UIColor] {
        let index = stableColorIndex(for: publicName, paletteSize: palette.count)
        return [palette[index].0, palette[index].1]
    }

    private static func stableColorIndex(for publicName: String, paletteSize: Int) -> Int {
        guard paletteSize > 0 else { return 0 }

        let normalizedName = publicName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)

        guard !normalizedName.isEmpty else { return 0 }

        let hash = normalizedName.unicodeScalars.reduce(UInt64(5381)) { partialResult, scalar in
            ((partialResult << 5) &+ partialResult) &+ UInt64(scalar.value)
        }

        return Int(hash % UInt64(paletteSize))
    }
}
