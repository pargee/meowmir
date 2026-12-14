import XCTest
@testable import PreprocessCore

/// §15 Phase 1 — the full transform from Scryfall JSON to slim records, asserted on named-card examples.
final class CardTransformerTests: XCTestCase {

    private var byOracle: [String: TransformResult] = [:]
    private var diag = CardTransformer.Diagnostics()

    override func setUpWithError() throws {
        let cards = try Fixtures.decodedCards()
        let (results, d) = CardTransformer.transformAll(cards)
        diag = d
        byOracle = Dictionary(uniqueKeysWithValues: results.map { ($0.card.oracleID, $0) })
    }

    private func card(_ id: String) throws -> SlimCard {
        try XCTUnwrap(byOracle[id]?.card, "missing \(id)")
    }
    private func result(_ id: String) throws -> TransformResult {
        try XCTUnwrap(byOracle[id], "missing \(id)")
    }

    // One row per oracle_id — the duplicate Lightning Bolt collapses to a single row.
    func testDedupOneRowPerOracle() throws {
        XCTAssertEqual(diag.inputCount, 19)
        XCTAssertEqual(diag.emitted, 18)
        XCTAssertEqual(byOracle.count, 18)
        XCTAssertNotNil(byOracle["oracle-lightning-bolt"])
    }

    func testLightningBolt() throws {
        let c = try card("oracle-lightning-bolt")
        XCTAssertEqual(c.manaValue, 1)
        XCTAssertEqual(c.cardTypes, ["instant"])
        XCTAssertTrue(c.rngEligible)
        XCTAssertEqual(c.colors, "R")
        // legalities: not_legal dropped, others kept (sorted JSON).
        XCTAssertTrue(c.legalities.contains("\"modern\":\"legal\""))
        XCTAssertFalse(c.legalities.contains("standard"), "not_legal entries are dropped")
    }

    // X-spell rule.
    func testEndlessOneAndBallistaExcluded() throws {
        let eo = try card("oracle-endless-one")
        XCTAssertFalse(eo.rngEligible, "pure {X} excluded from RNG")
        XCTAssertEqual(eo.manaValue, 0)

        let wb = try card("oracle-walking-ballista")
        XCTAssertFalse(wb.rngEligible, "pure {X}{X} excluded from RNG")
        XCTAssertEqual(wb.manaValue, 0)
        XCTAssertEqual(wb.cardTypes, ["artifact", "creature"])
    }

    func testFireballKept() throws {
        let fb = try card("oracle-fireball")
        XCTAssertTrue(fb.rngEligible, "{X}{R} is kept")
        XCTAssertEqual(fb.manaValue, 1, "bucketed by non-X pips")
        XCTAssertEqual(fb.cardTypes, ["sorcery"])
    }

    // MDFC mana_value = front face; faces exist.
    func testMDFCFrontFaceBucketing() throws {
        let r = try result("oracle-tangled-florahedron")
        XCTAssertEqual(r.card.manaValue, 2, "front-face MV")
        XCTAssertEqual(r.card.cardTypes, ["creature"])
        XCTAssertFalse(r.card.isLand, "creature face — not in the land bucket")
        XCTAssertEqual(r.faces.count, 2)
        XCTAssertEqual(r.faces[0].faceIndex, 0)
        XCTAssertEqual(r.faces[0].cardTypes, ["creature"])
        XCTAssertEqual(r.faces[1].faceIndex, 1)
        XCTAssertEqual(r.faces[1].cardTypes, ["land"])
        XCTAssertEqual(r.faces[1].name, "Tangled Vale")
        XCTAssertEqual(r.faces[0].imageURI, "https://img.test/tf_front")
    }

    func testTransformFrontFaceBilling() throws {
        let r = try result("oracle-reckless-waif")
        XCTAssertEqual(r.card.layout, "transform")
        XCTAssertEqual(r.card.manaValue, 1, "cast the front")
        XCTAssertEqual(r.card.cardTypes, ["creature"])
        XCTAssertEqual(r.faces.count, 2)
    }

    // Non-numeric P/T stored as text.
    func testNonNumericPowerToughness() throws {
        let tg = try card("oracle-tarmogoyf")
        XCTAssertEqual(tg.power, "*")
        XCTAssertEqual(tg.toughness, "1+*")
        XCTAssertEqual(tg.manaValue, 2)
    }

    // Alchemy/Arena rebalanced: searchable but never rolled.
    func testAlchemyCardSearchableNotRolled() throws {
        let c = try card("oracle-a-static-discharge")
        XCTAssertFalse(c.rngEligible, "A- / digital / alchemy is excluded from RNG")
        XCTAssertEqual(c.manaValue, 1)
        XCTAssertNotNil(byOracle["oracle-a-static-discharge"], "still present (searchable)")
    }

    // Tokens & emblems present, flagged, not rolled.
    func testTokenAndEmblem() throws {
        let gob = try card("oracle-goblin-token")
        XCTAssertFalse(gob.rngEligible)
        XCTAssertTrue(gob.isToken)
        XCTAssertEqual(gob.cardTypes, ["creature"])

        let emb = try card("oracle-jace-emblem")
        XCTAssertFalse(emb.rngEligible)
        XCTAssertTrue(emb.isToken)
        XCTAssertEqual(emb.cardTypes, ["emblem"])
    }

    func testLandFlags() throws {
        let forest = try card("oracle-forest")
        XCTAssertTrue(forest.isLand)
        XCTAssertTrue(forest.isBasicLand)

        let ct = try card("oracle-command-tower")
        XCTAssertTrue(ct.isLand)
        XCTAssertFalse(ct.isBasicLand)
        XCTAssertEqual(ct.manaValue, 0)
    }

    func testMatchAnyTypes() throws {
        XCTAssertEqual(try card("oracle-juggernaut").cardTypes, ["artifact", "creature"])
        XCTAssertEqual(try card("oracle-peer-through-depths").cardTypes, ["instant", "kindred"])
        XCTAssertEqual(try card("oracle-krenko").cardTypes, ["creature"])
    }

    func testColorlessColors() throws {
        XCTAssertEqual(try card("oracle-endless-one").colors, "", "colorless")
        XCTAssertEqual(try card("oracle-juggernaut").colors, "")
    }

    // Defensive: unknown layout is logged but the card is still emitted as a normal castable card.
    func testUnknownLayoutDefensive() throws {
        XCTAssertEqual(diag.unknownLayouts["newfangled_layout"], 1)
        let c = try card("oracle-future-card")
        XCTAssertTrue(c.rngEligible)
        XCTAssertEqual(c.cardTypes, ["artifact"])
    }

    func testRNGIneligibleCount() {
        // endless-one, walking-ballista, a-static-discharge, goblin-token, jace-emblem, hanweir
        XCTAssertEqual(diag.rngIneligible, 6)
    }

    // No-cost non-land cards (meld results, summoned creatures) are searchable but never rolled; a genuine
    // {0} card stays eligible.
    func testNoCostMeldExcludedButZeroCostKept() throws {
        let hanweir = try card("oracle-hanweir")
        XCTAssertFalse(hanweir.rngEligible, "meld result has no mana cost → not rolled")
        XCTAssertEqual(hanweir.manaValue, 0)
        XCTAssertNotNil(byOracle["oracle-hanweir"], "still present (searchable/printable)")

        let memnite = try card("oracle-memnite")
        XCTAssertTrue(memnite.rngEligible, "explicit {0} is a real castable card")
        XCTAssertEqual(memnite.manaValue, 0)

        // Lands with no mana cost stay eligible (handled by the land bucket, not excluded here).
        XCTAssertTrue(try card("oracle-command-tower").rngEligible)
    }

    // Rows with no gameplay type line — Art Series prints, theme "front cards", ad cards — are dropped
    // outright rather than merely made RNG-ineligible, since they'd only ever be search noise.
    func testNonGameplayFillerDroppedEntirely() {
        let art = ScryfallCard(oracleID: "oracle-art-elrond", name: "Elrond, Lord of Rivendell",
                               typeLine: "Card // Card", layout: "art_series")
        let front = ScryfallCard(oracleID: "oracle-front", name: "Airbending",
                                 typeLine: "Card", layout: "front_card")
        let ad = ScryfallCard(oracleID: "oracle-ad", name: "1997 World Championships Ad",
                              typeLine: "", layout: "token")

        let (results, diag) = CardTransformer.transformAll([art, front, ad])
        XCTAssertTrue(results.isEmpty, "none of these are emitted")
        XCTAssertEqual(diag.droppedFiller, 3)

        // Real non-castable cards keep their type line, so they survive — tokens and emblems are printable,
        // and the Vanguard avatar backs the How-to-play screen.
        let token = ScryfallCard(oracleID: "oracle-a-token", name: "Goblin",
                                 typeLine: "Token Creature — Goblin", layout: "token")
        let avatar = ScryfallCard(oracleID: "oracle-momir", name: "Momir Vig, Simic Visionary Avatar",
                                  typeLine: "Vanguard", layout: "vanguard")
        let kept = CardTransformer.transformAll([art, token, avatar]).results.map(\.card)
        XCTAssertEqual(kept.map(\.oracleID).sorted(), ["oracle-a-token", "oracle-momir"])
        XCTAssertTrue(kept.allSatisfy { !$0.rngEligible }, "…but still never rolled")
    }

    // A face-level type line is enough to keep a card whose top-level one is missing.
    func testFaceTypeLineRescuesCard() {
        let split = ScryfallCard(
            oracleID: "oracle-split", name: "Alpha // Beta",
            cardFaces: [.init(oracleID: nil, name: "Alpha", typeLine: "Instant"),
                        .init(oracleID: nil, name: "Beta", typeLine: "Sorcery")])
        XCTAssertFalse(CardTransformer.isNonGameplayFiller(split))
    }

    // Determinism: identical input → identical output (enables golden tests).
    func testDeterministic() throws {
        let cards = try Fixtures.decodedCards()
        let a = CardTransformer.transformAll(cards).results.map(\.card)
        let b = CardTransformer.transformAll(cards).results.map(\.card)
        XCTAssertEqual(a, b)
        // Sorted by oracle_id.
        XCTAssertEqual(a.map(\.oracleID), a.map(\.oracleID).sorted())
    }
}
