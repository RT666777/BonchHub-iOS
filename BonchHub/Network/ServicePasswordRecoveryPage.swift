import Foundation

nonisolated enum ServicePasswordRecoveryPage {
    enum Outcome: Equatable {
        case sent
        case rejected(String?)
        case unrecognized
    }

    static func outcome(fromHTML html: String) -> Outcome {
        guard let start = html.range(of: #"<div id="idDiv">"#) else {
            return .unrecognized
        }
        let content = html[start.upperBound...]

        guard let block = content.range(
            of: #"(?s)<div class="(infoMessage|errorMessage)">.*?</div>"#,
            options: .regularExpression
        ) else {
            return .unrecognized
        }

        let blockHTML = String(content[block])
        if blockHTML.hasPrefix(#"<div class="infoMessage">"#) {
            return .sent
        }
        return .rejected(plainText(ofBlock: blockHTML))
    }

    private static func plainText(ofBlock blockHTML: String) -> String? {
        let text = blockHTML
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
