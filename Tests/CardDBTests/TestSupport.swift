import Foundation
import GRDB
import XCTest
@testable import CardDB

/// Builds a small, curated slim DB on disk for the Phase-2 query/search/update tests.
enum TestSupport {

    /// One curated card plus optional face rows.
    struct Row {
        var card: Card
        var faces: [CardFace] = []
    }

    /// Construct a `Card` with sensible defaults so tests only specify the fields they care about.
    static func makeCard(
        oracleID: String,
        name: String,
        manaValue: Int,
        cardTypes: String,
        colors: String = "",
        rarity: String = "common",
        layout: String = "normal",
        power: String? = nil,
        toughness: String? = nil,
        isLand: Bool = false,
        isBasicLand: Bool = false,
        isToken: Bool = false,
        rngEligible: Bool = true,
        manaCost: String = "",
        legalities: String = "{}"
    ) -> Card {
        Card(
            oracleID: oracleID, scryfallID: "scry-\(oracleID)", name: name, manaValue: manaValue,
            manaCost: manaCost, typeLine: "", cardTypes: cardTypes, oracleText: "", power: power,
            toughness: toughness, loyalty: nil, colors: colors, colorIdentity: colors, rarity: rarity,
            legalities: legalities, layout: layout, artCropURI: nil, imageURI: nil, isLand: isLand,
            isBasicLand: isBasicLand, isToken: isToken, rngEligible: rngEligible, banned: false
        )
    }

    /// The curated card set covering every Phase-2 axis. Legalities are compact maps (not_legal omitted),
    /// matching the preprocessor's output.
    static func sampleRows() -> [Row] {
        var rows: [Row] = []
        func add(_ card: Card, faces: [CardFace] = []) { rows.append(Row(card: card, faces: faces)) }

        add(makeCard(oracleID: "lightning-bolt", name: "Lightning Bolt", manaValue: 1, cardTypes: "instant",
                     colors: "R", rarity: "common",
                     legalities: #"{"commander":"legal","legacy":"legal","modern":"legal","pauper":"legal","vintage":"legal"}"#))
        add(makeCard(oracleID: "llanowar-elves", name: "Llanowar Elves", manaValue: 1, cardTypes: "creature",
                     colors: "G", rarity: "common",
                     legalities: #"{"commander":"legal","modern":"legal","pauper":"legal"}"#))
        add(makeCard(oracleID: "burning-tree", name: "Burning-Tree Emissary", manaValue: 2,
                     cardTypes: "creature", colors: "RG", rarity: "uncommon",
                     legalities: #"{"modern":"legal"}"#))
        add(makeCard(oracleID: "counterspell", name: "Counterspell", manaValue: 2, cardTypes: "instant",
                     colors: "U", rarity: "common",
                     legalities: #"{"legacy":"legal","modern":"legal","pauper":"legal"}"#))
        add(makeCard(oracleID: "juggernaut", name: "Juggernaut", manaValue: 4, cardTypes: "artifact,creature",
                     colors: "", rarity: "uncommon", power: "5", toughness: "3",
                     legalities: #"{"commander":"legal","modern":"legal"}"#))
        add(makeCard(oracleID: "walking-ballista", name: "Walking Ballista", manaValue: 0,
                     cardTypes: "artifact,creature", colors: "", rarity: "rare", power: "0", toughness: "0",
                     rngEligible: false, legalities: #"{"modern":"legal"}"#))   // pure-X: searchable, not rolled
        add(makeCard(oracleID: "tarmogoyf", name: "Tarmogoyf", manaValue: 2, cardTypes: "creature",
                     colors: "G", rarity: "mythic", power: "*", toughness: "1+*",
                     legalities: #"{"legacy":"legal","modern":"legal"}"#))
        add(makeCard(oracleID: "krenko", name: "Krenko, Mob Boss", manaValue: 3, cardTypes: "creature",
                     colors: "R", rarity: "rare",
                     legalities: #"{"commander":"legal","legacy":"legal","modern":"legal"}"#))
        add(makeCard(oracleID: "splinter-twin", name: "Splinter Twin", manaValue: 4, cardTypes: "enchantment",
                     colors: "R", rarity: "rare",
                     legalities: #"{"commander":"legal","legacy":"legal","modern":"banned"}"#))   // modern-banned
        add(makeCard(oracleID: "command-tower", name: "Command Tower", manaValue: 0, cardTypes: "land",
                     colors: "", isLand: true, legalities: #"{"commander":"legal"}"#))
        add(makeCard(oracleID: "forest", name: "Forest", manaValue: 0, cardTypes: "land", colors: "",
                     isLand: true, isBasicLand: true,
                     legalities: #"{"commander":"legal","modern":"legal","vintage":"legal"}"#))
        add(makeCard(oracleID: "goblin-token", name: "Goblin", manaValue: 0, cardTypes: "creature",
                     colors: "R", layout: "token", isToken: true, rngEligible: false))   // token: search only

        // An MDFC (creature // land) with face rows — exercises faces() and front-face bucketing.
        add(makeCard(oracleID: "tangled", name: "Tangled Florahedron // Tangled Vale", manaValue: 2,
                     cardTypes: "creature", colors: "G", layout: "modal_dfc",
                     legalities: #"{"commander":"legal","modern":"legal"}"#),
            faces: [
                CardFace(oracleID: "tangled", faceIndex: 0, name: "Tangled Florahedron", manaCost: "{1}{G}",
                         typeLine: "Creature — Elemental", cardTypes: "creature", oracleText: "Reach",
                         power: "1", toughness: "1", loyalty: nil, artCropURI: nil, imageURI: "front"),
                CardFace(oracleID: "tangled", faceIndex: 1, name: "Tangled Vale", manaCost: "",
                         typeLine: "Land", cardTypes: "land", oracleText: "", power: nil, toughness: nil,
                         loyalty: nil, artCropURI: nil, imageURI: "back"),
            ])
        return rows
    }

    /// Write the sample rows to a fresh temp DB and return its path. Registers teardown cleanup.
    static func buildFixtureDB(_ test: XCTestCase, rows: [Row]? = nil) throws -> String {
        let rows = rows ?? sampleRows()
        let path = NSTemporaryDirectory() + "carddb-\(UUID().uuidString).sqlite"
        let queue = try DatabaseQueue(path: path)
        try queue.write { db in
            try CardSchema.migrate(db)
            for row in rows {
                try row.card.insert(db)
                for type in row.card.typeSet {
                    try db.execute(sql: "INSERT OR IGNORE INTO card_type_map (oracle_id, card_type) VALUES (?,?)",
                                   arguments: [row.card.oracleID, type])
                }
                for face in row.faces { try face.insert(db) }
            }
        }
        test.addTeardownBlock { try? FileManager.default.removeItem(atPath: path) }
        return path
    }
}
