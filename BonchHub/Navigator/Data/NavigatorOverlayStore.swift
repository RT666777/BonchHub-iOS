import Foundation

nonisolated enum NavigatorOverlayStore {
    struct Stored: Codable, Sendable {
        let etag: String?
        let savedAt: Date
        let document: NavigatorOverlayDTO
    }

    static let defaultCampus = "b22"

    static func directory(for fileManager: FileManager = .default) -> URL? {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Navigator", isDirectory: true)
    }

    static func url(campus: String = defaultCampus, in directory: URL? = directory()) -> URL? {
        guard let directory, campus.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }), !campus.isEmpty else {
            return nil
        }
        return directory.appendingPathComponent("overlay-\(campus).json")
    }

    static func load(campus: String = defaultCampus, in directory: URL? = directory()) -> Stored? {
        guard let url = url(campus: campus, in: directory), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder.overlay.decode(Stored.self, from: data)
    }

    @discardableResult
    static func save(_ stored: Stored, campus: String = defaultCampus, in directory: URL? = directory()) -> Bool {
        guard let directory, let url = url(campus: campus, in: directory) else { return false }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder.overlay.encode(stored).write(to: url, options: .atomic)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutable = url
            try? mutable.setResourceValues(values)
            return true
        } catch {
            return false
        }
    }

    static func clear(campus: String = defaultCampus, in directory: URL? = directory()) {
        guard let url = url(campus: campus, in: directory) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

nonisolated extension JSONDecoder {
    static var overlay: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }
}

nonisolated extension JSONEncoder {
    static var overlay: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }
}
