import XCTest
@testable import Rendering

/// §15 Phase 4 — mana parsing covers numerals, WUBRG, {C}, {X}, hybrid, twobrid, Phyrexian, snow; both
/// symbol and text modes, including inline symbols in oracle text.
final class ManaSymbolTests: XCTestCase {

    func testParseCost() {
        XCTAssertEqual(ManaToken.parseCost("{1}{U}{U}"),
                       [.generic(1), .color("U"), .color("U")])
        XCTAssertEqual(ManaToken.parseCost("{X}{R}"), [.variable("X"), .color("R")])
        XCTAssertEqual(ManaToken.parseCost("{G/W}{2/U}{U/P}{S}{C}"),
                       [.hybrid(["G", "W"]), .hybrid(["2", "U"]), .hybrid(["U", "P"]), .snow, .colorless])
    }

    func testShorthand() {
        XCTAssertEqual(ManaToken.parseCost("{1}{U}{U}").map(\.shorthand).joined(), "1UU")
        XCTAssertEqual(ManaToken.hybrid(["G", "W"]).shorthand, "G/W")
        XCTAssertEqual(ManaToken.hybrid(["U", "P"]).shorthand, "U/P")
        XCTAssertEqual(ManaToken.variable("X").shorthand, "X")
        XCTAssertEqual(ManaToken.snow.shorthand, "S")
        XCTAssertEqual(ManaToken.colorless.shorthand, "C")
        XCTAssertEqual(ManaToken.tap.shorthand, "T")
    }

    func testInlineRunsInOracleText() {
        let runs = TextRun.parse("{T}, {2}{R}: deal damage")
        XCTAssertEqual(runs, [
            .symbol(.tap), .text(", "), .symbol(.generic(2)), .symbol(.color("R")), .text(": deal damage"),
        ])
        // Text mode flattens to shorthand.
        XCTAssertEqual(TextRun.flattenToText(runs), "T, 2R: deal damage")
    }

    func testFlattenTapAddMana() {
        XCTAssertEqual(TextRun.flattenToText(TextRun.parse("{T}: Add {G}.")), "T: Add G.")
    }

    func testEmptyAndPlainText() {
        XCTAssertEqual(ManaToken.parseCost(""), [])
        XCTAssertEqual(TextRun.parse("no symbols"), [.text("no symbols")])
    }
}
