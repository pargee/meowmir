import Foundation

/// Pure transformation: Scryfall card → slim record(s), applying the §3/§4/§5 resolved semantics.
/// No I/O — this is the unit under golden test.
public enum CardTransformer {

    /// Layouts dropped from the DB entirely — not merely made RNG-ineligible.
    ///
    /// True for Scryfall rows that aren't gameplay objects at all — Art Series prints, theme "front cards",
    /// ad cards, checklist halves. Their giveaway is a type line that is empty or literally "Card"
    /// ("Card // Card" for the two-faced ones), which is also how they render in Search.
    ///
    /// This is deliberately a *content* rule rather than a list of layouts. Layout names are the thing that
    /// keeps changing — `art_series` was known and excluded, then `front_card` appeared and sailed straight
    /// through — whereas "has no type line" identifies the whole class regardless of what Scryfall calls it
    /// next. Real non-castable cards keep a type line ("Vanguard", "Token Creature — …", "Emblem") and are
    /// unaffected; tokens and emblems stay, because those are worth printing.
    static func isNonGameplayFiller(_ card: ScryfallCard) -> Bool {
        var lines: [String] = []
        if let line = card.typeLine { lines.append(line) }
        for face in card.cardFaces ?? [] { if let line = face.typeLine { lines.append(line) } }

        let parts = lines
            .flatMap { $0.split(separator: "/") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        guard !parts.isEmpty else { return true }
        return parts.allSatisfy { $0.caseInsensitiveCompare("Card") == .orderedSame }
    }

    /// Layouts whose cards are real-but-non-castable: kept in the DB (searchable) but never rolled (§3).
    static let rngIneligibleLayouts: Set<String> = [
        "token", "emblem", "planar", "scheme", "vanguard", "double_faced_token",
    ]

    /// Layouts we render with `is_token` semantics (printable tokens/emblems).
    static let tokenLayouts: Set<String> = ["token", "emblem", "double_faced_token"]

    /// Set types excluded from the RNG pool unless explicitly enabled (§3).
    static let rngIneligibleSetTypes: Set<String> = ["funny", "memorabilia", "alchemy"]

    /// Layouts the preprocessor recognizes. Anything else is logged as unknown (and treated defensively as a
    /// normal single-faced castable card) — never a crash.
    static let knownLayouts: Set<String> = [
        "normal", "split", "flip", "transform", "modal_dfc", "meld", "leveler", "class", "case", "saga",
        "adventure", "mutate", "prototype", "battle", "planar", "scheme", "vanguard", "token",
        "double_faced_token", "emblem", "augment", "host", "art_series", "reversible_card", "phenomenon",
        // Added after the 2026-08 resync surfaced them as unknown: `prepare` is an adventure-shaped
        // creature/sorcery pair; `front_card` is a theme card, dropped by `isNonGameplayFiller`.
        "prepare", "front_card",
    ]

    public struct Diagnostics: Sendable {
        public var inputCount = 0
        public var emitted = 0
        public var skippedMissingOracleID = 0
        public var droppedFiller = 0
        public var rngIneligible = 0
        public var unknownLayouts: [String: Int] = [:]
        public init() {}
    }

    /// Accumulates transformed cards one at a time so the caller can stream a bulk export rather than
    /// holding every decoded `ScryfallCard` in memory at once (see `Pipeline.forEachCard`). Only the slim
    /// results are retained, which are a fraction of the size of the Scryfall objects they come from.
    public struct Accumulator {
        private var diag = Diagnostics()
        private var byOracle: [String: TransformResult] = [:]

        public init() { byOracle.reserveCapacity(40_000) }

        public mutating func add(_ card: ScryfallCard) {
            diag.inputCount += 1
            let layout = (card.layout ?? "normal").lowercased()
            if !knownLayouts.contains(layout) {
                diag.unknownLayouts[layout, default: 0] += 1
            }
            if isNonGameplayFiller(card) {
                diag.droppedFiller += 1
                return
            }
            guard let result = transform(card, layout: layout) else {
                diag.skippedMissingOracleID += 1
                return
            }
            // One row per oracle_id — first occurrence wins (input is already oracle-deduped, but be safe).
            if byOracle[result.card.oracleID] == nil {
                byOracle[result.card.oracleID] = result
                if !result.card.rngEligible { diag.rngIneligible += 1 }
            }
        }

        /// Output is sorted by `oracle_id` for deterministic DB writes (§15: golden).
        public mutating func finish() -> (results: [TransformResult], diagnostics: Diagnostics) {
            let results = byOracle.values.sorted { $0.card.oracleID < $1.card.oracleID }
            diag.emitted = results.count
            return (results, diag)
        }
    }

    /// Transform a whole batch. Convenience over `Accumulator` for callers that already hold every card.
    public static func transformAll(_ cards: [ScryfallCard]) -> (results: [TransformResult], diagnostics: Diagnostics) {
        var accumulator = Accumulator()
        for card in cards { accumulator.add(card) }
        return accumulator.finish()
    }

    /// Transform a single card. Returns nil only when there is no usable `oracle_id` to key on.
    public static func transform(_ card: ScryfallCard, layout rawLayout: String? = nil) -> TransformResult? {
        let layout = (rawLayout ?? card.layout ?? "normal").lowercased()
        let faces = card.cardFaces ?? []
        let hasFaces = faces.count >= 2

        guard let oracleID = card.oracleID ?? faces.first?.oracleID, !oracleID.isEmpty else { return nil }

        // The "front face" supplies the card-level billing fields (front-face MV for MDFC, §5).
        let front = hasFaces ? faces[0] : nil
        let frontManaCost = front?.manaCost ?? card.manaCost ?? ""
        let frontTypeLine = front?.typeLine ?? TypeLine.frontFace(card.typeLine)

        let cardTypes = TypeLine.cardTypes(frontTypeLine)
        let manaValue = ManaCost.manaValue(frontManaCost)
        let pureX = ManaCost.isPureX(frontManaCost)

        let isLand = TypeLine.isLand(cardTypes)
        let isBasic = TypeLine.isBasicLand(faceTypeLine: frontTypeLine, cardTypes: cardTypes)
        let isToken = Self.tokenLayouts.contains(layout)

        let rngEligible = computeRNGEligible(
            card: card, layout: layout, pureX: pureX, isLand: isLand,
            hasNoManaCost: frontManaCost.isEmpty)

        let slim = SlimCard(
            oracleID: oracleID,
            scryfallID: card.id ?? "",
            name: card.name ?? front?.name ?? "",
            manaValue: manaValue,
            manaCost: frontManaCost,
            typeLine: card.typeLine ?? frontTypeLine ?? "",
            cardTypes: cardTypes,
            oracleText: front?.oracleText ?? card.oracleText ?? "",
            power: front?.power ?? card.power,
            toughness: front?.toughness ?? card.toughness,
            loyalty: front?.loyalty ?? card.loyalty,
            colors: colorString(card.colors ?? unionFaceColors(faces) ?? front?.colors),
            colorIdentity: colorString(card.colorIdentity),
            rarity: card.rarity ?? "",
            legalities: compactLegalities(card.legalities),
            layout: layout,
            artCropURI: front?.imageURIs?.artCrop ?? card.imageURIs?.artCrop,
            imageURI: front?.imageURIs?.fullImage ?? card.imageURIs?.fullImage,
            isLand: isLand,
            isBasicLand: isBasic,
            isToken: isToken,
            rngEligible: rngEligible
        )

        var faceRows: [SlimFace] = []
        if hasFaces {
            for (i, face) in faces.enumerated() {
                let ft = face.typeLine
                faceRows.append(SlimFace(
                    oracleID: oracleID,
                    faceIndex: i,
                    name: face.name ?? "",
                    manaCost: face.manaCost ?? "",
                    typeLine: ft ?? "",
                    cardTypes: TypeLine.cardTypes(ft),
                    oracleText: face.oracleText ?? "",
                    power: face.power,
                    toughness: face.toughness,
                    loyalty: face.loyalty,
                    artCropURI: face.imageURIs?.artCrop,
                    imageURI: face.imageURIs?.fullImage
                ))
            }
        }

        return TransformResult(card: slim, faces: faceRows)
    }

    // MARK: - Helpers

    static func computeRNGEligible(
        card: ScryfallCard, layout: String, pureX: Bool, isLand: Bool, hasNoManaCost: Bool
    ) -> Bool {
        if rngIneligibleLayouts.contains(layout) { return false }
        if let st = card.setType?.lowercased(), rngIneligibleSetTypes.contains(st) { return false }
        if card.digital == true { return false }
        if let name = card.name, name.hasPrefix("A-") { return false }   // Arena rebalanced
        if pureX { return false }
        // A non-land card with no mana cost isn't castable — it's created/summoned (meld results like
        // Hanweir, suspend/cascade-only cards, etc.). Keep it searchable/printable but never roll it (§3/§5).
        if !isLand && hasNoManaCost { return false }
        return true
    }

    static let wubrgOrder = "WUBRG"

    /// Reduce a Scryfall color array to a stable WUBRG-ordered string. "" = colorless.
    static func colorString(_ colors: [String]?) -> String {
        guard let colors else { return "" }
        let upper = Set(colors.map { $0.uppercased() })
        return String(wubrgOrder.filter { upper.contains(String($0)) })
    }

    static func unionFaceColors(_ faces: [ScryfallCard.Face]) -> [String]? {
        let all = faces.compactMap { $0.colors }.flatMap { $0 }
        return all.isEmpty ? nil : all
    }

    /// Compact, deterministic legalities: keep only statuses != "not_legal", sorted keys, JSON object.
    static func compactLegalities(_ legalities: [String: String]?) -> String {
        guard let legalities else { return "{}" }
        let kept = legalities.filter { $0.value != "not_legal" }
        if kept.isEmpty { return "{}" }
        let data = (try? JSONSerialization.data(withJSONObject: kept, options: [.sortedKeys])) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}
