import Foundation
import UIKit

@MainActor
final class AwardStickerLibrary {
    static let shared = AwardStickerLibrary()

    static let frameCacheDidFill = Notification.Name("AwardStickerLibrary.frameCacheDidFill")
    static let filledKey = "key"

    struct Sticker: Sendable {
        let id: String
        let json: Data
    }

    private let stickers = NSCache<NSString, StickerBox>()
    private var stickerTasks: [String: Task<Sticker?, Never>] = [:]
    private var prefetchedIDs: Set<String> = []

    private let firstFrameCache = NSCache<NSString, CGImage>()
    private var firstFrameTasks: [String: Task<CGImage?, Never>] = [:]

    private var cachedKeys: Set<AwardStickerFrameCache.Key> = []
    private var fillQueue: [FillRequest] = []
    private var fillingKey: AwardStickerFrameCache.Key?
    private var markedKeys: Set<AwardStickerFrameCache.Key> = []
    private var markedStickerIDs: Set<String> = []

    private init() {
        stickers.countLimit = 24
        firstFrameCache.totalCostLimit = 48 * 1024 * 1024
    }

    func sticker(_ descriptor: AwardSticker) async -> Sticker? {
        let id = descriptor.id
        if let loaded = stickers.object(forKey: id as NSString) {
            return loaded.sticker
        }
        if let running = stickerTasks[id] {
            return await running.value
        }
        let task = Task { await Self.loadSticker(descriptor) }
        stickerTasks[id] = task
        let sticker = await task.value
        stickerTasks[id] = nil
        guard let sticker else { return nil }
        stickers.setObject(StickerBox(sticker), forKey: id as NSString)
        prefetchedIDs.insert(id)
        if markedStickerIDs.insert(id).inserted {
            Task.detached(priority: .utility) { AwardStickerStore.markUsed(id: id) }
        }
        return sticker
    }

    func prefetch(_ descriptors: [AwardSticker]) {
        var seen: Set<String> = []
        let missing = descriptors.filter { descriptor in
            seen.insert(descriptor.id).inserted
                && !prefetchedIDs.contains(descriptor.id)
                && stickerTasks[descriptor.id] == nil
        }
        guard !missing.isEmpty else { return }
        prefetchedIDs.formUnion(missing.map(\.id))
        Task {
            for descriptor in missing where await Self.fetchData(descriptor) == nil {
                prefetchedIDs.remove(descriptor.id)
            }
        }
    }

    @concurrent
    private nonisolated static func fetchData(_ descriptor: AwardSticker) async -> Data? {
        guard AwardStickerStore.isValidID(descriptor.id) else {
            print("[AwardStickerLibrary] Стикер с неверным id \(descriptor.id)")
            return nil
        }
        if let cached = AwardStickerStore.data(for: descriptor.id) {
            return cached
        }
        do {
            let data = try await APIClient.shared.performRawRequest(endpoint: endpoint(for: descriptor))
            guard data.count <= AwardStickerStore.maximumByteCount,
                  AwardStickerStore.save(data, id: descriptor.id)
            else {
                print("[AwardStickerLibrary] Скачанный стикер \(descriptor.id.prefix(12)) не совпал со своим id")
                return nil
            }
            return data
        } catch {
            if !(error is CancellationError) {
                print("[AwardStickerLibrary] Не удалось скачать стикер \(descriptor.id.prefix(12)): \(error)")
            }
            return nil
        }
    }

    @concurrent
    private nonisolated static func loadSticker(_ descriptor: AwardSticker) async -> Sticker? {
        guard let raw = await fetchData(descriptor) else { return nil }
        guard let json = try? TGSDecoder.jsonData(from: raw) else {
            AwardStickerStore.remove(id: descriptor.id)
            print("[AwardStickerLibrary] Стикер \(descriptor.id.prefix(12)) не распаковался")
            return nil
        }
        return Sticker(id: descriptor.id, json: json)
    }

    private nonisolated static func endpoint(for descriptor: AwardSticker) -> String {
        let path = descriptor.path
        if path.hasPrefix("/"), !path.contains("://"), !path.contains("..") {
            return String(path.dropFirst())
        }
        return "awards/stickers/\(descriptor.id).tgs"
    }

    func cachedFirstFrame(for sticker: AwardSticker, pixelSide: Int) -> CGImage? {
        firstFrameCache.object(forKey: Self.frameKey(sticker.id, pixelSide))
    }

    func firstFrame(for descriptor: AwardSticker, pixelSide: Int) async -> CGImage? {
        let key = Self.frameKey(descriptor.id, pixelSide)
        if let cached = firstFrameCache.object(forKey: key) {
            return cached
        }
        if let running = firstFrameTasks[key as String] {
            return await running.value
        }
        let cacheKey = AwardStickerFrameCache.Key(stickerID: descriptor.id, pixelSide: pixelSide)
        let task = Task { () -> CGImage? in
            if let cached = await Self.cachedFirstFrame(cacheKey) {
                return cached
            }
            guard let sticker = await sticker(descriptor) else { return nil }
            return await Self.renderFirstFrame(sticker, cacheKey: cacheKey)
        }
        firstFrameTasks[key as String] = task
        let image = await task.value
        firstFrameTasks[key as String] = nil
        if let image {
            storeFirstFrame(image, for: descriptor, pixelSide: pixelSide)
        }
        return image
    }

    func storeFirstFrame(_ image: CGImage, for sticker: AwardSticker, pixelSide: Int) {
        firstFrameCache.setObject(image, forKey: Self.frameKey(sticker.id, pixelSide), cost: image.bytesPerRow * image.height)
    }

    @concurrent
    private nonisolated static func cachedFirstFrame(_ key: AwardStickerFrameCache.Key) async -> CGImage? {
        AwardStickerFrameCache.reader(for: key).flatMap { AwardStickerFrame.image(0, from: $0) }
    }

    @concurrent
    private nonisolated static func renderFirstFrame(_ sticker: Sticker, cacheKey: AwardStickerFrameCache.Key) async -> CGImage? {
        let source: AwardStickerFrameSource? = AwardStickerFrameCache.reader(for: cacheKey)
            ?? AwardStickerAnimation(json: sticker.json, pixelSide: cacheKey.pixelSide)
        return source.flatMap { AwardStickerFrame.image(0, from: $0) }
    }

    func frameSource(for descriptor: AwardSticker, pixelSide: Int, isUrgent: Bool) async -> AwardStickerFrameSource? {
        let key = AwardStickerFrameCache.Key(stickerID: descriptor.id, pixelSide: pixelSide)
        if let reader = await Self.openReader(key) {
            cachedKeys.insert(key)
            markUsed(key)
            return reader
        }
        guard let sticker = await sticker(descriptor) else { return nil }
        let source = await Self.openSource(sticker, key: key)
        if source is AwardStickerFrameCache.Reader {
            cachedKeys.insert(key)
            markUsed(key)
        } else if source != nil {
            cachedKeys.remove(key)
            scheduleFill(sticker, key: key, isUrgent: isUrgent)
        }
        return source
    }

    func cachedFrameSource(for key: AwardStickerFrameCache.Key) async -> AwardStickerFrameCache.Reader? {
        await Self.openReader(key)
    }

    @concurrent
    private nonisolated static func openReader(_ key: AwardStickerFrameCache.Key) async -> AwardStickerFrameCache.Reader? {
        AwardStickerFrameCache.reader(for: key)
    }

    @concurrent
    private nonisolated static func openSource(_ sticker: Sticker, key: AwardStickerFrameCache.Key) async -> AwardStickerFrameSource? {
        if let reader = AwardStickerFrameCache.reader(for: key) {
            return reader
        }
        guard let animation = AwardStickerAnimation(json: sticker.json, pixelSide: key.pixelSide) else {
            print("[AwardStickerLibrary] rlottie не разобрал стикер \(sticker.id.prefix(12))")
            return nil
        }
        return animation
    }

    private func markUsed(_ key: AwardStickerFrameCache.Key) {
        guard markedKeys.insert(key).inserted else { return }
        Task.detached(priority: .utility) {
            AwardStickerFrameCache.markUsed(key)
        }
    }

    private struct FillRequest {
        let sticker: Sticker
        let key: AwardStickerFrameCache.Key
        var isUrgent: Bool
    }

    private func scheduleFill(_ sticker: Sticker, key: AwardStickerFrameCache.Key, isUrgent: Bool) {
        guard !cachedKeys.contains(key), fillingKey != key else { return }
        if let index = fillQueue.firstIndex(where: { $0.key == key }) {
            fillQueue[index].isUrgent = fillQueue[index].isUrgent || isUrgent
            return
        }
        fillQueue.append(FillRequest(sticker: sticker, key: key, isUrgent: isUrgent))
        runNextFill()
    }

    private func runNextFill() {
        guard fillingKey == nil, !fillQueue.isEmpty else { return }
        let request = fillQueue.remove(at: fillQueue.firstIndex(where: \.isUrgent) ?? 0)
        fillingKey = request.key
        Task {
            let filled = await Self.fillCache(
                request.sticker,
                key: request.key,
                qos: request.isUrgent ? .userInitiated : .utility
            )
            fillingKey = nil
            if filled {
                cachedKeys.insert(request.key)
                markedKeys.insert(request.key)
                NotificationCenter.default.post(
                    name: Self.frameCacheDidFill,
                    object: self,
                    userInfo: [Self.filledKey: request.key]
                )
            }
            runNextFill()
        }
    }

    @concurrent
    private nonisolated static func fillCache(
        _ sticker: Sticker,
        key: AwardStickerFrameCache.Key,
        qos: DispatchQoS.QoSClass
    ) async -> Bool {
        if AwardStickerFrameCache.reader(for: key) != nil {
            return true
        }
        guard let probe = AwardStickerAnimation(json: sticker.json, pixelSide: key.pixelSide) else { return false }
        let frameCount = probe.frameCount
        let frameRate = probe.frameRate
        let workers = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount - 2))

        let frames = await withCheckedContinuation { (continuation: CheckedContinuation<[Data]?, Never>) in
            DispatchQueue.global(qos: qos).async {
                let collector = CompressedFrames(count: frameCount)
                DispatchQueue.concurrentPerform(iterations: workers) { worker in
                    guard let animation = worker == 0
                        ? probe
                        : AwardStickerAnimation(json: sticker.json, pixelSide: key.pixelSide)
                    else {
                        collector.fail()
                        return
                    }
                    let length = AwardStickerFrame.byteCount(key.pixelSide)
                    let buffer = UnsafeMutableRawPointer.allocate(byteCount: length, alignment: 16)
                    let scratch = UnsafeMutablePointer<UInt8>.allocate(capacity: length)
                    defer {
                        buffer.deallocate()
                        scratch.deallocate()
                    }
                    for index in stride(from: worker, to: frameCount, by: workers) {
                        guard animation.drawFrame(index, into: buffer) else {
                            collector.fail()
                            return
                        }
                        collector.set(index, AwardStickerFrameCache.compressFrame(buffer, pixelSide: key.pixelSide, scratch: scratch))
                    }
                }
                continuation.resume(returning: collector.result())
            }
        }
        guard let frames else { return false }

        do {
            let writer = try AwardStickerFrameCache.Writer(key: key, frameCount: frameCount, frameRate: frameRate)
            for frame in frames {
                try writer.append(compressedFrame: frame)
            }
            try writer.finish()
            return true
        } catch {
            print("[AwardStickerLibrary] Кэш кадров \(key.fileName) не записан: \(error)")
            return false
        }
    }

    nonisolated static func scheduleCacheEviction() {
        Task.detached(priority: .background) {
            let removedStickers = AwardStickerStore.evict()
            if removedStickers > 0 {
                print("[AwardStickerLibrary] Удалено давно не показанных стикеров: \(removedStickers)")
            }
            let result = AwardStickerFrameCache.evict()
            if result.removedFiles > 0 {
                print("[AwardStickerLibrary] Из кэша кадров удалено \(result.removedFiles) файлов, \(result.removedBytes / 1024) КБ; осталось \(result.keptBytes / 1024) КБ")
            }
        }
    }

    private nonisolated static func frameKey(_ stickerID: String, _ pixelSide: Int) -> NSString {
        "\(stickerID)@\(pixelSide)" as NSString
    }
}

private final class StickerBox {
    let sticker: AwardStickerLibrary.Sticker

    init(_ sticker: AwardStickerLibrary.Sticker) {
        self.sticker = sticker
    }
}

private nonisolated final class CompressedFrames: @unchecked Sendable {
    private let lock = NSLock()
    private var frames: [Data?]
    private var failed = false

    init(count: Int) {
        frames = Array(repeating: nil, count: count)
    }

    func set(_ index: Int, _ frame: Data) {
        lock.withLock { frames[index] = frame }
    }

    func fail() {
        lock.withLock { failed = true }
    }

    func result() -> [Data]? {
        lock.withLock {
            guard !failed else { return nil }
            let complete = frames.compactMap { $0 }
            return complete.count == frames.count ? complete : nil
        }
    }
}
