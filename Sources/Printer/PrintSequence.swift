import Foundation
import Rendering

/// Tunable print parameters (DESIGN.md §7/§8). Energy = darkness (0x0000 light … 0xFFFF dark).
public struct PrintSettings: Sendable, Equatable {
    public var energy: UInt16
    public var speed: UInt8
    public var feedLines: UInt16

    public init(energy: UInt16 = 0x3000, speed: UInt8 = 0x20, feedLines: UInt16 = 40) {
        self.energy = energy; self.speed = speed; self.feedLines = feedLines
    }

    public static let `default` = PrintSettings()
}

/// The full ordered packet stream for one print job (DESIGN.md §7): init → bitmap rows → finalize. Pure →
/// golden byte-stream tested. Rows are split out so the service can gate them on `ae02` flow control.
public struct PrintSequence: Sendable, Equatable {
    public let initPackets: [[UInt8]]
    public let rowPackets: [[UInt8]]
    public let finalizePackets: [[UInt8]]

    public var allPackets: [[UInt8]] { initPackets + rowPackets + finalizePackets }
    public var flattened: [UInt8] { allPackets.flatMap { $0 } }
    public var rowCount: Int { rowPackets.count }

    /// Build the sequence for a 1-bit token, padded/cropped to the printer's row width and bit-reversed (§7).
    public static func build(_ bitmap: Bitmap1, settings: PrintSettings = .default,
                             model: PrinterModel = .mx06) -> PrintSequence {
        let targetBytesPerRow = model.widthPixels / 8
        let srcBytesPerRow = bitmap.bytesPerRow

        var rows: [[UInt8]] = []
        for y in 0..<bitmap.height {
            var row = [UInt8](repeating: 0, count: targetBytesPerRow)
            let base = y * srcBytesPerRow
            for i in 0..<min(targetBytesPerRow, srcBytesPerRow) {
                row[i] = Commander.bitReverse(bitmap.bytes[base + i])   // MX06 wants LSB-first
            }
            rows.append(row)
        }

        // Init: get device state → set DPI 200 → set speed + energy → update device → start lattice (§7).
        let initPackets: [[UInt8]] = [
            Commander.getDeviceState(),
            Commander.setDPI200(),
            Commander.setSpeed(settings.speed),
            Commander.setEnergy(settings.energy),
            Commander.applyEnergy(),
            Commander.updateDevice(),
            Commander.startLattice(),
        ]
        let rowPackets = rows.map { Commander.drawBitmapRow($0) }
        // Finalize: end lattice → feed paper → get device state.
        let finalizePackets: [[UInt8]] = [
            Commander.endLattice(),
            Commander.feedPaper(lines: settings.feedLines),
            Commander.getDeviceState(),
        ]
        return PrintSequence(initPackets: initPackets, rowPackets: rowPackets, finalizePackets: finalizePackets)
    }
}
