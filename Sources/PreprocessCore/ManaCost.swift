import Foundation

/// Parses Scryfall `mana_cost` strings and implements the X-spell rule (DESIGN.md §3).
public enum ManaCost {

    /// Tokenize "{1}{U}{U}" / "{X}{R}" / "{2/U}{G/W}{U/P}{S}" into the inner symbol strings
    /// (without braces): ["1","U","U"], ["X","R"], ["2/U","G/W","U/P","S"].
    public static func tokens(_ cost: String?) -> [String] {
        guard let cost, !cost.isEmpty else { return [] }
        var result: [String] = []
        var inside = false
        var current = ""
        for ch in cost {
            switch ch {
            case "{": inside = true; current = ""
            case "}": if inside { result.append(current); inside = false }
            default: if inside { current.append(ch) }
            }
        }
        return result
    }

    /// True if a single symbol is a generic-X variant ({X}, {Y}, {Z}).
    private static func isGenericX(_ token: String) -> Bool {
        let t = token.uppercased()
        return t == "X" || t == "Y" || t == "Z"
    }

    /// Converted mana value of one symbol, treating X as 0 (matches Scryfall's `cmc`).
    /// Generic numerals contribute their number; hybrid {G/W} = 1; twobrid {2/U} = 2;
    /// Phyrexian {U/P} = 1; every other single pip ({W}, {C}, {S}, …) = 1; {½} = 0.
    private static func value(of token: String) -> Int {
        if isGenericX(token) { return 0 }
        // Twobrid / hybrid: split on "/" and take the max numeric-or-1 contribution.
        if token.contains("/") {
            let parts = token.split(separator: "/").map(String.init)
            var best = 1
            for p in parts {
                if let n = Int(p) { best = max(best, n) }
            }
            return best
        }
        if let n = Int(token) { return n }
        if token == "½" || token == "1/2" { return 0 }
        return 1   // any single colored/colorless/snow pip
    }

    /// Mana value computed from a cost string. X symbols count as 0, so "{X}{R}" → 1 (Fireball).
    public static func manaValue(_ cost: String?) -> Int {
        tokens(cost).reduce(0) { $0 + value(of: $1) }
    }

    /// True iff the cost is non-empty AND every symbol is a generic-X variant — i.e. pure `{X}` / `{X}{X}`
    /// (Endless One, Walking Ballista). These are excluded from the RNG pool (degenerate as an X=0 token).
    /// "{X}{G}" is NOT pure-X (a {G} pip remains) and stays eligible.
    public static func isPureX(_ cost: String?) -> Bool {
        let t = tokens(cost)
        guard !t.isEmpty else { return false }
        return t.allSatisfy(isGenericX)
    }
}
