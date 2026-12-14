import Foundation
import CardDB

/// The slice of CardDB the engine depends on. Abstracted so the engine is testable against any source and
/// `CardDatabase` satisfies it directly (its defaulted arguments witness the simpler signatures).
public protocol CardProvider {
    func count(_ query: CardQuery) throws -> Int
    func fetchAll(_ query: CardQuery) throws -> [Card]
    func cards(layouts: Set<String>) throws -> [Card]
    func faces(of oracleID: String) throws -> [CardFace]
    /// Batched faces for many cards at once — avoids an N+1 query storm when bucketing multi-face spells.
    func faces(ofAny oracleIDs: [String]) throws -> [CardFace]
    func card(oracleID: String) throws -> Card?
}

public extension CardProvider {
    /// Default: fall back to per-card lookups so any conformer (e.g. test mocks) works unchanged.
    func faces(ofAny oracleIDs: [String]) throws -> [CardFace] {
        try oracleIDs.flatMap { try faces(of: $0) }
    }
}

extension CardDatabase: CardProvider {
    // Explicit witness: Swift won't let the defaulted `fetchAll(_:limit:orderByName:)` satisfy the narrower
    // protocol requirement, so forward to it (unordered — the engine doesn't care about row order).
    public func fetchAll(_ query: CardQuery) throws -> [Card] {
        try fetchAll(query, limit: nil, orderByName: false)
    }
}

/// Evaluates the card-level axes (color / rarity / format / banlist / rng) in Swift. Used only for the small
/// set of multi-face spell cards when indexing back faces, where the per-face MV/type differs from the
/// front but the color/rarity/legality apply to the whole card.
enum CardMatch {
    static func passesCardLevel(
        _ c: Card, colors: ColorPool?, rarities: Set<String>, format: FormatLegality?,
        banlist: Set<String>, rngEligibleOnly: Bool
    ) -> Bool {
        if rngEligibleOnly && !c.rngEligible { return false }
        if banlist.contains(c.oracleID) { return false }
        if !rarities.isEmpty && !rarities.contains(c.rarity) { return false }
        if let colors, !matchesColors(c.colors, pool: colors) { return false }
        if let format, !matchesFormat(c.legalities, format: format) { return false }
        return true
    }

    /// card.colors ⊆ pool, honoring the colorless mode (mirrors QueryBuilder's SQL).
    static func matchesColors(_ colors: String, pool: ColorPool) -> Bool {
        let isColorless = colors.isEmpty
        switch pool.colorlessMode {
        case .only:
            return isColorless
        case .exclude:
            if isColorless { return false }
            return colors.allSatisfy { pool.colors.map(\.letter).contains(String($0)) }
        case .include:
            return colors.allSatisfy { pool.colors.map(\.letter).contains(String($0)) }
        }
    }

    /// Card is legal (or restricted, or banned when included) in the format.
    static func matchesFormat(_ legalitiesJSON: String, format: FormatLegality) -> Bool {
        guard let data = legalitiesJSON.data(using: .utf8),
              let map = try? JSONSerialization.jsonObject(with: data) as? [String: String],
              let status = map[format.format] else { return false }
        if status == "legal" || status == "restricted" { return true }
        return format.includeBanned && status == "banned"
    }
}
