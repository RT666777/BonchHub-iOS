import CryptoKit
import Foundation

nonisolated enum AwardStickerStore {
    static let maximumAge: TimeInterval = 14 * 24 * 60 * 60
    static let fileExtension = "tgs"
    static let maximumByteCount = 512 * 1024

    static var defaultDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AwardStickers", isDirectory: true)
    }

    static func isValidID(_ id: String) -> Bool {
        id.utf8.count == 64 && id.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    static func url(for id: String, in directory: URL = defaultDirectory) -> URL? {
        guard isValidID(id) else { return nil }
        return directory.appendingPathComponent("\(id).\(fileExtension)")
    }

    static func data(for id: String, in directory: URL = defaultDirectory) -> Data? {
        guard let url = url(for: id, in: directory) else { return nil }
        return try? Data(contentsOf: url)
    }

    static func matches(_ data: Data, id: String) -> Bool {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == id
    }

    @discardableResult
    static func save(_ data: Data, id: String, in directory: URL = defaultDirectory) -> Bool {
        guard let url = url(for: id, in: directory), matches(data, id: id) else { return false }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    static func remove(id: String, in directory: URL = defaultDirectory) {
        guard let url = url(for: id, in: directory) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    static func markUsed(id: String, in directory: URL = defaultDirectory, now: Date = Date()) {
        guard let url = url(for: id, in: directory) else { return }
        try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: url.path)
    }

    @discardableResult
    static func evict(in directory: URL = defaultDirectory, now: Date = Date(), maximumAge: TimeInterval = maximumAge) -> Int {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: keys,
            options: []
        ) else { return 0 }
        var removed = 0
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            let age = now.timeIntervalSince(values.contentModificationDate ?? .distantPast)
            let isSticker = url.pathExtension == fileExtension && isValidID(url.deletingPathExtension().lastPathComponent)
            let expired = isSticker ? age > maximumAge : age > 60 * 60
            if expired, (try? FileManager.default.removeItem(at: url)) != nil {
                removed += 1
            }
        }
        return removed
    }
}
