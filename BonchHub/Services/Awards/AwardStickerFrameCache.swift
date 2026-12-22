import Compression
import Foundation

nonisolated enum AwardStickerFrameCache {
    static let maximumAge: TimeInterval = 2 * 24 * 60 * 60
    static let sizeLimit = 200 * 1024 * 1024

    struct Key: Hashable, Sendable {
        let stickerID: String
        let pixelSide: Int

        var fileName: String {
            let safeID = String(stickerID.unicodeScalars.filter { scalar in
                scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_")
            })
            return "\(safeID)-\(pixelSide).\(AwardStickerFrameCache.fileExtension)"
        }
    }

    static let fileExtension = "frames"
    private static let partialMarker = ".partial-"

    static var defaultDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AwardStickerFrames", isDirectory: true)
    }

    static func reader(for key: Key, in directory: URL = defaultDirectory) -> Reader? {
        Reader(url: directory.appendingPathComponent(key.fileName), expectedPixelSide: key.pixelSide)
    }

    static func markUsed(_ key: Key, in directory: URL = defaultDirectory, now: Date = Date()) {
        let url = directory.appendingPathComponent(key.fileName)
        try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: url.path)
    }

    private static let magic: UInt32 = 0x4653_5741
    private static let version: UInt16 = 1
    private static let headerSize = 16

    private enum Storage: UInt8 {
        case raw = 0
        case lzfse = 1
    }

    final class Reader: AwardStickerFrameSource, @unchecked Sendable {
        let pixelSide: Int
        let frameCount: Int
        let frameRate: Int
        private let data: Data
        private let offsets: [Int]

        init?(url: URL, expectedPixelSide: Int) {
            guard let data = try? Data(contentsOf: url, options: .alwaysMapped),
                  data.count >= AwardStickerFrameCache.headerSize,
                  data.readUInt32(at: 0) == AwardStickerFrameCache.magic,
                  data.readUInt16(at: 4) == AwardStickerFrameCache.version
            else { return nil }
            let side = Int(data.readUInt16(at: 6))
            let count = Int(data.readUInt16(at: 8))
            let rate = Int(data.readUInt16(at: 10))
            guard side == expectedPixelSide,
                  (1...AwardStickerAnimation.maximumFrameCount).contains(count),
                  rate >= 1
            else { return nil }

            let tableEnd = AwardStickerFrameCache.headerSize + (count + 1) * 4
            guard data.count >= tableEnd else { return nil }
            var offsets: [Int] = []
            offsets.reserveCapacity(count + 1)
            for index in 0...count {
                let offset = Int(data.readUInt32(at: AwardStickerFrameCache.headerSize + index * 4))
                guard offset >= (offsets.last.map { $0 + 1 } ?? tableEnd) else { return nil }
                offsets.append(offset)
            }
            guard offsets.last == data.count else { return nil }

            self.data = data
            self.offsets = offsets
            pixelSide = side
            frameCount = count
            frameRate = rate
        }

        func drawFrame(_ index: Int, into buffer: UnsafeMutableRawPointer) -> Bool {
            guard (0..<frameCount).contains(index) else { return false }
            let start = offsets[index]
            let end = offsets[index + 1]
            let length = AwardStickerFrame.byteCount(pixelSide)
            return data.withUnsafeBytes { bytes -> Bool in
                guard let base = bytes.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return false }
                let payload = base + start + 1
                let payloadCount = end - start - 1
                switch Storage(rawValue: base[start]) {
                case .raw:
                    guard payloadCount == length else { return false }
                    buffer.copyMemory(from: payload, byteCount: length)
                    return true
                case .lzfse:
                    let decoded = compression_decode_buffer(
                        buffer.assumingMemoryBound(to: UInt8.self), length,
                        payload, payloadCount,
                        nil, COMPRESSION_LZFSE
                    )
                    return decoded == length
                case nil:
                    return false
                }
            }
        }
    }

    final class Writer {
        private let finalURL: URL
        private let partialURL: URL
        private let handle: FileHandle
        private let pixelSide: Int
        private let frameCount: Int
        private var offsets: [UInt32] = []
        private var position: Int
        private let scratch: UnsafeMutablePointer<UInt8>
        private var isClosed = false

        init(key: Key, frameCount: Int, frameRate: Int, in directory: URL = AwardStickerFrameCache.defaultDirectory) throws {
            precondition((1...AwardStickerAnimation.maximumFrameCount).contains(frameCount))
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            finalURL = directory.appendingPathComponent(key.fileName)
            partialURL = directory.appendingPathComponent(key.fileName + AwardStickerFrameCache.partialMarker + UUID().uuidString)
            guard FileManager.default.createFile(atPath: partialURL.path, contents: nil) else {
                throw CocoaError(.fileWriteUnknown)
            }
            handle = try FileHandle(forWritingTo: partialURL)
            pixelSide = key.pixelSide
            self.frameCount = frameCount
            scratch = .allocate(capacity: AwardStickerFrame.byteCount(key.pixelSide))

            var header = Data(capacity: AwardStickerFrameCache.headerSize + (frameCount + 1) * 4)
            header.appendLittleEndian(AwardStickerFrameCache.magic)
            header.appendLittleEndian(AwardStickerFrameCache.version)
            header.appendLittleEndian(UInt16(key.pixelSide))
            header.appendLittleEndian(UInt16(frameCount))
            header.appendLittleEndian(UInt16(frameRate))
            header.appendLittleEndian(UInt32(0))
            header.append(Data(count: (frameCount + 1) * 4))
            try handle.write(contentsOf: header)
            position = header.count
        }

        deinit {
            cancel()
            scratch.deallocate()
        }

        func append(_ frame: UnsafeRawPointer) throws {
            try append(compressedFrame: AwardStickerFrameCache.compressFrame(frame, pixelSide: pixelSide, scratch: scratch))
        }

        func append(compressedFrame blob: Data) throws {
            precondition(offsets.count < frameCount, "лишний кадр")
            offsets.append(UInt32(position))
            try handle.write(contentsOf: blob)
            position += blob.count
            guard position <= Int(UInt32.max) else { throw CocoaError(.fileWriteOutOfSpace) }
        }

        func finish() throws {
            precondition(offsets.count == frameCount, "не все кадры записаны")
            var table = Data(capacity: (frameCount + 1) * 4)
            for offset in offsets + [UInt32(position)] {
                table.appendLittleEndian(offset)
            }
            try handle.seek(toOffset: UInt64(AwardStickerFrameCache.headerSize))
            try handle.write(contentsOf: table)
            try handle.close()
            isClosed = true
            guard rename(partialURL.path, finalURL.path) == 0 else {
                try? FileManager.default.removeItem(at: partialURL)
                throw CocoaError(.fileWriteUnknown)
            }
        }

        func cancel() {
            guard !isClosed else { return }
            isClosed = true
            try? handle.close()
            try? FileManager.default.removeItem(at: partialURL)
        }
    }

    static func compressFrame(_ frame: UnsafeRawPointer, pixelSide: Int, scratch: UnsafeMutablePointer<UInt8>) -> Data {
        let length = AwardStickerFrame.byteCount(pixelSide)
        let compressed = compression_encode_buffer(
            scratch, length,
            frame.assumingMemoryBound(to: UInt8.self), length,
            nil, COMPRESSION_LZFSE
        )
        var blob = Data(capacity: 1 + (compressed > 0 ? compressed : length))
        if compressed > 0 {
            blob.append(Storage.lzfse.rawValue)
            blob.append(scratch, count: compressed)
        } else {
            blob.append(Storage.raw.rawValue)
            blob.append(frame.assumingMemoryBound(to: UInt8.self), count: length)
        }
        return blob
    }

    struct EvictionResult: Equatable, Sendable {
        var removedFiles = 0
        var removedBytes = 0
        var keptBytes = 0
    }

    @discardableResult
    static func evict(
        in directory: URL = defaultDirectory,
        now: Date = Date(),
        maximumAge: TimeInterval = maximumAge,
        sizeLimit: Int = sizeLimit
    ) -> EvictionResult {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .totalFileAllocatedSizeKey, .fileSizeKey, .isRegularFileKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else { return EvictionResult() }

        var result = EvictionResult()
        var kept: [(url: URL, date: Date, size: Int)] = []
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            let date = values.contentModificationDate ?? .distantPast
            let size = values.totalFileAllocatedSize ?? values.fileSize ?? 0
            let age = now.timeIntervalSince(date)
            let isPartial = url.lastPathComponent.contains(partialMarker)
            let expired = isPartial ? age > 60 * 60 : age > maximumAge
            if expired || (!isPartial && url.pathExtension != fileExtension) {
                if (try? FileManager.default.removeItem(at: url)) != nil {
                    result.removedFiles += 1
                    result.removedBytes += size
                }
            } else {
                kept.append((url, date, size))
            }
        }

        var total = kept.reduce(0) { $0 + $1.size }
        for file in kept.sorted(by: { $0.date < $1.date }) where total > sizeLimit {
            guard !file.url.lastPathComponent.contains(partialMarker),
                  (try? FileManager.default.removeItem(at: file.url)) != nil
            else { continue }
            total -= file.size
            result.removedFiles += 1
            result.removedBytes += file.size
        }
        result.keptBytes = total
        return result
    }
}

private nonisolated extension Data {
    func readUInt16(at offset: Int) -> UInt16 {
        withUnsafeBytes { UInt16(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt16.self)) }
    }

    func readUInt32(at offset: Int) -> UInt32 {
        withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
    }

    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
