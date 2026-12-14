import Foundation

/// Parsed device status from a get-device-state response (DESIGN.md §7). Flag bit positions are best-effort
/// ports (validate on hardware); the parsing structure and surfacing are what matter here.
public struct DeviceState: Equatable, Sendable {
    public var outOfPaper: Bool
    public var lowBattery: Bool
    public var overheated: Bool
    public var raw: [UInt8]

    static let outOfPaperMask: UInt8 = 0x01
    static let lowBatteryMask: UInt8 = 0x02
    static let overheatedMask: UInt8 = 0x04

    public init(outOfPaper: Bool, lowBattery: Bool, overheated: Bool, raw: [UInt8]) {
        self.outOfPaper = outOfPaper; self.lowBattery = lowBattery
        self.overheated = overheated; self.raw = raw
    }

    /// Interpret the status payload (the bytes between the length field and the CRC).
    public static func parse(payload: [UInt8]) -> DeviceState {
        let flags = payload.first ?? 0
        return DeviceState(
            outOfPaper: flags & outOfPaperMask != 0,
            lowBattery: flags & lowBatteryMask != 0,
            overheated: flags & overheatedMask != 0,
            raw: payload)
    }

    public var warnings: [PrinterWarning] {
        var w: [PrinterWarning] = []
        if outOfPaper { w.append(.outOfPaper) }
        if lowBattery { w.append(.lowBattery) }
        if overheated { w.append(.overheated) }
        return w
    }
}

public enum PrinterWarning: Equatable, Sendable { case outOfPaper, lowBattery, overheated }

/// A classified notification arriving on `ae02`.
public enum PrinterNotification: Equatable, Sendable {
    case pause
    case resume
    case deviceState(DeviceState)
    case unknown([UInt8])

    public static func classify(_ data: [UInt8]) -> PrinterNotification {
        if data == Commander.pausePacket { return .pause }
        if data == Commander.resumePacket { return .resume }
        // A get-device-state response: 0x51 0x78 0xA3 … [len_lo len_hi] payload crc 0xFF
        if data.count >= 8, data[0] == 0x51, data[1] == 0x78, data[2] == Commander.Cmd.getDeviceState.rawValue {
            let len = Int(data[4]) | (Int(data[5]) << 8)
            let start = 6
            let end = min(start + len, data.count - 2)
            if end >= start { return .deviceState(DeviceState.parse(payload: Array(data[start..<end]))) }
        }
        return .unknown(data)
    }
}
