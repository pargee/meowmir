import XCTest
@testable import Printer

/// §15 Phase 5 — packet framing, CRC8 (validated against the spec's flow-control reference packets),
/// and bit-reversal.
final class CommanderTests: XCTestCase {

    func testCRC8ReferenceVectors() {
        // From the spec's pause packet (… 0x10 0x70 …): crc8([0x10]) == 0x70; crc8([0x00]) == 0x00.
        XCTAssertEqual(Commander.crc8([0x10]), 0x70)
        XCTAssertEqual(Commander.crc8([0x00]), 0x00)
    }

    func testFlowControlPacketsAreInternallyConsistent() {
        // The CRC byte in each reference packet must match crc8 of its payload.
        XCTAssertEqual(Commander.crc8([0x10]), Commander.pausePacket[7])
        XCTAssertEqual(Commander.crc8([0x00]), Commander.resumePacket[7])
    }

    func testPacketFraming() {
        let p = Commander.packet(.feedPaper, [0x28, 0x00])
        XCTAssertEqual(Array(p.prefix(6)), [0x51, 0x78, 0xA1, 0x00, 0x02, 0x00])  // prefix,cmd,0x00,len_lo,len_hi
        XCTAssertEqual(Array(p[6..<8]), [0x28, 0x00])                              // payload
        XCTAssertEqual(p[8], Commander.crc8([0x28, 0x00]))                         // crc8(payload)
        XCTAssertEqual(p.last, 0xFF)                                              // suffix
    }

    func testBitReverse() {
        XCTAssertEqual(Commander.bitReverse(0x80), 0x01)
        XCTAssertEqual(Commander.bitReverse(0x01), 0x80)
        XCTAssertEqual(Commander.bitReverse(0xB0), 0x0D)   // 1011_0000 -> 0000_1101
        XCTAssertEqual(Commander.bitReverse(0xFF), 0xFF)
        XCTAssertEqual(Commander.bitReverse(0x00), 0x00)
    }

    func testCommandBytes() {
        XCTAssertEqual(Commander.getDeviceState()[2], 0xA3)
        XCTAssertEqual(Commander.setDPI200()[2], 0xA4)
        XCTAssertEqual(Commander.startLattice()[2], 0xA6)
        XCTAssertEqual(Commander.drawBitmapRow([0x01])[2], 0xA2)
        XCTAssertEqual(Commander.feedPaper(lines: 40)[2], 0xA1)
    }
}
