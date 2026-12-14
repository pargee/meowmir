import XCTest
@testable import GameEngine
@testable import CardDB

/// §15 Phase 3 — the rules engine: uniform selection, per-face/layout-aware bucketing, land gating,
/// CMC-0 / pure-X, no-repeat, no free reroll, annotation, banlist/format, history.
final class GameEngineTests: XCTestCase {

    private var engine: GameEngine!
    private let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)

    override func setUpWithError() throws {
        let db = try CardDatabase(path: EngineFixture.build(self))
        let date = fixedDate
        engine = GameEngine(provider: db, now: { date })
    }

    private func candidateIDs(_ s: Selection, _ c: GameConfig = .customDefault) throws -> Set<String> {
        Set(try engine.candidates(s, c).map(\.oracleID))
    }

    // Uniform over the bucket, independent of print count: 5 green MV-1 creatures, seeded RNG.
    func testUniformDistribution() throws {
        var rng = SeededGenerator(seed: 0xC0FFEE)
        let sel = Selection(manaValue: 1, typeSelection: .types(["creature"]),
                            colors: ColorPool(colors: [.green]))
        let session = Session()
        var counts: [String: Int] = [:]
        let draws = 6000
        for _ in 0..<draws {
            guard case .generated(let r) = try engine.generate(sel, config: .customDefault, session: session, using: &rng)
            else { return XCTFail("expected a generation") }
            counts[r.card.oracleID, default: 0] += 1
        }
        XCTAssertEqual(counts.count, 5)
        for (_, c) in counts {
            XCTAssertGreaterThan(c, draws / 5 - 300)
            XCTAssertLessThan(c, draws / 5 + 300)
        }
    }

    func testEligibleCountMatchesCandidates() throws {
        let sel = Selection(manaValue: 1, typeSelection: .types(["creature"]))
        XCTAssertEqual(try engine.eligibleCount(sel, config: .customDefault),
                       try engine.candidates(sel, .customDefault).count)
    }

    // CMC 0 returns real 0-cost cards, never the excluded pure-X.
    func testCMC0ExcludesPureX() throws {
        let ids = try candidateIDs(Selection(manaValue: 0, typeSelection: .types(["artifact"])))
        XCTAssertTrue(ids.contains("ornithopter"))
        XCTAssertFalse(ids.contains("ballista"), "pure-X is rng-ineligible")
        XCTAssertFalse(ids.contains("forest"), "lands aren't in a spell bucket")
    }

    // Land offered only at landCost; nonbasic only; basics never generated; "All" never returns a land.
    func testLandBucketGating() throws {
        // Land bucket *alone* = empty type set + land on.
        let landOnly = Selection(manaValue: 4, typeSelection: .types([]), landSelected: true)
        XCTAssertEqual(try candidateIDs(landOnly), ["command-tower"], "nonbasic only, basics excluded")

        let wrongCMC = Selection(manaValue: 2, typeSelection: .types([]), landSelected: true)
        XCTAssertTrue(try candidateIDs(wrongCMC).isEmpty, "land only at CMC == landCost")

        // Classic never generates lands.
        XCTAssertTrue(try candidateIDs(landOnly, .classic).isEmpty)

        // "All" at MV 0 never includes the MV-0 lands.
        let all0 = try candidateIDs(Selection(manaValue: 0, typeSelection: .all))
        XCTAssertFalse(all0.contains("command-tower"))
        XCTAssertFalse(all0.contains("forest"))
    }

    // Land is a *peer* filter: it unions with the type bucket rather than replacing it.
    func testLandUnionsWithTypeBucket() throws {
        // MV4 has one enchantment (twin) and one nonbasic land (command-tower).
        let enchantmentOnly = Selection(manaValue: 4, typeSelection: .types(["enchantment"]))
        XCTAssertEqual(try candidateIDs(enchantmentOnly), ["twin"])

        let both = Selection(manaValue: 4, typeSelection: .types(["enchantment"]), landSelected: true)
        XCTAssertEqual(Set(try candidateIDs(both)), ["twin", "command-tower"], "union of both buckets")
    }

    // Per-face, layout-aware.
    func testMDFCInCreatureBucketNotLand() throws {
        let creatures2 = try candidateIDs(Selection(manaValue: 2, typeSelection: .types(["creature"])))
        XCTAssertTrue(creatures2.contains("mdfc"), "creature face, front MV")
        let lands = try candidateIDs(Selection(manaValue: 4, typeSelection: .types([]), landSelected: true))
        XCTAssertFalse(lands.contains("mdfc"), "MDFC land back is NOT in the land bucket")
    }

    func testTransformBucketsFrontFaceOnly() throws {
        // The transform back (Merciless Predator, MV 0 creature) must NOT be an independent bucket entry.
        let creatures0 = try candidateIDs(Selection(manaValue: 0, typeSelection: .types(["creature"])))
        XCTAssertFalse(creatures0.contains("waif"))
        // Front face is present at its own MV.
        let creatures1 = try candidateIDs(Selection(manaValue: 1, typeSelection: .types(["creature"])))
        XCTAssertTrue(creatures1.contains("waif"))
    }

    func testAdventureBackFaceIndexedIndependently() throws {
        // Front: Brazen Borrower creature @ MV2. Back: Petty Theft instant @ MV1.
        let front = try engine.candidates(Selection(manaValue: 2, typeSelection: .types(["creature"])), .customDefault)
        XCTAssertTrue(front.contains(PickCandidate(oracleID: "borrower", faceIndex: 0)))

        let back = try engine.candidates(Selection(manaValue: 1, typeSelection: .types(["instant"])), .customDefault)
        XCTAssertTrue(back.contains(PickCandidate(oracleID: "borrower", faceIndex: 1)),
                      "adventure spell face is selectable at its own MV")
    }

    // Create-token vs cast-copy annotation.
    func testAnnotation() throws {
        var rng = SeededGenerator(seed: 1)
        let session = Session()
        // Lightning Bolt — instant → cast a copy.
        guard case .generated(let bolt) = try engine.generate(
            Selection(manaValue: 1, typeSelection: .types(["instant"]), colors: ColorPool(colors: [.red])),
            config: .customDefault, session: session, using: &rng) else { return XCTFail() }
        XCTAssertEqual(bolt.card.oracleID, "bolt")
        XCTAssertEqual(bolt.annotation, .castCopy)

        // A creature → create a token.
        guard case .generated(let creature) = try engine.generate(
            Selection(manaValue: 1, typeSelection: .types(["creature"]), colors: ColorPool(colors: [.green])),
            config: .customDefault, session: session, using: &rng) else { return XCTFail() }
        XCTAssertEqual(creature.annotation, .createToken)
    }

    // No-repeat: never repeats within a session; defined "no more unique" on exhaustion.
    func testNoRepeats() throws {
        var rng = SeededGenerator(seed: 42)
        var cfg = GameConfig.customDefault
        cfg.noRepeats = true
        let sel = Selection(manaValue: 1, typeSelection: .types(["creature"]),
                            colors: ColorPool(colors: [.green]))
        let session = Session()
        var seen: Set<String> = []
        for _ in 0..<5 {
            guard case .generated(let r) = try engine.generate(sel, config: cfg, session: session, using: &rng)
            else { return XCTFail() }
            XCTAssertFalse(seen.contains(r.card.oracleID), "no repeats")
            seen.insert(r.card.oracleID)
        }
        XCTAssertEqual(seen.count, 5)
        XCTAssertEqual(try engine.generate(sel, config: cfg, session: session, using: &rng), .noMoreUnique)
    }

    // Each generate is an independent, logged event — no free reroll path.
    func testEachGenerateIsLogged() throws {
        var rng = SeededGenerator(seed: 7)
        let session = Session()
        let sel = Selection(manaValue: 1, typeSelection: .types(["creature"]), colors: ColorPool(colors: [.green]))
        for expected in 1...3 {
            _ = try engine.generate(sel, config: .customDefault, session: session, using: &rng)
            XCTAssertEqual(session.history.count, expected)
        }
        XCTAssertEqual(session.history.first?.timestamp, fixedDate)
        XCTAssertNil(session.history.first?.playerNo, "player_no present but unused")
    }

    func testHistoryCapAndPurge() throws {
        let session = Session(capacity: 2)
        for i in 0..<3 {
            session.record(HistoryEntry(oracleID: "c\(i)", faceIndex: 0, manaValue: 1,
                                        timestamp: fixedDate, annotation: .createToken))
        }
        XCTAssertEqual(session.history.count, 2, "ring buffer caps")
        XCTAssertEqual(session.history.map(\.oracleID), ["c1", "c2"], "oldest dropped")
        session.purge()
        XCTAssertTrue(session.history.isEmpty)
        XCTAssertTrue(session.drawnOracleIDs.isEmpty)
    }

    func testBanlistExcludes() throws {
        // Two MV-1 instants: Lightning Bolt (front) and Brazen Borrower's "Petty Theft" adventure face (back).
        let sel = Selection(manaValue: 1, typeSelection: .types(["instant"]))
        XCTAssertEqual(try candidateIDs(sel), ["bolt", "borrower"])

        var oneBanned = GameConfig.customDefault
        oneBanned.banlist = ["bolt"]
        XCTAssertEqual(try candidateIDs(sel, oneBanned), ["borrower"], "banlist excludes the front card")

        var bothBanned = GameConfig.customDefault
        bothBanned.banlist = ["bolt", "borrower"]   // also proves the banlist filters back-face candidates
        XCTAssertEqual(try engine.eligibleCount(sel, config: bothBanned), 0)
    }

    func testFormatLegalityExcludesBanned() throws {
        let sel = Selection(manaValue: 4, typeSelection: .types(["enchantment"]))
        var modern = GameConfig.customDefault
        modern.format = FormatLegality(format: "modern")
        XCTAssertEqual(try engine.eligibleCount(sel, config: modern), 0, "Splinter Twin is modern-banned")

        var withBanned = GameConfig.customDefault
        withBanned.format = FormatLegality(format: "modern", includeBanned: true)
        XCTAssertEqual(try engine.eligibleCount(sel, config: withBanned), 1)
    }

    // Classic = creatures only, no lands.
    func testClassicCreaturesOnly() throws {
        let all1 = try candidateIDs(Selection(manaValue: 1, typeSelection: .all), .classic)
        XCTAssertFalse(all1.contains("bolt"), "Classic excludes instants")
        XCTAssertTrue(all1.contains("creat-1"))
        XCTAssertTrue(all1.contains("waif"))
    }

    // No-card selection is a defined empty outcome, not a crash.
    func testEmptyBucketOutcome() throws {
        var rng = SeededGenerator(seed: 3)
        let sel = Selection(manaValue: 7, typeSelection: .types(["battle"]))   // nothing matches
        XCTAssertEqual(try engine.eligibleCount(sel, config: .customDefault), 0)
        XCTAssertEqual(try engine.generate(sel, config: .customDefault, session: Session(), using: &rng), .empty)
    }
}
