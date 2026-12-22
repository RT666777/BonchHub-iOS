import Foundation
import zlib

nonisolated enum TGSDecoder {
    enum DecodingError: Error {
        case corrupted
        case tooLarge
    }

    static let maximumDecodedSize = 8 * 1024 * 1024

    static func jsonData(from data: Data) throws -> Data {
        guard data.count >= 2, data[data.startIndex] == 0x1F, data[data.startIndex + 1] == 0x8B else {
            return data
        }
        return try gunzip(data)
    }

    private static func gunzip(_ data: Data) throws -> Data {
        var stream = z_stream()
        guard inflateInit2_(&stream, 16 + MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw DecodingError.corrupted
        }
        defer { inflateEnd(&stream) }

        let chunkSize = 64 * 1024
        var output = Data()
        var buffer = [UInt8](repeating: 0, count: chunkSize)
        var status = Z_OK

        try data.withUnsafeBytes { (input: UnsafeRawBufferPointer) in
            guard let base = input.bindMemory(to: Bytef.self).baseAddress else {
                throw DecodingError.corrupted
            }
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(input.count)

            repeat {
                let produced = buffer.withUnsafeMutableBufferPointer { out -> Int in
                    stream.next_out = out.baseAddress
                    stream.avail_out = uInt(chunkSize)
                    status = inflate(&stream, Z_NO_FLUSH)
                    return chunkSize - Int(stream.avail_out)
                }
                guard status == Z_OK || status == Z_STREAM_END else {
                    throw DecodingError.corrupted
                }
                output.append(contentsOf: buffer[0..<produced])
                guard output.count <= maximumDecodedSize else {
                    throw DecodingError.tooLarge
                }
            } while status == Z_OK
        }
        return output
    }
}
