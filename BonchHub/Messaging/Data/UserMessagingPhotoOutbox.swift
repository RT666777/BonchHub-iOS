import Foundation

nonisolated enum UserMessagingPhotoOutbox {
    static let uploadLifetime: TimeInterval = 23 * 60 * 60

    enum Failure: LocalizedError {
        case missingFile

        var errorDescription: String? {
            "Фото для отправки больше нет на устройстве. Удалите сообщение и отправьте фото заново."
        }
    }

    static var rootDirectory: URL {
        (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory()))
            .appendingPathComponent("UserMessaging", isDirectory: true)
            .appendingPathComponent(DemoModeStore.cacheNamespace, isDirectory: true)
            .appendingPathComponent("outbox", isDirectory: true)
    }

    static func fileURL(for fileName: String) -> URL {
        rootDirectory.appendingPathComponent(fileName, isDirectory: false)
    }

    static func progressKey(for fileName: String) -> String {
        "messenger-photo:\(fileName)"
    }

    static func previewFileName(for fileName: String) -> String {
        (fileName as NSString).deletingPathExtension + "-preview.jpg"
    }

    static func videoSourceFileName(for fileName: String) -> String {
        (fileName as NSString).deletingPathExtension + "-source.mov"
    }

    static func preparedVideoFileName(for fileName: String) -> String {
        (fileName as NSString).deletingPathExtension + "-video.mp4"
    }

    static func playableVideoFileName(for fileName: String) -> String {
        let prepared = preparedVideoFileName(for: fileName)
        return FileManager.default.fileExists(atPath: fileURL(for: prepared).path) ? prepared : videoSourceFileName(for: fileName)
    }

    private static func companionFileNames(for fileName: String) -> [String] {
        [fileName, previewFileName(for: fileName), videoSourceFileName(for: fileName), preparedVideoFileName(for: fileName)]
    }

    static func makeFileName(userId: String) -> String {
        "\(directoryName(for: userId))/\(UUID().uuidString).jpg"
    }

    static func write(uploadData: Data, previewData: Data, as fileName: String) throws {
        let url = fileURL(for: fileName)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        try uploadData.write(to: url, options: options)
        do {
            try previewData.write(to: fileURL(for: previewFileName(for: fileName)), options: options)
        } catch {
            remove([fileName])
            throw error
        }
    }

    static func data(for fileName: String) throws -> Data {
        let url = fileURL(for: fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { throw Failure.missingFile }
        return try Data(contentsOf: url)
    }

    static func remove(_ fileNames: [String]) {
        for fileName in fileNames {
            for name in companionFileNames(for: fileName) {
                try? FileManager.default.removeItem(at: fileURL(for: name))
            }
        }
    }

    static func prune(userId: String, keeping referenced: Set<String>) {
        let directory = rootDirectory.appendingPathComponent(directoryName(for: userId), isDirectory: true)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        let prefix = directoryName(for: userId) + "/"
        let kept = Set(referenced.flatMap(companionFileNames(for:)))
        for name in names where !kept.contains(prefix + name) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    private static func directoryName(for userId: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let cleaned = String(userId.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
        return cleaned.isEmpty ? "_" : cleaned
    }
}
