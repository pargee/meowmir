import Foundation

/// Restrict the pool to cards legal in a given format (DESIGN.md §5 format-legality axis).
public struct FormatLegality: Sendable, Hashable, Codable {
    public var format: String          // Scryfall key, e.g. "modern", "pauper", "commander"
    public var includeBanned: Bool     // also include cards banned in the format

    public init(format: String, includeBanned: Bool = false) {
        self.format = format
        self.includeBanned = includeBanned
    }
}

/// A declarative description of a card filter (DESIGN.md §5 axes). The same value drives both
/// `count` (eligible-count / odds) and `fetchAll` — so the displayed count always matches the pool.
public struct CardQuery: Sendable, Hashable {
    /// Exact mana value (the chosen CMC). `nil` = any MV (used by Search).
    public var manaValue: Int?

    /// Match-ANY card types (front-face membership via `card_type_map`). Empty = no type restriction.
    public var types: Set<String>

    /// Exclude lands from the result ("All" never returns a land; nonland buckets).
    public var excludeLand: Bool

    /// Restrict to lands only (the land bucket). Combined with `excludeLand=false`.
    public var landOnly: Bool

    /// Exclude basic lands (the land bucket is nonbasic-only — basics are the physical deck, §6).
    public var excludeBasic: Bool

    /// Color-pool subset filter. `nil` = no color restriction (default "all colors").
    public var colorPool: ColorPool?

    /// Match-ANY rarities (e.g. {"common"} for Pauper Momir). Empty = any rarity.
    public var rarities: Set<String>

    /// Format-legality axis. `nil` = all cards.
    public var format: FormatLegality?

    /// Local Custom banlist: oracle_ids to exclude (the seed DB is read-only, so the banlist is a filter).
    public var bannedOracleIDs: Set<String>

    /// Honor `rng_eligible` (true for generation; false for Search — tokens/emblems searchable).
    public var rngEligibleOnly: Bool

    /// Free-text search across name / type line / oracle text. `nil` = no text filter.
    public var searchText: String?

    public init(
        manaValue: Int? = nil,
        types: Set<String> = [],
        excludeLand: Bool = false,
        landOnly: Bool = false,
        excludeBasic: Bool = false,
        colorPool: ColorPool? = nil,
        rarities: Set<String> = [],
        format: FormatLegality? = nil,
        bannedOracleIDs: Set<String> = [],
        rngEligibleOnly: Bool = true,
        searchText: String? = nil
    ) {
        self.manaValue = manaValue
        self.types = types
        self.excludeLand = excludeLand
        self.landOnly = landOnly
        self.excludeBasic = excludeBasic
        self.colorPool = colorPool
        self.rarities = rarities
        self.format = format
        self.bannedOracleIDs = bannedOracleIDs
        self.rngEligibleOnly = rngEligibleOnly
        self.searchText = searchText
    }

    /// Convenience for a Search query: any MV, ignore `rng_eligible` (tokens/emblems included).
    public static func search(_ text: String) -> CardQuery {
        CardQuery(rngEligibleOnly: false, searchText: text)
    }
}
