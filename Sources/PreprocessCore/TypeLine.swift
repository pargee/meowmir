import Foundation

/// Parses a card's `type_line` into the match-any **set** of card types (DESIGN.md §4, §14).
public enum TypeLine {

    /// Supertypes are stripped (they are not card types). "Token" is treated as a strippable prefix so a
    /// "Token Creature" parses to {creature} — token-ness is carried by the `is_token` flag instead.
    private static let supertypes: Set<String> = [
        "basic", "legendary", "ongoing", "snow", "world", "host", "elite", "token",
    ]

    /// Old "Tribal" was renamed to "Kindred"; normalize both to the same card type.
    private static let aliases: [String: String] = ["tribal": "kindred"]

    /// The em-dash Scryfall uses to separate types from subtypes.
    private static let emDash: Character = "\u{2014}"

    /// Parse one face's type line (no "//") into a sorted, deduplicated set of lowercase card types.
    /// "Legendary Creature — Goblin" → ["creature"]; "Artifact Creature — Golem" → ["artifact","creature"];
    /// "Tribal Instant — Arcane" → ["instant","kindred"].
    public static func cardTypes(_ typeLine: String?) -> [String] {
        guard let typeLine, !typeLine.isEmpty else { return [] }
        // Drop everything after the em-dash (the subtypes).
        let head = typeLine.split(separator: emDash, maxSplits: 1).first.map(String.init) ?? typeLine
        var set = Set<String>()
        for raw in head.split(whereSeparator: { $0 == " " || $0 == "\u{00A0}" }) {
            let word = raw.lowercased()
            if word.isEmpty || supertypes.contains(word) { continue }
            set.insert(aliases[word] ?? word)
        }
        return set.sorted()
    }

    /// The front face's type line for a possibly multi-faced top-level `type_line` ("A // B" → "A").
    public static func frontFace(_ typeLine: String?) -> String? {
        guard let typeLine else { return nil }
        if let range = typeLine.range(of: " // ") {
            return String(typeLine[..<range.lowerBound])
        }
        return typeLine
    }

    public static func isLand(_ cardTypes: [String]) -> Bool { cardTypes.contains("land") }

    /// Basic land = the "Basic" supertype present on a land face ("Basic Land — Forest", "Basic Snow Land").
    public static func isBasicLand(faceTypeLine: String?, cardTypes: [String]) -> Bool {
        guard isLand(cardTypes), let line = faceTypeLine?.lowercased() else { return false }
        // Look only at the supertype/type portion before the em-dash.
        let head = line.split(separator: emDash, maxSplits: 1).first.map(String.init) ?? line
        return head.split(separator: " ").contains("basic")
    }
}
