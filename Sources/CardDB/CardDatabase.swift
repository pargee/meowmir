import Foundation
import GRDB

/// Read access to the slim card DB (DESIGN.md §15 Phase 2): filtered count + fetch by every axis, plus
/// free-text search. Opens read-only by default (the bundled seed); a writable open runs migrations.
public final class CardDatabase {

    private let dbQueue: DatabaseQueue
    public let path: String

    /// Open an existing slim DB.
    /// - Parameter readonly: `true` for the bundled/seed copy; `false` for the writable Application-Support
    ///   copy, which is migrated to the current schema on open.
    public init(path: String, readonly: Bool = true) throws {
        self.path = path
        var config = Configuration()
        config.readonly = readonly
        self.dbQueue = try DatabaseQueue(path: path, configuration: config)
        if !readonly {
            try dbQueue.write { try CardSchema.migrate($0) }
        } else {
            // Fail fast if the seed is from a newer app than we understand.
            try dbQueue.read { db in
                let v = try Int.fetchOne(db, sql: "PRAGMA user_version") ?? 0
                if v > CardSchema.version {
                    throw CardSchema.SchemaError.unsupportedVersion(found: v, supported: CardSchema.version)
                }
            }
        }
    }

    /// The DB's stamped schema version (`PRAGMA user_version`).
    public func schemaVersion() throws -> Int {
        try dbQueue.read { try Int.fetchOne($0, sql: "PRAGMA user_version") ?? 0 }
    }

    /// Exact size of the bucket described by `query` — drives the odds display and the empty-bucket disable.
    public func count(_ query: CardQuery) throws -> Int {
        let (whereSQL, args) = QueryBuilder.whereClause(query)
        let sql = "SELECT COUNT(*) FROM card" + (whereSQL.isEmpty ? "" : " WHERE \(whereSQL)")
        return try dbQueue.read { try Int.fetchOne($0, sql: sql, arguments: args) ?? 0 }
    }

    /// Fetch matching cards. Default ordering is by name for stable, presentable results.
    public func fetchAll(_ query: CardQuery, limit: Int? = nil, orderByName: Bool = true) throws -> [Card] {
        let (whereSQL, args) = QueryBuilder.whereClause(query)
        var sql = "SELECT * FROM card"
        if !whereSQL.isEmpty { sql += " WHERE \(whereSQL)" }
        if orderByName { sql += " ORDER BY name COLLATE NOCASE" }
        if let limit { sql += " LIMIT \(limit)" }
        return try dbQueue.read { try Card.fetchAll($0, sql: sql, arguments: args) }
    }

    /// Free-text Search across the whole DB (DESIGN.md §8) — `rng_eligible` is ignored, so tokens & emblems
    /// are returned too.
    public func search(_ text: String, limit: Int = 100) throws -> [Card] {
        return try fetchAll(CardQuery.search(text), limit: limit)
    }

    /// Ranked typeahead suggestions by name (ADR-0014): partial-match-anywhere, relevance-ordered. Includes
    /// tokens/emblems (Search ignores `rng_eligible`). Drives the as-you-type dropdown.
    public func suggest(_ query: String, limit: Int = 50) throws -> [Card] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return [] }
        let escaped = trimmed
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
        let candidates = try dbQueue.read {
            try Card.fetchAll($0, sql: "SELECT * FROM card WHERE name LIKE ? ESCAPE '\\'",
                              arguments: ["%\(escaped)%"])
        }
        return SearchRanker.rank(candidates, query: trimmed, limit: limit)
    }

    /// All cards whose `layout` is in the given set (e.g. the multi-face spell layouts the engine indexes
    /// per face). Returns front-face card rows; pair with ``faces(of:)`` for the back faces.
    public func cards(layouts: Set<String>) throws -> [Card] {
        guard !layouts.isEmpty else { return [] }
        let sorted = layouts.sorted()
        let placeholders = sorted.map { _ in "?" }.joined(separator: ",")
        return try dbQueue.read {
            try Card.fetchAll($0,
                sql: "SELECT * FROM card WHERE layout IN (\(placeholders))",
                arguments: StatementArguments(sorted))
        }
    }

    /// The per-face rows for a card (front/back), ordered by face index.
    public func faces(of oracleID: String) throws -> [CardFace] {
        try dbQueue.read {
            try CardFace.fetchAll($0,
                sql: "SELECT * FROM card_face WHERE oracle_id = ? ORDER BY face_index",
                arguments: [oracleID])
        }
    }

    /// Faces for many cards in a single query — avoids an N+1 storm when the engine buckets multi-face spells.
    public func faces(ofAny oracleIDs: [String]) throws -> [CardFace] {
        guard !oracleIDs.isEmpty else { return [] }
        let placeholders = oracleIDs.map { _ in "?" }.joined(separator: ",")
        return try dbQueue.read {
            try CardFace.fetchAll($0,
                sql: "SELECT * FROM card_face WHERE oracle_id IN (\(placeholders)) ORDER BY oracle_id, face_index",
                arguments: StatementArguments(oracleIDs))
        }
    }

    /// Look up a single card by oracle_id.
    public func card(oracleID: String) throws -> Card? {
        try dbQueue.read {
            try Card.fetchOne($0, sql: "SELECT * FROM card WHERE oracle_id = ?", arguments: [oracleID])
        }
    }

#if DEBUG
    /// DEBUG: a random transform (two-faced) creature, for exercising the reveal flip. Prefers `manaValue`,
    /// falls back to any. Remove with the debug toggle.
    public func debugTransformCreature(manaValue: Int?) throws -> Card? {
        var sql = "SELECT * FROM card WHERE layout='transform' AND rng_eligible=1 AND card_types LIKE '%creature%'"
        if manaValue != nil { sql += " AND mana_value = ?" }
        sql += " ORDER BY RANDOM() LIMIT 1"
        let args: StatementArguments = manaValue.map { [$0] } ?? []
        return try dbQueue.read { try Card.fetchOne($0, sql: sql, arguments: args) }
    }
#endif

    /// A random sample of RNG-eligible cards that have art — used to populate the spinning roll reel.
    public func randomCards(_ n: Int) throws -> [Card] {
        guard n > 0 else { return [] }
        return try dbQueue.read {
            try Card.fetchAll($0,
                sql: "SELECT * FROM card WHERE rng_eligible = 1 AND art_crop_uri IS NOT NULL " +
                     "ORDER BY RANDOM() LIMIT ?",
                arguments: [n])
        }
    }
}
