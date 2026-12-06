import Foundation
import Compression

/// LZ4 compression wrapper for sparse 256x256 tile blobs and delta-tile undo records.
public enum CompressionUtility {
    /// Prepends 8-byte little-endian uncompressed byte count before LZ4 payload.
    public static func compressLZ4(_ data: Data) throws -> Data {
        guard !data.isEmpty else { return Data() }

        let destinationBufferSize = data.count + 64
        var compressed = Data(count: destinationBufferSize)

        let compressedSize: Int = data.withUnsafeBytes { srcPtr in
            compressed.withUnsafeMutableBytes { dstPtr in
                guard let srcBase = srcPtr.baseAddress?.assumingMemoryBound(to: UInt8.self),
                      let dstBase = dstPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                    return 0
                }
                return compression_encode_buffer(
                    dstBase,
                    destinationBufferSize,
                    srcBase,
                    data.count,
                    nil,
                    COMPRESSION_LZ4
                )
            }
        }

        guard compressedSize > 0 else {
            throw StudioError.tileSerializationFailed("LZ4 compression returned 0 bytes.")
        }

        var header = UInt64(data.count).littleEndian
        var output = Data(bytes: &header, count: MemoryLayout<UInt64>.size)
        output.append(compressed.prefix(compressedSize))
        return output
    }

    public static func decompressLZ4(_ data: Data) throws -> Data {
        let headerSize = MemoryLayout<UInt64>.size
        guard data.count > headerSize else {
            throw StudioError.tileDeserializationFailed("Missing LZ4 length header.")
        }

        let uncompressedCount: Int = data.prefix(headerSize).withUnsafeBytes { ptr in
            Int(UInt64(littleEndian: ptr.load(as: UInt64.self)))
        }
        guard uncompressedCount > 0, uncompressedCount <= 64 * 1024 * 1024 else {
            throw StudioError.tileDeserializationFailed("Invalid uncompressed tile size: \(uncompressedCount)")
        }

        let payload = data.dropFirst(headerSize)
        var decompressed = Data(count: uncompressedCount)

        let resultSize: Int = payload.withUnsafeBytes { srcPtr in
            decompressed.withUnsafeMutableBytes { dstPtr in
                guard let srcBase = srcPtr.baseAddress?.assumingMemoryBound(to: UInt8.self),
                      let dstBase = dstPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                    return 0
                }
                return compression_decode_buffer(
                    dstBase,
                    uncompressedCount,
                    srcBase,
                    payload.count,
                    nil,
                    COMPRESSION_LZ4
                )
            }
        }

        guard resultSize == uncompressedCount else {
            throw StudioError.tileDeserializationFailed("Decoded \(resultSize) bytes, expected \(uncompressedCount).")
        }
        return decompressed
    }
}
