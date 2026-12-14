import XCTest
import GRDB
@testable import CardDB

/// §15 Phase 2 — filtered count + fetch by every axis, color subset, eligible-count, rng_eligible honoring,
/// and search (incl. tokens/emblems).
final class CardDatabaseTests: XCTestCase {

    private var db: CardDatabase!

    override func setUpWithError() throws {
        let path = try TestSupport.buildFixtureDB(self)
        db = try CardDatabase(path: path)   // read-only
    }

    private func names(_ q: CardQuery) throws -> Set<String> {
        Set(try db.fetchAll(q).map(\.name))
    }

    // Opens read-only; schema version stamped; trivially fast.
    func testOpenAndSchemaVersion() throws {
        XCTAssertEqual(try db.schemaVersion(), CardSchema.version)
        let start = Date()
        _ = try db.count(CardQuery(rngEligibleOnly: false))
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
    }

    // eligibleCount is exact and matches fetched rows.
    func testEligibleCountMatchesFetch() throws {
        let q = CardQuery(manaValue: 2, types: ["creature"])
        let count = try db.count(q)
        let fetched = try db.fetchAll(q)
        XCTAssertEqual(count, fetched.count)
        // MV 2 rng-eligible creatures: Burning-Tree, Tarmogoyf, Tangled Florahedron.
        XCTAssertEqual(Set(fetched.map(\.name)),
                       ["Burning-Tree Emissary", "Tarmogoyf", "Tangled Florahedron // Tangled Vale"])
    }

    // Match-ANY types: an Artifact Creature is in BOTH the artifact and creature buckets.
    func testMatchAnyTypes() throws {
        XCTAssertTrue(try names(CardQuery(types: ["artifact"])).contains("Juggernaut"))
        XCTAssertTrue(try names(CardQuery(types: ["creature"])).contains("Juggernaut"))
        // Union of two types.
        let union = try names(CardQuery(types: ["artifact", "instant"]))
        XCTAssertTrue(union.isSuperset(of: ["Juggernaut", "Lightning Bolt", "Counterspell"]))
    }

    // Color subset {R,G}: mono-R, mono-G, R/G gold, and colorless pass; off-color (U) excluded.
    func testColorSubset() throws {
        let pool = ColorPool(colors: [.red, .green], colorlessMode: .include)
        let result = try names(CardQuery(colorPool: pool, rngEligibleOnly: false))
        XCTAssertTrue(result.isSuperset(of: ["Lightning Bolt", "Llanowar Elves", "Burning-Tree Emissary", "Juggernaut"]))
        XCTAssertFalse(result.contains("Counterspell"), "blue is off-color for {R,G}")
        // Every returned card's colors must be a subset of {R,G} (or colorless).
        for card in try db.fetchAll(CardQuery(colorPool: pool, rngEligibleOnly: false)) {
            XCTAssertFalse(card.colors.contains("U"))
            XCTAssertFalse(card.colors.contains("W"))
            XCTAssertFalse(card.colors.contains("B"))
        }
    }

    func testColorlessModes() throws {
        let exclude = ColorPool(colors: [.red, .green], colorlessMode: .exclude)
        XCTAssertFalse(try names(CardQuery(colorPool: exclude, rngEligibleOnly: false)).contains("Juggernaut"))

        let only = ColorPool(colors: [], colorlessMode: .only)
        let colorlessOnly = try names(CardQuery(colorPool: only, rngEligibleOnly: false))
        XCTAssertTrue(colorlessOnly.contains("Juggernaut"))
        XCTAssertFalse(colorlessOnly.contains("Lightning Bolt"))
    }

    // Format-legality axis, with the include-banned toggle.
    func testFormatLegality() throws {
        let modern = try names(CardQuery(format: FormatLegality(format: "modern"), rngEligibleOnly: false))
        XCTAssertTrue(modern.contains("Lightning Bolt"))
        XCTAssertFalse(modern.contains("Splinter Twin"), "banned in modern, excluded by default")
        XCTAssertFalse(modern.contains("Command Tower"), "commander-only, not modern-legal")

        let modernPlusBanned = try names(
            CardQuery(format: FormatLegality(format: "modern", includeBanned: true), rngEligibleOnly: false))
        XCTAssertTrue(modernPlusBanned.contains("Splinter Twin"))

        let pauper = try names(CardQuery(format: FormatLegality(format: "pauper"), rngEligibleOnly: false))
        XCTAssertEqual(pauper, ["Lightning Bolt", "Llanowar Elves", "Counterspell"])
    }

    func testRarityAxis() throws {
        XCTAssertEqual(try names(CardQuery(rarities: ["mythic"], rngEligibleOnly: false)), ["Tarmogoyf"])
        let commons = try names(CardQuery(rarities: ["common"], rngEligibleOnly: false))
        XCTAssertTrue(commons.isSuperset(of: ["Lightning Bolt", "Llanowar Elves", "Counterspell"]))
        XCTAssertFalse(commons.contains("Krenko, Mob Boss"))
    }

    // rng_eligible honored for generation; ignored for search.
    func testRNGEligibleHonoring() throws {
        let generated = try names(CardQuery(types: ["creature"], rngEligibleOnly: true))
        XCTAssertFalse(generated.contains("Goblin"), "token excluded from RNG")
        XCTAssertFalse(generated.contains("Walking Ballista"), "pure-X excluded from RNG")

        let searched = try names(CardQuery(types: ["creature"], rngEligibleOnly: false))
        XCTAssertTrue(searched.contains("Goblin"))
        XCTAssertTrue(searched.contains("Walking Ballista"))
    }

    // Land filters.
    func testLandFilters() throws {
        let lands = try names(CardQuery(landOnly: true))
        XCTAssertEqual(lands, ["Command Tower", "Forest"])
        let nonland = try names(CardQuery(types: ["creature"], excludeLand: true, rngEligibleOnly: false))
        XCTAssertFalse(nonland.contains("Forest"))
    }

    // Local banlist excludes by oracle_id.
    func testBanlist() throws {
        let q = CardQuery(types: ["creature"], bannedOracleIDs: ["tarmogoyf"], rngEligibleOnly: false)
        XCTAssertFalse(try names(q).contains("Tarmogoyf"))
        XCTAssertTrue(try names(q).contains("Llanowar Elves"))
    }

    // Search hits name OR type OR text, and includes tokens/emblems.
    func testSearchIncludesTokens() throws {
        let goblins = Set(try db.search("Goblin").map(\.name))
        XCTAssertTrue(goblins.contains("Goblin"), "token returned by search")
        let bolt = try db.search("lightning")   // case-insensitive
        XCTAssertEqual(bolt.first?.name, "Lightning Bolt")
    }

    func testSearchWildcardsAreLiteral() throws {
        XCTAssertTrue(try db.search("%").isEmpty, "a literal % matches nothing")
    }

    // Per-face rows: front=creature, back=land.
    func testFaces() throws {
        let faces = try db.faces(of: "tangled")
        XCTAssertEqual(faces.count, 2)
        XCTAssertEqual(faces[0].faceIndex, 0)
        XCTAssertEqual(faces[0].cardTypes, "creature")
        XCTAssertEqual(faces[1].cardTypes, "land")
        XCTAssertEqual(faces[1].name, "Tangled Vale")
    }

    func testNonNumericPTRoundTrips() throws {
        let goyf = try XCTUnwrap(try db.card(oracleID: "tarmogoyf"))
        XCTAssertEqual(goyf.power, "*")
        XCTAssertEqual(goyf.toughness, "1+*")
    }
}
