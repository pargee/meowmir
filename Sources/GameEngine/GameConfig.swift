import Foundation
import CardDB

/// The two game modes (DESIGN.md §5).
public enum GameMode: String, Sendable, Equatable, Codable {
    case classic   // creatures only, raw format-legal pool, no land generation — the headline mode
    case custom    // every axis configurable
}

/// A complete game configuration — mode plus the Custom axes (DESIGN.md §5, §9). Drives which buckets
/// exist and what "All" means.
public struct GameConfig: Sendable, Equatable, Codable {
    public var mode: GameMode
    /// Nonland card types that bound the pool and populate "All".
    public var allowedTypes: Set<String>
    /// Maximum generatable mana value (the CMC cap).
    public var mvCap: Int
    /// Whether the land bucket is available at all (Custom only).
    public var landBucketEnabled: Bool
    /// The single CMC at which a random nonbasic land is offered (default 4, §6).
    public var landCost: Int
    /// Default color pool; `nil` = all colors (no restriction).
    public var defaultColorPool: ColorPool?
    /// Match-any rarity filter; empty = any.
    public var rarities: Set<String>
    /// Format-legality axis; `nil` = all cards.
    public var format: FormatLegality?
    /// Local banlist of oracle_ids (ships empty).
    public var banlist: Set<String>
    /// Sample without replacement within the session.
    public var noRepeats: Bool
    /// Minimum eligible cards required before a selection is allowed (DESIGN.md §5 anti-"cheaty" guard):
    /// a bucket with fewer than this many cards is disallowed/greyed. Default 1 (only empty buckets blocked);
    /// raise it to forbid near-deterministic single-card buckets.
    public var minEligible: Int
    /// Ring-buffer storage capacity for history.
    public var historyCapacity: Int

    public init(
        mode: GameMode, allowedTypes: Set<String>, mvCap: Int = 16, landBucketEnabled: Bool,
        landCost: Int = 4, defaultColorPool: ColorPool? = nil, rarities: Set<String> = [],
        format: FormatLegality? = nil, banlist: Set<String> = [], noRepeats: Bool = false,
        minEligible: Int = 1, historyCapacity: Int = 200
    ) {
        self.mode = mode; self.allowedTypes = allowedTypes; self.mvCap = mvCap
        self.landBucketEnabled = landBucketEnabled; self.landCost = landCost
        self.defaultColorPool = defaultColorPool; self.rarities = rarities; self.format = format
        self.banlist = banlist; self.noRepeats = noRepeats; self.minEligible = minEligible
        self.historyCapacity = historyCapacity
    }

    /// The standard nonland card types (Custom default "allowed types").
    public static let standardNonlandTypes: Set<String> =
        ["creature", "artifact", "enchantment", "instant", "sorcery", "planeswalker", "battle"]

    /// Classic Momir — creatures only, no land generation, raw legal pool.
    public static let classic = GameConfig(
        mode: .classic, allowedTypes: ["creature"], landBucketEnabled: false)

    /// Custom defaults — all standard types, land bucket on, all colors.
    public static let customDefault = GameConfig(
        mode: .custom, allowedTypes: standardNonlandTypes, landBucketEnabled: true)
}

/// Which type(s) the player chose for a generation (DESIGN.md §5): a single type, a multi-select, or All.
public enum TypeSelection: Sendable, Equatable, Codable {
    case all
    case types(Set<String>)
}

/// One generation request — the CMC, type, colors, and whether the Land chip was chosen (DESIGN.md §16).
public struct Selection: Sendable, Equatable {
    public var manaValue: Int
    public var typeSelection: TypeSelection
    /// Per-pull color override; `nil` = use the config's default pool.
    public var colors: ColorPool?
    /// Land chip — only valid when `manaValue == config.landCost` (§6).
    public var landSelected: Bool

    public init(manaValue: Int, typeSelection: TypeSelection = .all, colors: ColorPool? = nil,
                landSelected: Bool = false) {
        self.manaValue = manaValue; self.typeSelection = typeSelection
        self.colors = colors; self.landSelected = landSelected
    }

    /// The concrete nonland type set this selection resolves to, bounded by the allowed pool.
    func resolvedTypes(_ config: GameConfig) -> Set<String> {
        switch typeSelection {
        case .all: return config.allowedTypes
        case .types(let chosen): return chosen.intersection(config.allowedTypes)
        }
    }

    func resolvedColors(_ config: GameConfig) -> ColorPool? {
        colors ?? config.defaultColorPool
    }
}
