import Foundation

/// Builds the MX06 (GB01/GT01-family) BLE protocol packets (DESIGN.md §7). Pure and deterministic →
/// golden byte-stream tested. Ported from the cat-printer reverse-engineering projects (ADR-0005); payload
/// magic numbers are best-effort ports to validate against hardware, but the framing/CRC are verified
/// against the spec's flow-control reference packets.
public enum Commander {

    // MARK: - Command bytes (DESIGN.md §7)
    public enum Cmd: UInt8 {
        case getDeviceState = 0xA3   // also "start printing"
        case setDPI = 0xA4
        case lattice = 0xA6          // start/end lattice (payload differs)
        case feedPaper = 0xA1
        case retractPaper = 0xA0
        case setSpeed = 0xBD
        case setEnergy = 0xAF
        case applyEnergy = 0xBE
        case drawBitmap = 0xA2
        case getDeviceInfo = 0xA8
        case updateDevice = 0xA9
    }

    public static let magicPrefix: [UInt8] = [0x51, 0x78]
    public static let suffix: UInt8 = 0xFF

    /// Known lattice control sequences (cat-printer reference).
    static let startLatticePayload: [UInt8] =
        [0xAA, 0x55, 0x17, 0x38, 0x44, 0x5F, 0x5F, 0x5F, 0x44, 0x38, 0x2C]
    static let endLatticePayload: [UInt8] =
        [0xAA, 0x55, 0x17, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x17]

    // MARK: - CRC8 (poly 0x07, init 0x00, no reflection)

    static let crc8Table: [UInt8] = {
        (0..<256).map { i -> UInt8 in
            var crc = UInt8(i)
            for _ in 0..<8 {
                crc = (crc & 0x80) != 0 ? (crc << 1) ^ 0x07 : (crc << 1)
            }
            return crc
        }
    }()

    public static func crc8(_ bytes: [UInt8]) -> UInt8 {
        var crc: UInt8 = 0
        for b in bytes { crc = crc8Table[Int(crc ^ b)] }
        return crc
    }

    // MARK: - Packet framing

    /// `0x51 0x78 [cmd] 0x00 [len_lo] [len_hi] [payload…] [crc8(payload)] 0xFF` (§7).
    public static func packet(_ cmd: Cmd, _ payload: [UInt8]) -> [UInt8] {
        var p = magicPrefix
        p.append(cmd.rawValue)
        p.append(0x00)
        p.append(UInt8(payload.count & 0xFF))
        p.append(UInt8((payload.count >> 8) & 0xFF))
        p.append(contentsOf: payload)
        p.append(crc8(payload))
        p.append(suffix)
        return p
    }

    // MARK: - Convenience commands

    public static func getDeviceState() -> [UInt8] { packet(.getDeviceState, [0x00]) }
    public static func getDeviceInfo() -> [UInt8] { packet(.getDeviceInfo, [0x00]) }
    public static func setDPI200() -> [UInt8] { packet(.setDPI, [0x32]) }       // 0x32 = 50 → 200 DPI mode
    public static func setSpeed(_ speed: UInt8) -> [UInt8] { packet(.setSpeed, [speed]) }
    public static func setEnergy(_ energy: UInt16) -> [UInt8] {
        packet(.setEnergy, [UInt8(energy & 0xFF), UInt8((energy >> 8) & 0xFF)])
    }
    public static func applyEnergy() -> [UInt8] { packet(.applyEnergy, [0x01]) }
    public static func updateDevice() -> [UInt8] { packet(.updateDevice, [0x00]) }
    public static func startLattice() -> [UInt8] { packet(.lattice, startLatticePayload) }
    public static func endLattice() -> [UInt8] { packet(.lattice, endLatticePayload) }
    public static func feedPaper(lines: UInt16) -> [UInt8] {
        packet(.feedPaper, [UInt8(lines & 0xFF), UInt8((lines >> 8) & 0xFF)])
    }
    public static func retractPaper(lines: UInt16) -> [UInt8] {
        packet(.retractPaper, [UInt8(lines & 0xFF), UInt8((lines >> 8) & 0xFF)])
    }
    public static func drawBitmapRow(_ rowBytes: [UInt8]) -> [UInt8] { packet(.drawBitmap, rowBytes) }

    // MARK: - Bit twiddling

    /// Reverse the bits of a byte — MX06 expects LSB-first rows (§7).
    public static func bitReverse(_ byte: UInt8) -> UInt8 {
        var b = byte
        b = (b & 0xF0) >> 4 | (b & 0x0F) << 4
        b = (b & 0xCC) >> 2 | (b & 0x33) << 2
        b = (b & 0xAA) >> 1 | (b & 0x55) << 1
        return b
    }

    // MARK: - Flow control reference packets (notifications FROM the printer, §7)

    public static let pausePacket: [UInt8] = [0x51, 0x78, 0xAE, 0x01, 0x01, 0x00, 0x10, 0x70, 0xFF]
    public static let resumePacket: [UInt8] = [0x51, 0x78, 0xAE, 0x01, 0x01, 0x00, 0x00, 0x00, 0xFF]
}
