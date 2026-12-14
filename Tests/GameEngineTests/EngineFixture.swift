import Foundation
import GRDB
import XCTest
@testable import CardDB

/// Builds a curated slim DB on disk for the GameEngine tests — covering layouts (normal / transform /
/// modal_dfc / adventure), the land bucket, pure-X exclusion, and annotation types.
enum EngineFixture {

    struct Row { var card: Card; var faces: [CardFace] = [] }

    static func card(
        _ oracleID: String, _ name: String, mv: Int, types: String, colors: String = "",
        rarity: String = "common", layout: String = "normal", isLand: Bool = false,
        isBasicLand: Bool = false, isToken: Bool = false, rngEligible: Bool = true,
        legalities: String = "{}"
    ) -> Card {
        Card(oracleID: oracleID, scryfallID: "s-\(oracleID)", name: name, manaValue: mv, manaCost: "",
             typeLine: "", cardTypes: types, oracleText: "", power: nil, toughness: nil, loyalty: nil,
             colors: colors, colorIdentity: colors, rarity: rarity, legalities: legalities, layout: layout,
             artCropURI: nil, imageURI: nil, isLand: isLand, isBasicLand: isBasicLand, isToken: isToken,
             rngEligible: rngEligible, banned: false)
    }

    static func face(_ oracle: String, _ idx: Int, _ name: String, cost: String, types: String) -> CardFace {
        CardFace(oracleID: oracle, faceIndex: idx, name: name, manaCost: cost, typeLine: "",
                 cardTypes: types, oracleText: "", power: nil, toughness: nil, loyalty: nil,
                 artCropURI: nil, imageURI: nil)
    }

    static func rows() -> [Row] {
        var rows: [Row] = []
        func add(_ c: Card, _ f: [CardFace] = []) { rows.append(Row(card: c, faces: f)) }

        // Five MV-1 creatures for the uniform-distribution test.
        for i in 1...5 {
            add(card("creat-\(i)", "Creature \(i)", mv: 1, types: "creature", colors: "G"))
        }
        // MV-1 instant (cast-copy annotation) + a banlist/format target.
        add(card("bolt", "Lightning Bolt", mv: 1, types: "instant", colors: "R",
                 legalities: #"{"modern":"legal"}"#))
        add(card("twin", "Splinter Twin", mv: 4, types: "enchantment", colors: "R",
                 legalities: #"{"legacy":"legal","modern":"banned"}"#))

        // MV-0: a real 0-cost artifact (rng-eligible) and a pure-X card (not rng-eligible).
        add(card("ornithopter", "Ornithopter", mv: 0, types: "artifact", colors: ""))
        add(card("ballista", "Walking Ballista", mv: 0, types: "artifact,creature", colors: "",
                 rngEligible: false))

        // Lands: a nonbasic (generatable at landCost) and a basic (never generated).
        add(card("command-tower", "Command Tower", mv: 0, types: "land", isLand: true))
        add(card("forest", "Forest", mv: 0, types: "land", isLand: true, isBasicLand: true))

        // modal_dfc creature // land — in the creature bucket (front), never the land bucket.
        add(card("mdfc", "Tangled Florahedron // Tangled Vale", mv: 2, types: "creature", colors: "G",
                 layout: "modal_dfc"),
            [face("mdfc", 0, "Tangled Florahedron", cost: "{1}{G}", types: "creature"),
             face("mdfc", 1, "Tangled Vale", cost: "", types: "land")])

        // transform werewolf — front-face only (back is never an independent bucket entry).
        add(card("waif", "Reckless Waif // Merciless Predator", mv: 1, types: "creature", colors: "R",
                 layout: "transform"),
            [face("waif", 0, "Reckless Waif", cost: "{R}", types: "creature"),
             face("waif", 1, "Merciless Predator", cost: "", types: "creature")])

        // Adventure: creature (front, MV 2) // instant adventure (face 1, MV 1) — the back-face case.
        add(card("borrower", "Brazen Borrower // Petty Theft", mv: 2, types: "creature", colors: "U",
                 layout: "adventure"),
            [face("borrower", 0, "Brazen Borrower", cost: "{1}{U}", types: "creature"),
             face("borrower", 1, "Petty Theft", cost: "{U}", types: "instant")])

        return rows
    }

    static func build(_ test: XCTestCase) throws -> String {
        let path = NSTemporaryDirectory() + "engine-\(UUID().uuidString).sqlite"
        let queue = try DatabaseQueue(path: path)
        try queue.write { db in
            try CardSchema.migrate(db)
            for row in rows() {
                try row.card.insert(db)
                for t in row.card.typeSet {
                    try db.execute(sql: "INSERT OR IGNORE INTO card_type_map (oracle_id, card_type) VALUES (?,?)",
                                   arguments: [row.card.oracleID, t])
                }
                for f in row.faces { try f.insert(db) }
            }
        }
        test.addTeardownBlock { try? FileManager.default.removeItem(atPath: path) }
        return path
    }
}
