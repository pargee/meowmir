import XCTest
@testable import CardDB
@testable import Rendering

/// §15 Phase 4 — on-screen card supports the reveal → flip interaction (back / other face).
final class FlipStateTests: XCTestCase {

    func testStartsFaceDown() {
        let s = FlipState(faceCount: 1, isDoubleFaced: false)
        XCTAssertEqual(s.stage, .faceDown)
        XCTAssertEqual(s.side, .cardBack)
    }

    func testRevealShowsFront() {
        let s = FlipState(faceCount: 1, isDoubleFaced: false)
        s.reveal()
        XCTAssertEqual(s.stage, .revealed)
        XCTAssertEqual(s.side, .face(0))
    }

    func testFlipBeforeRevealIsNoOp() {
        let s = FlipState(faceCount: 2, isDoubleFaced: true)
        s.flip()
        XCTAssertEqual(s.stage, .faceDown)
        XCTAssertEqual(s.side, .cardBack)
    }

    func testSingleFacedFlipsFaceToBack() {
        let s = FlipState(faceCount: 1, isDoubleFaced: false)
        s.reveal()
        s.flip()
        XCTAssertEqual(s.side, .cardBack, "single-faced flip = our card back")
        s.flip()
        XCTAssertEqual(s.side, .face(0))
    }

    func testDoubleFacedFlipsBetweenFaces() {
        let s = FlipState(faceCount: 2, isDoubleFaced: true)
        s.reveal()
        s.flip()
        XCTAssertEqual(s.side, .face(1), "DFC flip = other face")
        s.flip()
        XCTAssertEqual(s.side, .face(0))
    }

    func testBuildsDFCFromCardLayout() {
        let transform = FlipState(card: TestCards.card(name: "Werewolf", layout: "transform"), faceCount: 2)
        transform.reveal(); transform.flip()
        XCTAssertEqual(transform.side, .face(1))

        let normal = FlipState(card: TestCards.card(name: "Bear", layout: "normal"), faceCount: 1)
        normal.reveal(); normal.flip()
        XCTAssertEqual(normal.side, .cardBack)
    }
}
