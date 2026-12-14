import Foundation

/// Mana value of a face's `mana_cost` string, used to bucket the back faces of multi-face spells
/// (DESIGN.md §5). X counts as 0, matching the preprocessor's billing. Mirrors `tools/preprocess`
/// `ManaCost.manaValue` — kept here because the engine is where rules live.
enum ManaValue {
    static func of(_ cost: String) -> Int {
        guard !cost.isEmpty else { return 0 }
        var total = 0
        var inside = false
        var token = ""
        for ch in cost {
            switch ch {
            case "{": inside = true; token = ""
            case "}":
                if inside { total += value(of: token); inside = false }
            default:
                if inside { token.append(ch) }
            }
        }
        return total
    }

    private static func value(of token: String) -> Int {
        let t = token.uppercased()
        if t == "X" || t == "Y" || t == "Z" { return 0 }
        if token.contains("/") {
            return token.split(separator: "/").compactMap { Int($0) }.max() ?? 1
        }
        if let n = Int(token) { return n }
        if token == "½" || token == "1/2" { return 0 }
        return 1
    }
}
