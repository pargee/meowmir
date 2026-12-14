import XCTest
@testable import PreprocessCore

/// §15 Phase 1 — X-spell rule and mana-value computation, incl. hybrid/twobrid/Phyrexian/snow edge tokens.
final class ManaCostTests: XCTestCase {

    func testTokenize() {
        XCTAssertEqual(ManaCost.tokens("{1}{U}{U}"), ["1", "U", "U"])
        XCTAssertEqual(ManaCost.tokens("{2/U}{G/W}{U/P}{S}"), ["2/U", "G/W", "U/P", "S"])
        XCTAssertEqual(ManaCost.tokens(""), [])
        XCTAssertEqual(ManaCost.tokens(nil), [])
    }

    func testManaValueBasic() {
        XCTAssertEqual(ManaCost.manaValue("{R}"), 1)
        XCTAssertEqual(ManaCost.manaValue("{1}{U}{U}"), 3)
        XCTAssertEqual(ManaCost.manaValue("{4}"), 4)
        XCTAssertEqual(ManaCost.manaValue("{15}"), 15)
        XCTAssertEqual(ManaCost.manaValue(""), 0)
        XCTAssertEqual(ManaCost.manaValue(nil), 0)
    }

    func testManaValueXSpells() {
        // X counts as 0 (matches Scryfall cmc).
        XCTAssertEqual(ManaCost.manaValue("{X}{R}"), 1, "Fireball = 1")
        XCTAssertEqual(ManaCost.manaValue("{X}"), 0)
        XCTAssertEqual(ManaCost.manaValue("{X}{X}"), 0)
        XCTAssertEqual(ManaCost.manaValue("{2}{X}{R}"), 3)
    }

    func testManaValueEdgeTokens() {
        XCTAssertEqual(ManaCost.manaValue("{G/W}"), 1, "hybrid = 1")
        XCTAssertEqual(ManaCost.manaValue("{2/U}"), 2, "twobrid = 2")
        XCTAssertEqual(ManaCost.manaValue("{U/P}"), 1, "Phyrexian = 1")
        XCTAssertEqual(ManaCost.manaValue("{S}"), 1, "snow = 1")
        XCTAssertEqual(ManaCost.manaValue("{C}"), 1, "colorless pip = 1")
        XCTAssertEqual(ManaCost.manaValue("{2/U}{2/U}{2/U}"), 6)
    }

    func testIsPureX() {
        XCTAssertTrue(ManaCost.isPureX("{X}"), "Endless One")
        XCTAssertTrue(ManaCost.isPureX("{X}{X}"), "Walking Ballista")
        XCTAssertFalse(ManaCost.isPureX("{X}{R}"), "Fireball is kept")
        XCTAssertFalse(ManaCost.isPureX("{X}{G}"))
        XCTAssertFalse(ManaCost.isPureX("{R}"))
        XCTAssertFalse(ManaCost.isPureX(""))
        XCTAssertFalse(ManaCost.isPureX(nil))
    }
}
