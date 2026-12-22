import SwiftUI
import UIKit

enum ComparisonPalette {
    static let uiColors: [UIColor] = [.systemIndigo, .systemBrown, .systemPink]

    static func uiColor(_ index: Int) -> UIColor {
        uiColors[index % uiColors.count]
    }

    static func color(_ index: Int) -> Color {
        Color(uiColor: uiColor(index))
    }

    static func menuDot(_ index: Int) -> UIImage {
        let image = UIImage(systemName: "circle.fill") ?? UIImage()
        return image.withTintColor(uiColor(index), renderingMode: .alwaysOriginal)
    }
}
