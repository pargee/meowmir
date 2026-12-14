import XCTest
@testable import CardDB
@testable import GameEngine
@testable import MeowmirApp

/// §15 Phase 6 — the CardStage state machine: roll → face-down → manual reveal → flip.
@available(iOS 17, macOS 14, *)
@MainActor
final class CardStageModelTests: XCTestCase {

    private func result(layout: String = "normal") -> GenerationResult {
        let card = Card(oracleID: "x", scryfallID: "s", name: "Card", manaValue: 1, manaCost: "{G}",
                        typeLine: "Creature", cardTypes: "creature", oracleText: "", power: "1",
                        toughness: "1", loyalty: nil, colors: "G", colorIdentity: "G", rarity: "common",
                        legalities: "{}", layout: layout, artCropURI: nil, imageURI: nil, isLand: false,
                        isBasicLand: false, isToken: false, rngEligible: true, banned: false)
        return GenerationResult(card: card, faceIndex: 0, manaValue: 1, annotation: .createToken)
    }

    func testReelStartsRollingUnlessReduceMotion() {
        XCTAssertEqual(CardStageModel(result: result(), faces: [], reduceMotion: false).phase, .rolling)
        XCTAssertEqual(CardStageModel(result: result(), faces: [], reduceMotion: true).phase, .faceDown)
    }

    func testSkipRollSettlesToFaceDown() {
        let s = CardStageModel(result: result(), faces: [], reduceMotion: false)
        s.skipRoll()
        XCTAssertEqual(s.phase, .faceDown)
    }

    func testRevealIsManualAndOnlyFromFaceDown() {
        let s = CardStageModel(result: result(), faces: [], reduceMotion: false)
        s.reveal()                       // while rolling → no-op (never auto-reveals)
        XCTAssertEqual(s.phase, .rolling)
        s.finishRoll()
        s.reveal()
        XCTAssertEqual(s.phase, .revealed)
        XCTAssertEqual(s.shownSide, .face(0))
    }

    func testFlipTransformDFC() {
        let faces = [
            CardFace(oracleID: "x", faceIndex: 0, name: "F", manaCost: "{G}", typeLine: "Creature",
                     cardTypes: "creature", oracleText: "", power: "1", toughness: "1", loyalty: nil,
                     artCropURI: nil, imageURI: nil),
            CardFace(oracleID: "x", faceIndex: 1, name: "B", manaCost: "", typeLine: "Creature",
                     cardTypes: "creature", oracleText: "", power: "3", toughness: "3", loyalty: nil,
                     artCropURI: nil, imageURI: nil),
        ]
        let s = CardStageModel(result: result(layout: "transform"), faces: faces, reduceMotion: true)
        s.reveal()
        XCTAssertEqual(s.shownSide, .face(0))
        s.flipCard()
        XCTAssertEqual(s.shownSide, .face(1))
    }
}
