import SwiftUI
import CryptoKit
import ImageIO

final class ImageCacheService: @unchecked Sendable {
    static let shared = ImageCacheService()
    static let imageDidRefreshNotification = Notification.Name("ImageCacheService.imageDidRefresh")

    private struct InFlightTask<Value: Sendable> {
        let id: UUID
        let task: Task<Value, Never>
    }

    private let cache = NSCache<NSString, UIImage>()
    private let fileManager = FileManager.default
    private let cacheDirectory: URL
    private let privateCacheDirectory: URL
    private let inFlightLock = NSLock()
    private var inFlightDownloads: [URL: InFlightTask<URL?>] = [:]
    private var inFlightImageLoads: [URL: InFlightTask<UIImage?>] = [:]

    private let thumbnails = NSCache<NSString, UIImage>()
    private var thumbnailSizes: [URL: Set<PixelSize>] = [:]
    private var inFlightThumbnailLoads: [ThumbnailKey: InFlightTask<UIImage?>] = [:]

    private let minimumRefreshInterval: TimeInterval = 60 * 60 * 6

    private init() {
        cache.countLimit = 200
        cache.totalCostLimit = 1024 * 1024 * 100
        thumbnails.totalCostLimit = 1024 * 1024 * 32

        let paths = fileManager.urls(for: .cachesDirectory, in: .userDomainMask)
        cacheDirectory = paths[0].appendingPathComponent("AvatarCache")
        privateCacheDirectory = paths[0].appendingPathComponent("PrivateMediaCache")

        try? fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    nonisolated static func isPrivateMedia(_ url: URL) -> Bool {
        url.path.hasPrefix("/messaging/photos/") || url.path.hasPrefix("/messaging/videos/")
            || url.path.hasPrefix("/group/uploads/")
            || url.path.hasPrefix("/dating/photos/")
    }

    func seedDiskCache(copying fileURL: URL, for url: URL) {
        let destination = cachedFileURL(for: url)
        guard !fileManager.fileExists(atPath: destination.path) else { return }
        try? fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fileManager.copyItem(at: fileURL, to: destination)
    }

    func clearPrivateMedia() {
        cache.removeAllObjects()
        thumbnails.removeAllObjects()
        inFlightLock.withLock { thumbnailSizes.removeAll() }
        try? fileManager.removeItem(at: privateCacheDirectory)
    }
    
    func memoryImage(for url: URL) -> UIImage? {
        let key = url.absoluteString as NSString
        return cache.object(forKey: key)
    }

    func store(_ image: UIImage, for url: URL) {
        storeInMemory(image, forKey: url.absoluteString as NSString)
    }

    private func storeInMemory(_ image: UIImage, forKey key: NSString) {
        cache.setObject(image, forKey: key, cost: image.estimatedMemoryCost)
    }

    func cachedImage(for url: URL) -> UIImage? {
        let key = url.absoluteString as NSString

        if let cachedImage = cache.object(forKey: key) {
            return cachedImage
        }

        let fileURL = cachedFileURL(for: url)
        guard fileManager.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let diskImage = UIImage(data: data) else {
            return nil
        }

        storeInMemory(diskImage, forKey: key)
        return diskImage
    }

    func image(for url: URL) async -> UIImage? {
        if let cachedImage = memoryImage(for: url) {
            return cachedImage
        }

        let load = inFlightImageLoad(for: url)
        let image = await load.task.value
        clearInFlightImageLoad(for: url, matching: load.id)
        return image
    }

    func memoryImage(for url: URL, filling pixelSize: CGSize) -> UIImage? {
        thumbnails.object(forKey: ThumbnailKey(url: url, size: PixelSize(pixelSize)).cacheKey)
    }

    func image(for url: URL, filling pixelSize: CGSize) async -> UIImage? {
        let key = ThumbnailKey(url: url, size: PixelSize(pixelSize))
        if let thumbnail = thumbnails.object(forKey: key.cacheKey) {
            return thumbnail
        }

        let load = inFlightThumbnailLoad(for: key)
        let image = await load.task.value
        clearInFlightThumbnailLoad(for: key, matching: load.id)
        return image
    }

    private func loadThumbnail(for key: ThumbnailKey) async -> UIImage? {
        if let thumbnail = thumbnails.object(forKey: key.cacheKey) {
            return thumbnail
        }
        guard let fileURL = await localFileURL(for: key.url),
              let thumbnail = await decodeImage(from: fileURL, filling: key.size)
        else { return nil }
        storeThumbnail(thumbnail, for: key)
        return thumbnail
    }

    private func storeThumbnail(_ image: UIImage, for key: ThumbnailKey) {
        inFlightLock.withLock { _ = thumbnailSizes[key.url, default: []].insert(key.size) }
        thumbnails.setObject(image, forKey: key.cacheKey, cost: image.estimatedMemoryCost)
    }

    private func rebuildThumbnails(for url: URL) async {
        let sizes = inFlightLock.withLock { thumbnailSizes[url] ?? [] }
        guard !sizes.isEmpty else { return }
        let fileURL = cachedFileURL(for: url)
        for size in sizes {
            let key = ThumbnailKey(url: url, size: size)
            if let thumbnail = await decodeImage(from: fileURL, filling: size) {
                storeThumbnail(thumbnail, for: key)
            } else {
                thumbnails.removeObject(forKey: key.cacheKey)
            }
        }
    }

    private func removeThumbnails(for url: URL) {
        let sizes = inFlightLock.withLock { thumbnailSizes.removeValue(forKey: url) ?? [] }
        for size in sizes {
            thumbnails.removeObject(forKey: ThumbnailKey(url: url, size: size).cacheKey)
        }
    }

    private func loadImage(for url: URL) async -> UIImage? {
        let key = url.absoluteString as NSString

        if let cachedImage = memoryImage(for: url) {
            return cachedImage
        }

        if url.isFileURL {
            guard let image = await decodeImage(from: url) else { return nil }
            storeInMemory(image, forKey: key)
            return image
        }

        let cachedFileURL = cachedFileURL(for: url)
        if fileManager.fileExists(atPath: cachedFileURL.path),
           let diskImage = await decodeImage(from: cachedFileURL) {
            storeInMemory(diskImage, forKey: key)
            return diskImage
        }

        guard let fileURL = await localFileURL(for: url),
              let diskImage = await decodeImage(from: fileURL) else { return nil }

        storeInMemory(diskImage, forKey: key)
        return diskImage
    }
    
    func localFileURL(for url: URL) async -> URL? {
        if url.isFileURL {
            return fileManager.fileExists(atPath: url.path) ? url : nil
        }

        let fileURL = cachedFileURL(for: url)

        if fileManager.fileExists(atPath: fileURL.path) {
            return fileURL
        }

        let download = inFlightDownload(for: url, destination: fileURL)
        let localURL = await download.task.value
        clearInFlightDownload(for: url, matching: download.id)
        return localURL
    }

    func refreshInBackground(for url: URL) async {
        guard !url.isFileURL, !Self.isPrivateMedia(url) else { return }

        if let modifiedAt = cachedFileModificationDate(for: url),
           Date().timeIntervalSince(modifiedAt) < minimumRefreshInterval {
            return
        }

        do {
            let refreshedImage = try await downloadImage(for: url)
            let key = url.absoluteString as NSString
            storeInMemory(refreshedImage, forKey: key)
            await rebuildThumbnails(for: url)
            await MainActor.run {
                NotificationCenter.default.post(
                    name: Self.imageDidRefreshNotification,
                    object: nil,
                    userInfo: ["url": url]
                )
            }
        } catch {
            if !error.isCancellation {
                print("ImageCacheService: Background refresh failed for \(url): \(error)")
            }
        }
    }
    
    func removeCache(for url: URL) {
        let key = url.absoluteString as NSString
        cache.removeObject(forKey: key)
        removeThumbnails(for: url)

        let fileURL = cachedFileURL(for: url)

        try? fileManager.removeItem(at: fileURL)
    }

    private func cachedFileURL(for url: URL) -> URL {
        let ext = url.pathExtension.isEmpty ? "" : ".\(url.pathExtension)"
        let urlData = url.absoluteString.data(using: .utf8) ?? Data()
        let hash = SHA256.hash(data: urlData)
        let filename = hash.compactMap { String(format: "%02x", $0) }.joined() + ext
        let directory = Self.isPrivateMedia(url) ? privateCacheDirectory : cacheDirectory
        return directory.appendingPathComponent(filename)
    }

    private func fetchImageData(for url: URL) async throws -> (Data, HTTPURLResponse) {
        let isPrivate = Self.isPrivateMedia(url)
        if isPrivate {
            await APIClient.shared.ensureFreshAccessToken()
        }

        func send() async throws -> (Data, HTTPURLResponse) {
            let request = APIClient.shared.prepareRequest(url: url, method: "GET")
            let (data, response) = try await APIClient.shared.session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            return (data, httpResponse)
        }

        var (data, response) = try await send()
        if isPrivate, response.statusCode == 401, APIClient.shared.refreshToken != nil {
            _ = try? await APIClient.shared.refreshSession()
            (data, response) = try await send()
        }
        return (data, response)
    }

    private func cachedFileModificationDate(for url: URL) -> Date? {
        let fileURL = cachedFileURL(for: url)
        return try? fileManager.attributesOfItem(atPath: fileURL.path)[.modificationDate] as? Date
    }

    private func downloadImage(for url: URL) async throws -> UIImage {
        let fileURL = cachedFileURL(for: url)

        let (data, httpResponse) = try await fetchImageData(for: url)

        guard httpResponse.statusCode == 200 else {
            print("ImageCacheService: Failed to download image. Status code: \(httpResponse.statusCode)")
            if let errorText = String(data: data, encoding: .utf8) {
                print("ImageCacheService: Server response: \(errorText)")
            }
            throw URLError(.badServerResponse)
        }

        try? fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)

        guard let image = await decodeImage(from: fileURL) else {
            throw URLError(.cannotDecodeContentData)
        }

        return image
    }

    private func inFlightDownload(for url: URL, destination fileURL: URL) -> InFlightTask<URL?> {
        inFlightLock.lock()
        defer { inFlightLock.unlock() }

        if let existingDownload = inFlightDownloads[url] {
            return existingDownload
        }

        let task = Task<URL?, Never> { [weak self] in
            await self?.downloadFileToCache(for: url, destination: fileURL)
        }
        let download = InFlightTask(id: UUID(), task: task)

        inFlightDownloads[url] = download
        return download
    }

    private func clearInFlightDownload(for url: URL, matching id: UUID) {
        inFlightLock.lock()
        defer { inFlightLock.unlock() }

        guard let currentDownload = inFlightDownloads[url], currentDownload.id == id else {
            return
        }

        inFlightDownloads[url] = nil
    }

    private func inFlightImageLoad(for url: URL) -> InFlightTask<UIImage?> {
        inFlightLock.lock()
        defer { inFlightLock.unlock() }

        if let existingLoad = inFlightImageLoads[url] {
            return existingLoad
        }

        let task = Task<UIImage?, Never> { [weak self] in
            await self?.loadImage(for: url)
        }
        let load = InFlightTask(id: UUID(), task: task)

        inFlightImageLoads[url] = load
        return load
    }

    private func clearInFlightImageLoad(for url: URL, matching id: UUID) {
        inFlightLock.lock()
        defer { inFlightLock.unlock() }

        guard let currentLoad = inFlightImageLoads[url], currentLoad.id == id else {
            return
        }

        inFlightImageLoads[url] = nil
    }

    private func inFlightThumbnailLoad(for key: ThumbnailKey) -> InFlightTask<UIImage?> {
        inFlightLock.lock()
        defer { inFlightLock.unlock() }

        if let existingLoad = inFlightThumbnailLoads[key] {
            return existingLoad
        }

        let task = Task<UIImage?, Never> { [weak self] in
            await self?.loadThumbnail(for: key)
        }
        let load = InFlightTask(id: UUID(), task: task)

        inFlightThumbnailLoads[key] = load
        return load
    }

    private func clearInFlightThumbnailLoad(for key: ThumbnailKey, matching id: UUID) {
        inFlightLock.lock()
        defer { inFlightLock.unlock() }

        guard let currentLoad = inFlightThumbnailLoads[key], currentLoad.id == id else {
            return
        }

        inFlightThumbnailLoads[key] = nil
    }

    private func downloadFileToCache(for url: URL, destination fileURL: URL) async -> URL? {
        if fileManager.fileExists(atPath: fileURL.path) {
            return fileURL
        }

        do {
            let (data, response) = try await fetchImageData(for: url)

            if response.statusCode == 200 {
                try? fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: fileURL, options: .atomic)
                return fileURL
            }

            print("ImageCacheService: Failed to download image. Status code: \(response.statusCode)")
            if let errorText = String(data: data, encoding: .utf8) {
                print("ImageCacheService: Server response: \(errorText)")
            }
        } catch {
            if !error.isCancellation {
                print("Failed to download image: \(error)")
            }
        }

        return nil
    }

    private func decodeImage(from fileURL: URL, filling pixelSize: PixelSize? = nil) async -> UIImage? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let target = pixelSize.map { CGSize($0) }
                let image = (try? Data(contentsOf: fileURL)).flatMap { data in
                    Self.decodedImage(from: data, filling: target)
                }
                continuation.resume(returning: image)
            }
        }
    }

    nonisolated static func decodedImage(from data: Data, filling pixelSize: CGSize? = nil) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let pixelWidth = properties[kCGImagePropertyPixelWidth] as? Int,
              let pixelHeight = properties[kCGImagePropertyPixelHeight] as? Int
        else {
            return nil
        }

        let orientation = properties[kCGImagePropertyOrientation] as? UInt32 ?? 1
        let isTransposed = (5...8).contains(orientation)
        let longestSide = max(pixelWidth, pixelHeight)
        let maxPixelSize = pixelSize.map {
            ThumbnailGeometry.longestSide(
                source: isTransposed
                    ? CGSize(width: pixelHeight, height: pixelWidth)
                    : CGSize(width: pixelWidth, height: pixelHeight),
                filling: $0
            )
        } ?? longestSide

        let decodeOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ] as CFDictionary
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, decodeOptions) else {
            return nil
        }

        return UIImage(cgImage: cgImage)
    }
}

extension ImageCacheService {
    nonisolated struct PixelSize: Hashable, Sendable {
        let width: Int
        let height: Int

        init(_ size: CGSize) {
            width = max(1, Int(size.width.rounded(.up)))
            height = max(1, Int(size.height.rounded(.up)))
        }
    }

    nonisolated struct ThumbnailKey: Hashable, Sendable {
        let url: URL
        let size: PixelSize

        var cacheKey: NSString {
            "\(url.absoluteString)#\(size.width)x\(size.height)" as NSString
        }
    }

    nonisolated enum ThumbnailGeometry {
        static func longestSide(source: CGSize, filling target: CGSize) -> Int {
            let longest = max(source.width, source.height)
            guard source.width > 0, source.height > 0 else { return Int(longest) }
            let scale = max(target.width / source.width, target.height / source.height)
            guard scale < 1 else { return Int(longest) }
            return Int((longest * scale).rounded(.up))
        }
    }
}

nonisolated private extension CGSize {
    init(_ size: ImageCacheService.PixelSize) {
        self.init(width: size.width, height: size.height)
    }
}

private extension UIImage {
    var estimatedMemoryCost: Int {
        guard let cgImage else {
            return Int(size.width * size.height * scale * scale * 4)
        }
        return cgImage.bytesPerRow * cgImage.height
    }
}

extension ImageCacheService: ChatMediaImageProviding {}
