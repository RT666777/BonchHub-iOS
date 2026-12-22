import Foundation

nonisolated enum TeacherReviewTextCache {
    private static let fileManager = FileManager.default

    private static var cacheDirectory: URL? {
        guard let baseURL = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }

        let directory = baseURL.appendingPathComponent("teacher_review_texts_\(DemoModeStore.cacheNamespace)", isDirectory: true)

        if !fileManager.fileExists(atPath: directory.path) {
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        return directory
    }

    private static func textURL(for key: String) -> URL? {
        cacheDirectory?.appendingPathComponent("\(key).txt")
    }

    static func saveText(_ text: String, forKey key: String) {
        TeacherDirectoryCache.writeQueue.async {
            guard let url = textURL(for: key) else { return }

            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                print("[TeacherReviewTextCache] Failed to save \(url.lastPathComponent): \(error)")
            }
        }
    }

    static func loadText(forKey key: String) -> String? {
        guard let url = textURL(for: key),
              fileManager.fileExists(atPath: url.path) else {
            return nil
        }

        do {
            return try String(contentsOf: url, encoding: .utf8)
        } catch {
            print("[TeacherReviewTextCache] Failed to load \(url.lastPathComponent): \(error)")
            return nil
        }
    }

    static func removeText(forKey key: String) {
        guard let url = textURL(for: key),
              fileManager.fileExists(atPath: url.path) else {
            return
        }

        do {
            try fileManager.removeItem(at: url)
        } catch {
            print("[TeacherReviewTextCache] Failed to remove \(url.lastPathComponent): \(error)")
        }
    }

    static func removeTexts(forTeacherID teacherID: Int) {
        guard let directory = cacheDirectory else { return }

        do {
            let files = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            let prefix = "teacher_\(teacherID)_review_"

            for file in files where file.deletingPathExtension().lastPathComponent.hasPrefix(prefix) {
                try? fileManager.removeItem(at: file)
            }
        } catch {
            print("[TeacherReviewTextCache] Failed to clear teacher review text cache for \(teacherID): \(error)")
        }
    }

    static func removeAll() {
        guard let directory = cacheDirectory else { return }

        do {
            let files = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            for file in files where file.pathExtension == "txt" {
                try? fileManager.removeItem(at: file)
            }
        } catch {
            print("[TeacherReviewTextCache] Failed to clear review text cache: \(error)")
        }
    }
}
