import Foundation
import Rendering

/// MXW01 / V5X-family BLE protocol (DESIGN.md §7) — a newer cat-printer protocol, distinct from the
/// MX06/GB01 family in `Commander`. Control commands are framed and written to `ae01` (service `ae30`); raw
/// 1-bpp image rows stream **unframed** to a separate `ae03` data characteristic; `ae02` carries status +
/// completion notifications.
///
/// Frame: `0x22 0x21 [cmd] 0x00 [len_lo] [len_hi] [payload…] [crc8(payload)] 0xFF` (CRC-8 poly 0x07 / init
/// 0x00, shared with `Commander`). Opcodes & sequence per the cat-printer reverse-engineering work
/// (dropalltables / jeremy46231 / MaikelChan-CatPrinterBLE): get-version → get-status → **set intensity** →
/// print(line count) → stream rows → data-flush → wait for completion. Intensity is the print-head heat
/// (0–100); sending 0 prints nothing.
public enum MXW01 {
    public static let header: [UInt8] = [0x22, 0x21]
    public static let terminator: UInt8 = 0xFF
    public static let bytesPerRow = 48            // 384 px / 8
    public static let defaultIntensity: UInt8 = 60

    public enum Cmd: UInt8 {
        case getStatus     = 0xA1
        case intensity     = 0xA2   // print-head heat, payload = [0…100]
        case print         = 0xA9   // payload = [lines_lo, lines_hi, 0x30, mode]
        case printComplete = 0xAA   // completion notification (from printer)
        case dataFlush     = 0xAD   // end of image data → triggers completion
        case getVersion    = 0xB1
    }

    /// `0x22 0x21 cmd 0x00 len_lo len_hi payload crc8(payload) 0xFF`.
    public static func frame(_ cmd: Cmd, _ payload: [UInt8]) -> [UInt8] {
        var p = header
        p.append(cmd.rawValue)
        p.append(0x00)
        p.append(UInt8(payload.count & 0xFF))
        p.append(UInt8((payload.count >> 8) & 0xFF))
        p.append(contentsOf: payload)
        p.append(Commander.crc8(payload))         // same CRC-8 as the MX06 family
        p.append(terminator)
        return p
    }

    public static func getVersion() -> [UInt8] { frame(.getVersion, [0x00]) }
    public static func getStatus() -> [UInt8] { frame(.getStatus, [0x00]) }
    public static func setIntensity(_ value: UInt8) -> [UInt8] { frame(.intensity, [min(value, 100)]) }
    public static func dataFlush() -> [UInt8] { frame(.dataFlush, [0x00]) }

    /// A9: line count (little-endian 16-bit), then a fixed `0x30` and the print mode (0 = monochrome 1bpp).
    public static func printRequest(lines: Int, mode: UInt8 = 0x00) -> [UInt8] {
        let n = UInt16(truncatingIfNeeded: lines)
        return frame(.print, [UInt8(n & 0xFF), UInt8(n >> 8), 0x30, mode])
    }

    /// 1-bpp rows cropped/padded to 48 bytes, LSB-first (bit 0 = leftmost pixel), black = set bit — same bit
    /// order as MX06, so we reuse `Commander.bitReverse`.
    public static func encodeRows(_ bitmap: Bitmap1) -> [[UInt8]] {
        let src = bitmap.bytesPerRow
        return (0..<bitmap.height).map { y in
            var row = [UInt8](repeating: 0, count: bytesPerRow)
            let base = y * src
            for i in 0..<min(bytesPerRow, src) {
                row[i] = Commander.bitReverse(bitmap.bytes[base + i])
            }
            return row
        }
    }

    /// The command byte of an incoming notification frame (status / completion gating); nil if not an MXW01
    /// frame (`0x22 0x21 …`).
    public static func notificationCommand(_ data: [UInt8]) -> UInt8? {
        guard data.count >= 3, data[0] == header[0], data[1] == header[1] else { return nil }
        return data[2]
    }
}
