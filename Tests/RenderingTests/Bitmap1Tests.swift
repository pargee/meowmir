import XCTest
@testable import Rendering

final class Bitmap1Tests: XCTestCase {
    func testSetGetAndBounds() {
        var b = Bitmap1(width: 10, height: 5)
        XCTAssertFalse(b.pixel(3, 3))
        b.set(3, 3, true)
        XCTAssertTrue(b.pixel(3, 3))
        XCTAssertEqual(b.blackCount, 1)
        b.set(-1, 0, true)          // out of bounds — ignored
        b.set(100, 0, true)
        XCTAssertEqual(b.blackCount, 1)
    }

    func testBytesPacking() {
        var b = Bitmap1(width: 9, height: 1)   // 2 bytes/row
        XCTAssertEqual(b.bytesPerRow, 2)
        b.set(0, 0, true)   // MSB of byte 0
        b.set(8, 0, true)   // MSB of byte 1
        XCTAssertEqual(b.bytes[0], 0x80)
        XCTAssertEqual(b.bytes[1], 0x80)
    }

    func testRotated180() {
        var b = Bitmap1(width: 3, height: 2)
        b.set(0, 0, true)
        let r = b.rotated180()
        XCTAssertTrue(r.pixel(2, 1))
        XCTAssertFalse(r.pixel(0, 0))
    }

    func testDrawAndCrop() {
        var dst = Bitmap1(width: 8, height: 8)
        var src = Bitmap1(width: 2, height: 2)
        src.set(0, 0, true); src.set(1, 1, true)
        dst.draw(src, at: 3, 3)
        XCTAssertTrue(dst.pixel(3, 3))
        XCTAssertTrue(dst.pixel(4, 4))
        let c = dst.crop(x: 3, y: 3, width: 2, height: 2)
        XCTAssertEqual(c, src)
    }

    func testPBMRoundTrip() throws {
        var b = Bitmap1(width: 13, height: 7)
        for i in 0..<7 { b.set(i, i, true) }
        b.set(12, 6, true)
        let data = PBM.encode(b)
        let decoded = try PBM.decode(data)
        XCTAssertEqual(decoded, b)
    }
}
