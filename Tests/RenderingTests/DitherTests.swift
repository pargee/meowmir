import XCTest
@testable import Rendering

/// §15 Phase 4 — the mixed pipeline: art dithered, text/line-art thresholded. Deterministic → golden PBM.
final class DitherTests: XCTestCase {

    private func flat(_ value: UInt8, _ w: Int = 16, _ h: Int = 16) -> Grayscale {
        Grayscale(width: w, height: h, fill: value)
    }

    private func gradient(_ w: Int, _ h: Int) -> Grayscale {
        var g = Grayscale(width: w, height: h)
        for y in 0..<h { for x in 0..<w { g.set(x, y, UInt8(x * 255 / max(1, w - 1))) } }
        return g
    }

    func testThresholdIsHardAndUniformOnFlatTone() {
        // Text path: a flat mid-tone thresholds uniformly — never a dither pattern.
        XCTAssertEqual(Dither.threshold(flat(120)).blackCount, 16 * 16, "below threshold → all black")
        XCTAssertEqual(Dither.threshold(flat(200)).blackCount, 0, "above threshold → all white")
    }

    func testDitherProducesPatternOnFlatTone() {
        // Art path: a flat mid-tone becomes a mixed pattern (tone via dots) — the opposite of threshold.
        let out = Dither.atkinson(flat(128))
        XCTAssertGreaterThan(out.blackCount, 0)
        XCTAssertLessThan(out.blackCount, 16 * 16, "dithered, not solid")
    }

    func testThresholdNeverDithersWhatDitherWould() {
        // The key §15 guarantee, side by side on identical input.
        let g = flat(128)
        XCTAssertTrue(Dither.threshold(g).blackCount == 0 || Dither.threshold(g).blackCount == 256)
        let d = Dither.atkinson(g).blackCount
        XCTAssertTrue(d > 0 && d < 256)
    }

    func testAtkinsonGolden() {
        Golden.assertBitmap(Dither.atkinson(gradient(64, 16)), "atkinson-gradient")
    }

    func testFloydSteinbergGolden() {
        Golden.assertBitmap(Dither.floydSteinberg(gradient(64, 16)), "fs-gradient")
    }

    func testThresholdGolden() {
        Golden.assertBitmap(Dither.threshold(gradient(64, 16)), "threshold-gradient")
    }

    func testDeterministic() {
        XCTAssertEqual(Dither.atkinson(gradient(40, 10)), Dither.atkinson(gradient(40, 10)))
    }
}
