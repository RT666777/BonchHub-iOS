import UIKit

enum WhatsNewStyle {
    enum Metrics {
        static let horizontalInset: CGFloat = 30
        static let titleTopInset: CGFloat = 72
        static let titleBottomSpacing: CGFloat = 28
        static let featureSpacing: CGFloat = 16
        static let iconColumnWidth: CGFloat = 50
        static let iconTrailingSpacing: CGFloat = 11
        static let featureTitleBottomSpacing: CGFloat = 2
        static let detailsLineSpacing: CGFloat = 2
        static let contentBottomInset: CGFloat = 24
        static let maxContentWidth: CGFloat = 420

        static let footerTopSpacing: CGFloat = 12
        static let footerBottomSpacing: CGFloat = 10
        static let continueButtonMinHeight: CGFloat = 50
    }

    static var title: UIFont {
        scaledFont(size: 22, weight: .bold, textStyle: .title2)
    }

    static var featureTitle: UIFont {
        scaledFont(size: 17, weight: .bold, textStyle: .body)
    }

    static var featureDetails: UIFont {
        scaledFont(size: 17, weight: .regular, textStyle: .body)
    }

    static var continueButtonTitle: UIFont {
        scaledFont(size: 17, weight: .semibold, textStyle: .body)
    }

    static var iconConfiguration: UIImage.SymbolConfiguration {
        UIImage.SymbolConfiguration(font: scaledFont(size: 28, weight: .regular, textStyle: .body))
    }

    static func detailsText(for feature: WhatsNewFeature) -> (text: NSAttributedString, linkRange: NSRange?) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.hyphenationFactor = 1
        paragraph.lineSpacing = Metrics.detailsLineSpacing
        paragraph.lineBreakMode = .byWordWrapping

        let font = featureDetails
        let text = NSMutableAttributedString(
            string: feature.details,
            attributes: [
                .font: font,
                .foregroundColor: UIColor.secondaryLabel,
                .paragraphStyle: paragraph,
                .languageIdentifier: languageIdentifier
            ]
        )

        guard let link = feature.link else { return (text, nil) }

        let linkLocation = text.length + 1
        text.append(
            NSAttributedString(
                string: " " + link.title,
                attributes: [
                    .font: font,
                    .foregroundColor: UIColor.tintColor,
                    .paragraphStyle: paragraph,
                    .languageIdentifier: languageIdentifier
                ]
            )
        )
        return (text, NSRange(location: linkLocation, length: (link.title as NSString).length))
    }

    private static let languageIdentifier = "ru-RU"

    private static func scaledFont(size: CGFloat, weight: UIFont.Weight, textStyle: UIFont.TextStyle) -> UIFont {
        UIFontMetrics(forTextStyle: textStyle).scaledFont(for: .systemFont(ofSize: size, weight: weight))
    }
}
