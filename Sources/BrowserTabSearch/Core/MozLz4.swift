import Foundation
import Compression

/// Mozilla's jsonlz4 container, used by Firefox for session-store files:
/// 8-byte magic "mozLz40\0", 4-byte little-endian uncompressed size, then a
/// raw LZ4 block (no frame header — Compression's LZ4_RAW).
enum MozLz4 {
    struct DecodeError: Error {}

    static let magic = Data("mozLz40\0".utf8)

    static func decode(_ data: Data) throws -> Data {
        guard data.count > 12, data.prefix(8) == magic else { throw DecodeError() }
        let size = Int(UInt32(littleEndian: data.subdata(in: 8..<12).withUnsafeBytes { $0.load(as: UInt32.self) }))
        guard size > 0 else { return Data() }
        let payload = [UInt8](data.dropFirst(12))
        var decoded = [UInt8](repeating: 0, count: size)
        let written = compression_decode_buffer(&decoded, size, payload, payload.count, nil, COMPRESSION_LZ4_RAW)
        guard written == size else { throw DecodeError() }
        return Data(decoded)
    }
}
