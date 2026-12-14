import Foundation
#if canImport(Compression)
import Compression
#endif

/// Minimal gzip (RFC 1952) decompression.
///
/// Scryfall's bulk downloads are `.jsonl.gz` files served as `application/gzip` with no `Content-Encoding`,
/// so URLSession hands them over still compressed and we have to unwrap them ourselves.
///
/// Apple's `COMPRESSION_ZLIB` is *raw* DEFLATE despite the name — it doesn't understand the gzip container —
/// so the header and trailer are stripped by hand and only the DEFLATE stream is handed to it.
public enum Gzip {

    public enum GzipError: Error, CustomStringConvertible {
        case notGzip
        case truncatedHeader
        case inflateFailed
        case unsupportedPlatform

        public var description: String {
            switch self {
            case .notGzip: return "not a gzip payload (bad magic)"
            case .truncatedHeader: return "gzip header is truncated"
            case .inflateFailed: return "gzip stream could not be inflated"
            case .unsupportedPlatform: return "gzip decompression needs Apple's Compression framework"
            }
        }
    }

    /// True if `data` starts with the gzip magic number.
    public static func isGzipped(_ data: Data) -> Bool {
        data.count >= 2 && data[data.startIndex] == 0x1f && data[data.startIndex + 1] == 0x8b
    }

    /// Inflate into `onChunk` a megabyte at a time rather than returning one big `Data`.
    ///
    /// The oracle export is ~23 MB compressed and ~193 MB inflated. Materialising that — and then an array
    /// of every decoded card on top of it — is fine on a desktop and a good way to get jetsammed on a phone,
    /// so the on-device rebuild consumes it in pieces.
    public static func decompress(_ data: Data, onChunk: (Data) throws -> Void) throws {
        #if canImport(Compression)
        try inflateRaw(try deflateBody(of: data), onChunk: onChunk)
        #else
        throw GzipError.unsupportedPlatform
        #endif
    }

    /// Whole-payload convenience, for callers that already hold the file in memory anyway.
    public static func decompress(_ data: Data) throws -> Data {
        #if canImport(Compression)
        var output = Data()
        output.reserveCapacity(max(uncompressedSizeHint(of: data), 1 << 20))
        try decompress(data) { output.append($0) }
        return output
        #else
        throw GzipError.unsupportedPlatform
        #endif
    }

    #if canImport(Compression)

    /// Strip the RFC 1952 header and trailer, leaving the bare DEFLATE stream.
    private static func deflateBody(of data: Data) throws -> Data {
        let bytes = [UInt8](data)
        // 10-byte fixed header + at least an 8-byte trailer.
        guard bytes.count > 18, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 8 else {
            throw GzipError.notGzip
        }
        let flags = bytes[3]
        var cursor = 10

        if flags & 0x04 != 0 {                        // FEXTRA: 2-byte length, then that many bytes
            guard cursor + 1 < bytes.count else { throw GzipError.truncatedHeader }
            cursor += 2 + (Int(bytes[cursor]) | Int(bytes[cursor + 1]) << 8)
        }
        if flags & 0x08 != 0 {                        // FNAME: NUL-terminated
            while cursor < bytes.count, bytes[cursor] != 0 { cursor += 1 }
            cursor += 1
        }
        if flags & 0x10 != 0 {                        // FCOMMENT: NUL-terminated
            while cursor < bytes.count, bytes[cursor] != 0 { cursor += 1 }
            cursor += 1
        }
        if flags & 0x02 != 0 { cursor += 2 }          // FHCRC

        guard cursor < bytes.count - 8 else { throw GzipError.truncatedHeader }
        return data.subdata(in: (data.startIndex + cursor)..<(data.endIndex - 8))
    }

    /// ISIZE — the last 4 bytes, little-endian — is the uncompressed size mod 2^32.
    private static func uncompressedSizeHint(of data: Data) -> Int {
        let bytes = [UInt8](data.suffix(4))
        guard bytes.count == 4 else { return 0 }
        return Int(UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24)
    }

    private static func inflateRaw(_ input: Data, onChunk: (Data) throws -> Void) throws {
        let bufferSize = 1 << 20
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }

        var stream = compression_stream(dst_ptr: buffer, dst_size: bufferSize,
                                        src_ptr: buffer, src_size: 0, state: nil)
        guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
                == COMPRESSION_STATUS_OK else { throw GzipError.inflateFailed }
        defer { compression_stream_destroy(&stream) }

        try input.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else {
                throw GzipError.inflateFailed
            }
            stream.src_ptr = base
            stream.src_size = input.count

            var status = COMPRESSION_STATUS_OK
            repeat {
                stream.dst_ptr = buffer
                stream.dst_size = bufferSize
                status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                switch status {
                case COMPRESSION_STATUS_OK, COMPRESSION_STATUS_END:
                    let produced = bufferSize - stream.dst_size
                    if produced > 0 {
                        try onChunk(Data(bytesNoCopy: buffer, count: produced, deallocator: .none))
                    }
                default:
                    throw GzipError.inflateFailed
                }
            } while status == COMPRESSION_STATUS_OK
        }
    }
    #endif
}
