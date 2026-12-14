import Foundation

/// A parsed mana/ability symbol (DESIGN.md §8). Covers numerals, WUBRG, {C}, {X}, hybrid {G/W},
/// twobrid {2/U}, Phyrexian {U/P}, snow {S}, and tap/untap; anything else is preserved verbatim.
public enum ManaToken: Equatable, Sendable {
    case generic(Int)       // {2}
    case variable(String)   // {X} {Y} {Z}
    case color(String)      // {W} {U} {B} {R} {G}
    case colorless          // {C}
    case snow               // {S}
    case hybrid([String])   // {G/W} -> ["G","W"]; {2/U} -> ["2","U"]; {U/P} -> ["U","P"]
    case tap                // {T}
    case untap              // {Q}
    case other(String)      // {E}, {PW}, etc.

    /// Plain-text shorthand for text mode (`{1}{U}{U}` → "1UU", `{2}{R}:` ability → "2R:").
    public var shorthand: String {
        switch self {
        case .generic(let n): return "\(n)"
        case .variable(let v): return v
        case .color(let c): return c
        case .colorless: return "C"
        case .snow: return "S"
        case .hybrid(let parts): return parts.joined(separator: "/")
        case .tap: return "T"
        case .untap: return "Q"
        case .other(let s): return s
        }
    }

    /// The short label drawn inside a placeholder pip glyph in symbol mode.
    public var glyphLabel: String { shorthand }

    /// The pip's width in symbol mode. Hybrids ({G/W}, {2/U}, {U/P}) are pill-shaped so the full "G/W" fits
    /// without the slash being clipped; every other symbol is a square pip. Shared by the measurer and the
    /// renderer so layout reserves the right width.
    public func pipWidth(_ size: TextSize) -> Int {
        let m = GridMetrics.of(size)
        if case .hybrid = self { return m.symbol + 2 * m.char }
        return m.symbol
    }

    public static func classify(_ inner: String) -> ManaToken {
        let s = inner.uppercased()
        if s.isEmpty { return .other(inner) }
        if let n = Int(s) { return .generic(n) }
        if s.contains("/") { return .hybrid(s.split(separator: "/").map(String.init)) }
        switch s {
        case "X", "Y", "Z": return .variable(s)
        case "W", "U", "B", "R", "G": return .color(s)
        case "C": return .colorless
        case "S": return .snow
        case "T": return .tap
        case "Q": return .untap
        default: return .other(s)
        }
    }

    /// Parse a pure mana cost string, e.g. "{1}{U}{U}" → [.generic(1), .color("U"), .color("U")].
    public static func parseCost(_ cost: String) -> [ManaToken] {
        TextRun.parse(cost).compactMap { if case .symbol(let t) = $0 { return t } else { return nil } }
    }
}

/// A run within a line of rendered text: literal text or an embedded symbol. Lets the cost line and inline
/// oracle symbols share one measurement/draw path (glyphs in symbol mode, shorthand in text mode).
public enum TextRun: Equatable, Sendable {
    case text(String)
    case symbol(ManaToken)

    /// Split a string into text/symbol runs by `{…}` groups. "{T}, {2}{R}: deal" →
    /// [.symbol(tap), .text(", "), .symbol(2), .symbol(R), .text(": deal")].
    public static func parse(_ s: String) -> [TextRun] {
        var runs: [TextRun] = []
        var text = ""
        var i = s.startIndex
        func flush() { if !text.isEmpty { runs.append(.text(text)); text = "" } }
        while i < s.endIndex {
            if s[i] == "{", let close = s[i...].firstIndex(of: "}") {
                flush()
                let inner = String(s[s.index(after: i)..<close])
                runs.append(.symbol(ManaToken.classify(inner)))
                i = s.index(after: close)
            } else {
                text.append(s[i])
                i = s.index(after: i)
            }
        }
        flush()
        return runs
    }

    /// Collapse runs to plain text (text mode): symbols become their shorthand.
    public static func flattenToText(_ runs: [TextRun]) -> String {
        runs.map {
            switch $0 {
            case .text(let t): return t
            case .symbol(let sym): return sym.shorthand
            }
        }.joined()
    }
}
