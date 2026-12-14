import Foundation

/// A castable color (DESIGN.md §5 color axis). Colorless is modeled separately via ``ColorlessMode``.
public enum Color: String, CaseIterable, Sendable, Hashable, Codable {
    case white = "W", blue = "U", black = "B", red = "R", green = "G"
    public var letter: String { rawValue }
}

/// How the colorless ({C}) cards interact with a color pool (DESIGN.md §5).
public enum ColorlessMode: String, Sendable, Hashable, Codable {
    case include   // colorless cards are castable with any mana — included by default
    case exclude   // drop colorless cards
    case only      // colorless cards only
}

/// A per-generation color pool with "castable within your colors" (subset) semantics (DESIGN.md §5):
/// a card is eligible iff its colors ⊆ the pool. A `nil` pool means no color restriction.
public struct ColorPool: Sendable, Hashable, Codable {
    public var colors: Set<Color>
    public var colorlessMode: ColorlessMode

    public init(colors: Set<Color>, colorlessMode: ColorlessMode = .include) {
        self.colors = colors
        self.colorlessMode = colorlessMode
    }

    /// Colors NOT in the pool — a card containing any of these is off-color and excluded.
    public var offColors: [Color] {
        Color.allCases.filter { !colors.contains($0) }
    }
}
