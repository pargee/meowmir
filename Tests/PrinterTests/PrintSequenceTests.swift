import XCTest
@testable import Printer
@testable import Rendering

/// §15 Phase 5 — the full print sequence (init → bit-reversed 48-byte rows → finalize), with a committed
/// golden byte stream that freezes the order/contents.
final class PrintSequenceTests: XCTestCase {

    private func smallBitmap() -> Bitmap1 {
        var b = Bitmap1(width: 16, height: 3)   // 2 bytes/row
        b.set(0, 0, true)    // row 0: MSB of byte 0
        b.set(15, 1, true)   // row 1: LSB of byte 1
        b.set(7, 2, true)    // row 2: LSB of byte 0
        return b
    }

    func testSequenceStructure() {
        let seq = PrintSequence.build(smallBitmap())
        XCTAssertEqual(seq.initPackets.count, 7)      // state, dpi, speed, energy, applyEnergy, update, startLattice
        XCTAssertEqual(seq.rowCount, 3)
        XCTAssertEqual(seq.finalizePackets.count, 3)  // endLattice, feed, state
        XCTAssertEqual(seq.initPackets.first?[2], 0xA3)
        XCTAssertEqual(seq.finalizePackets.last?[2], 0xA3)
    }

    func test384WidthGives48ByteRows() {
        let b = Bitmap1(width: 384, height: 2)
        let seq = PrintSequence.build(b, settings: .default, model: .mx06)
        // drawBitmap packet = prefix(6) + 48 payload + crc + suffix = 56 bytes; payload length field = 48.
        let row = seq.rowPackets[0]
        XCTAssertEqual(row[4], 48)             // len_lo
        XCTAssertEqual(row.count, 6 + 48 + 2)
    }

    func testRowsAreBitReversed() {
        var b = Bitmap1(width: 16, height: 1)
        b.set(0, 0, true)                      // byte0 = 0x80 → bit-reversed 0x01
        let seq = PrintSequence.build(b)
        XCTAssertEqual(seq.rowPackets[0][6], 0x01)   // first payload byte
    }

    func testEnergyAndSpeedApplied() {
        let seq = PrintSequence.build(smallBitmap(), settings: PrintSettings(energy: 0xBEEF, speed: 0x55))
        let energyPacket = seq.initPackets.first { $0[2] == 0xAF }!
        XCTAssertEqual(Array(energyPacket[6..<8]), [0xEF, 0xBE])   // little-endian energy
        let speedPacket = seq.initPackets.first { $0[2] == 0xBD }!
        XCTAssertEqual(speedPacket[6], 0x55)
    }

    func testFullStreamGolden() {
        let hex = PrintSequence.build(smallBitmap()).flattened.map { String(format: "%02x", $0) }.joined()
        PrinterGolden.assertText(hex, "small-bitmap-stream")
    }
}
