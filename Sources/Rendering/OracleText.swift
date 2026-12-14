import Foundation

/// Templating for oracle text (DESIGN.md §8, §14): keep ability/chapter line breaks (never a flat string
/// dump), optionally strip italic reminder text (the parentheticals), and drop flavor text (we don't store
/// it). Loyalty abilities (`+1:` / `−3:`) and saga chapters arrive already line-broken from Scryfall.
public enum OracleText {

    /// Split into rendered lines. `stripReminder` removes parenthetical reminder text.
    public static func template(_ text: String, stripReminder: Bool) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { stripReminder ? removeReminders(String($0)) : String($0) }
            .map { collapseSpaces($0) }
            .filter { !$0.isEmpty }
    }

    /// Remove balanced-parenthesis reminder text, e.g. "Flying (It can't be blocked...)" → "Flying".
    static func removeReminders(_ line: String) -> String {
        var out = ""
        var depth = 0
        for ch in line {
            if ch == "(" { depth += 1; continue }
            if ch == ")" { if depth > 0 { depth -= 1 }; continue }
            if depth == 0 { out.append(ch) }
        }
        return out
    }

    static func collapseSpaces(_ s: String) -> String {
        let parts = s.split(whereSeparator: { $0 == " " || $0 == "\t" })
        return parts.joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }
}
