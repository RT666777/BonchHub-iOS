import Foundation

nonisolated struct RateLimitNotice: Equatable, Sendable {
    enum Presentation: String, Sendable {
        case alert
        case none
    }

    let scope: String
    let title: String
    let message: String
    let retryAt: Date?
    let presentation: Presentation

    func summary(now: Date = Date()) -> String {
        guard let retryAt else { return message }
        return "\(message) \(RetryMomentFormatter.retrySentence(until: retryAt, now: now))"
    }
}

extension RateLimitNotice {
    init?(response: HTTPURLResponse, body: Data, receivedAt now: Date = Date()) {
        let headerDelay = Self.retryAfterSeconds(from: response)

        if let block = (try? JSONDecoder().decode(Envelope.self, from: body))?.rateLimit {
            self.init(block: block, fallbackDelay: headerDelay, receivedAt: now)
            return
        }

        guard response.statusCode == 429 else { return nil }
        self.init(
            scope: "",
            title: Self.fallbackTitle,
            message: Self.fallbackMessage,
            retryAt: headerDelay.map { now.addingTimeInterval($0) },
            presentation: .none
        )
    }

    private init(block: Envelope.Block, fallbackDelay: TimeInterval?, receivedAt now: Date) {
        let delay = block.retryAfterSeconds.map { max(0, $0) } ?? fallbackDelay
        self.init(
            scope: block.scope ?? "",
            title: block.title?.nonEmpty ?? Self.fallbackTitle,
            message: block.message?.nonEmpty ?? Self.fallbackMessage,
            retryAt: delay.map { now.addingTimeInterval($0) },
            presentation: block.presentation.flatMap(Presentation.init(rawValue:)) ?? .alert
        )
    }

    private static func retryAfterSeconds(from response: HTTPURLResponse) -> TimeInterval? {
        guard let raw = response.value(forHTTPHeaderField: "Retry-After"),
              let seconds = TimeInterval(raw.trimmingCharacters(in: .whitespaces))
        else { return nil }
        return max(0, seconds)
    }

    private static let fallbackTitle = "Слишком часто"
    private static let fallbackMessage = "Слишком много запросов."

    private struct Envelope: Decodable {
        struct Block: Decodable {
            let scope: String?
            let title: String?
            let message: String?
            let retryAfterSeconds: TimeInterval?
            let presentation: String?
        }

        let rateLimit: Block?
    }
}

private extension String {
    nonisolated var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
