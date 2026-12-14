import Foundation

/// Relevance ranking for the Search typeahead (ADR-0014): partial-match-anywhere on the card name, ordered
/// exact > prefix > word-start > substring, tie-broken by shorter name then alphabetical. No fuzzy/typo
/// tolerance in v1 (matches the ManaBox/TCGplayer feel). Pure → unit-tested.
public enum SearchRanker {

    /// Lower is better; `nil` means no match.
    public static func score(name: String, query: String) -> Int? {
        let n = name.lowercased()
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return nil }
        if n == q { return 0 }
        if n.hasPrefix(q) { return 1 }
        if n.split(separator: " ").contains(where: { $0.hasPrefix(q) }) { return 2 }
        if n.contains(q) { return 3 }
        return nil
    }

    public static func rank(_ cards: [Card], query: String, limit: Int) -> [Card] {
        cards.compactMap { card in score(name: card.name, query: query).map { (card, $0) } }
            .sorted { a, b in
                if a.1 != b.1 { return a.1 < b.1 }
                if a.0.name.count != b.0.name.count { return a.0.name.count < b.0.name.count }
                return a.0.name < b.0.name
            }
            .prefix(limit)
            .map { $0.0 }
    }
}
