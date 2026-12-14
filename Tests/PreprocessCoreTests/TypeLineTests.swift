import XCTest
@testable import PreprocessCore

/// §15 Phase 1 — `card_types` is a parsed set (supertypes + subtypes stripped; Tribal → kindred).
final class TypeLineTests: XCTestCase {

    func testCardTypesNamedExamples() {
        XCTAssertEqual(TypeLine.cardTypes("Legendary Creature \u{2014} Goblin"), ["creature"])
        XCTAssertEqual(TypeLine.cardTypes("Artifact Creature \u{2014} Golem"), ["artifact", "creature"])
        XCTAssertEqual(TypeLine.cardTypes("Tribal Instant \u{2014} Arcane"), ["instant", "kindred"])
    }

    func testCardTypesMisc() {
        XCTAssertEqual(TypeLine.cardTypes("Instant"), ["instant"])
        XCTAssertEqual(TypeLine.cardTypes("Sorcery"), ["sorcery"])
        XCTAssertEqual(TypeLine.cardTypes("Basic Land \u{2014} Forest"), ["land"])
        XCTAssertEqual(TypeLine.cardTypes("Snow Land \u{2014} Forest"), ["land"])
        XCTAssertEqual(TypeLine.cardTypes("Token Creature \u{2014} Goblin"), ["creature"])
        XCTAssertEqual(TypeLine.cardTypes("Emblem"), ["emblem"])
        XCTAssertEqual(TypeLine.cardTypes("Enchantment \u{2014} Aura"), ["enchantment"])
        XCTAssertEqual(TypeLine.cardTypes("Legendary Planeswalker \u{2014} Jace"), ["planeswalker"])
        XCTAssertEqual(TypeLine.cardTypes(""), [])
        XCTAssertEqual(TypeLine.cardTypes(nil), [])
    }

    func testFrontFace() {
        XCTAssertEqual(TypeLine.frontFace("Creature \u{2014} Elemental // Land"), "Creature \u{2014} Elemental")
        XCTAssertEqual(TypeLine.frontFace("Instant"), "Instant")
        XCTAssertNil(TypeLine.frontFace(nil))
    }

    func testLandFlags() {
        XCTAssertTrue(TypeLine.isLand(["land"]))
        XCTAssertFalse(TypeLine.isLand(["creature"]))

        XCTAssertTrue(TypeLine.isBasicLand(faceTypeLine: "Basic Land \u{2014} Forest", cardTypes: ["land"]))
        XCTAssertTrue(TypeLine.isBasicLand(faceTypeLine: "Basic Snow Land \u{2014} Forest", cardTypes: ["land"]))
        XCTAssertFalse(TypeLine.isBasicLand(faceTypeLine: "Land", cardTypes: ["land"]), "Command Tower is nonbasic")
        XCTAssertFalse(TypeLine.isBasicLand(faceTypeLine: "Creature \u{2014} Elemental", cardTypes: ["creature"]))
    }
}
