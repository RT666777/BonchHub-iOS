import UIKit

nonisolated enum StatusEmojiContent: Sendable {
    case image(UIImage)
    case animated(URL)
}

nonisolated final class StatusEmojiStore: @unchecked Sendable {
    static let shared = StatusEmojiStore()

    private static let webmSignature: [UInt8] = [0x1A, 0x45, 0xDF, 0xA3]

    private static let failureRetryInterval: TimeInterval = 5 * 60

    private final class ContentBox {
        let content: StatusEmojiContent

        init(_ content: StatusEmojiContent) {
            self.content = content
        }
    }

    private let cache = NSCache<NSURL, ContentBox>()
    private let lock = NSLock()
    private var inFlightLoads: [URL: Task<StatusEmojiContent?, Never>] = [:]
    private var failedLoads: [URL: Date] = [:]

    private init() {
        cache.countLimit = 128
    }

    func cachedContent(for url: URL) -> StatusEmojiContent? {
        cache.object(forKey: url as NSURL)?.content
    }

    func content(for url: URL) async -> StatusEmojiContent? {
        if let cached = cachedContent(for: url) {
            return cached
        }

        switch beginLoad(for: url) {
        case .skip:
            return nil
        case .joined(let task):
            return await task.value
        case .started(let task):
            let content = await task.value
            finishLoad(for: url, content: content)
            return content
        }
    }

    private enum LoadStart {
        case skip
        case joined(Task<StatusEmojiContent?, Never>)
        case started(Task<StatusEmojiContent?, Never>)
    }

    private func beginLoad(for url: URL) -> LoadStart {
        lock.lock()
        defer { lock.unlock() }

        if let failedAt = failedLoads[url] {
            guard Date().timeIntervalSince(failedAt) >= Self.failureRetryInterval else {
                return .skip
            }
            failedLoads[url] = nil
        }

        if let existing = inFlightLoads[url] {
            return .joined(existing)
        }

        let task = Task.detached(priority: .utility) {
            await Self.load(url)
        }
        inFlightLoads[url] = task
        return .started(task)
    }

    private func finishLoad(for url: URL, content: StatusEmojiContent?) {
        lock.lock()
        inFlightLoads[url] = nil
        if content == nil {
            failedLoads[url] = Date()
        }
        lock.unlock()

        if let content {
            cache.setObject(ContentBox(content), forKey: url as NSURL)
        }
    }

    private static func load(_ url: URL) async -> StatusEmojiContent? {
        guard let fileURL = await ImageCacheService.shared.localFileURL(for: url) else {
            return nil
        }

        guard let content = decodeContent(at: fileURL) else {
            await ImageCacheService.shared.removeCache(for: url)
            return nil
        }

        return content
    }

    private static func decodeContent(at fileURL: URL) -> StatusEmojiContent? {
        guard let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe) else {
            return nil
        }

        if data.count >= webmSignature.count, Array(data.prefix(webmSignature.count)) == webmSignature {
            return .animated(fileURL)
        }

        guard let image = ImageCacheService.decodedImage(from: data) else { return nil }
        return .image(image)
    }
}
