import Foundation

/// Portable Bitmap (PBM, binary "P4") encode/decode — a tiny, dependency-free, deterministic format for the
/// committed golden images (DESIGN.md §15 Phase 4). bit 1 = black, MSB-first, matching ``Bitmap1``.
public enum PBM {
    public static func encode(_ bitmap: Bitmap1) -> Data {
        var data = Data("P4\n\(bitmap.width) \(bitmap.height)\n".utf8)
        data.append(contentsOf: bitmap.bytes)
        return data
    }

    public enum DecodeError: Error { case badHeader, truncated }

    public static func decode(_ data: Data) throws -> Bitmap1 {
        // Header: "P4\n<w> <h>\n" then raw packed bits.
        guard data.count > 3, data[data.startIndex] == UInt8(ascii: "P"),
              data[data.startIndex + 1] == UInt8(ascii: "4") else { throw DecodeError.badHeader }
        var i = data.startIndex + 2
        func skipWhitespace() { while i < data.endIndex, isSpace(data[i]) { i += 1 } }
        func readInt() throws -> Int {
            skipWhitespace()
            var n = 0, any = false
            while i < data.endIndex, data[i] >= UInt8(ascii: "0"), data[i] <= UInt8(ascii: "9") {
                n = n * 10 + Int(data[i] - UInt8(ascii: "0")); i += 1; any = true
            }
            guard any else { throw DecodeError.badHeader }
            return n
        }
        let w = try readInt()
        let h = try readInt()
        guard i < data.endIndex, isSpace(data[i]) else { throw DecodeError.badHeader }
        i += 1   // single whitespace after height
        let bpr = (w + 7) / 8
        let expected = bpr * h
        let pixels = Array(data[i...])
        guard pixels.count >= expected else { throw DecodeError.truncated }
        return Bitmap1(width: w, height: h, bytes: Array(pixels.prefix(expected)))
    }

    private static func isSpace(_ b: UInt8) -> Bool {
        b == UInt8(ascii: " ") || b == UInt8(ascii: "\n") || b == UInt8(ascii: "\t") || b == UInt8(ascii: "\r")
    }
}
