import Foundation
import GRDB

/// Translates a ``CardQuery`` into a parameterized SQL `WHERE` clause. Kept separate from `CardDatabase`
/// so the SQL is unit-testable and every axis maps to one well-understood predicate.
enum QueryBuilder {

    /// Returns the `WHERE …` fragment (without the leading "WHERE") and its bound arguments.
    /// An empty string means "no restriction" (match everything).
    static func whereClause(_ q: CardQuery) -> (sql: String, arguments: StatementArguments) {
        var clauses: [String] = []
        var args: [DatabaseValueConvertible] = []

        if let mv = q.manaValue {
            clauses.append("card.mana_value = ?")
            args.append(mv)
        }

        if q.rngEligibleOnly {
            clauses.append("card.rng_eligible = 1")
        }

        if q.landOnly {
            clauses.append("card.is_land = 1")
        } else if q.excludeLand {
            clauses.append("card.is_land = 0")
        }

        if q.excludeBasic {
            clauses.append("card.is_basic_land = 0")
        }

        // Match-ANY type membership via the join table (front-face types).
        if !q.types.isEmpty {
            let types = q.types.sorted()
            let placeholders = databasePlaceholders(types.count)
            clauses.append(
                "card.oracle_id IN (SELECT oracle_id FROM card_type_map WHERE card_type IN (\(placeholders)))")
            args.append(contentsOf: types)
        }

        // Match-ANY rarity.
        if !q.rarities.isEmpty {
            let rarities = q.rarities.sorted()
            clauses.append("card.rarity IN (\(databasePlaceholders(rarities.count)))")
            args.append(contentsOf: rarities)
        }

        // Color-pool subset: card.colors ⊆ pool  ⇔  card contains none of the off-colors.
        if let pool = q.colorPool {
            let (csql, cargs) = colorClause(pool)
            if !csql.isEmpty {
                clauses.append(csql)
                args.append(contentsOf: cargs)
            }
        }

        // Format legality: card is legal (or restricted, or banned if included) in the format.
        if let fmt = q.format {
            let statuses = fmt.includeBanned ? "('legal','restricted','banned')" : "('legal','restricted')"
            clauses.append("json_extract(card.legalities, ?) IN \(statuses)")
            args.append("$.\(fmt.format)")
        }

        // Local banlist (NOT IN the excluded oracle_ids).
        if !q.bannedOracleIDs.isEmpty {
            let ids = q.bannedOracleIDs.sorted()
            clauses.append("card.oracle_id NOT IN (\(databasePlaceholders(ids.count)))")
            args.append(contentsOf: ids)
        }

        // Free-text search across name / type line / oracle text.
        if let text = q.searchText, !text.isEmpty {
            let like = "%\(escapeLike(text))%"
            clauses.append("(card.name LIKE ? ESCAPE '\\' OR card.type_line LIKE ? ESCAPE '\\' "
                         + "OR card.oracle_text LIKE ? ESCAPE '\\')")
            args.append(contentsOf: [like, like, like])
        }

        return (clauses.joined(separator: " AND "), StatementArguments(args))
    }

    /// The color-subset predicate for a pool, honoring the colorless mode.
    private static func colorClause(_ pool: ColorPool) -> (String, [DatabaseValueConvertible]) {
        switch pool.colorlessMode {
        case .only:
            return ("card.colors = ''", [])
        case .include, .exclude:
            var parts: [String] = []
            // A card is off-color if it contains any color not in the pool.
            for color in pool.offColors {
                parts.append("instr(card.colors, '\(color.letter)') = 0")
            }
            if pool.colorlessMode == .exclude {
                parts.append("card.colors <> ''")
            }
            return (parts.isEmpty ? "" : "(" + parts.joined(separator: " AND ") + ")", [])
        }
    }

    private static func databasePlaceholders(_ count: Int) -> String {
        Array(repeating: "?", count: count).joined(separator: ",")
    }

    /// Escape LIKE wildcards in user search input so "%"/"_" are literal.
    private static func escapeLike(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }
}
