import Foundation

enum DemoAvatarStore {
    private static let fileNameKey = "demoModeAvatarFileName"
    private static let fileManager = FileManager.default

    static var currentURL: URL? {
        guard let fileName = UserDefaults.standard.string(forKey: fileNameKey),
              let url = directory?.appendingPathComponent(fileName),
              fileManager.fileExists(atPath: url.path) else {
            return nil
        }

        return url
    }

    static func save(_ imageData: Data) throws {
        guard let directory else {
            throw CocoaError(.fileWriteUnknown)
        }

        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let fileName = "avatar-\(UUID().uuidString)"
        try imageData.write(to: directory.appendingPathComponent(fileName), options: .atomic)

        removeCurrentFile()
        UserDefaults.standard.set(fileName, forKey: fileNameKey)
    }

    static func clear() {
        removeCurrentFile()
        UserDefaults.standard.removeObject(forKey: fileNameKey)
    }

    private static var directory: URL? {
        fileManager
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("DemoMode", isDirectory: true)
    }

    private static func removeCurrentFile() {
        guard let url = currentURL else { return }

        do {
            try fileManager.removeItem(at: url)
        } catch {
            print("[DemoAvatarStore] Failed to remove \(url.lastPathComponent): \(error)")
        }
    }
}
