import Foundation

/// The slim card record written to SQLite (DESIGN.md §4). One row per `oracle_id`.
public struct SlimCard: Equatable, Sendable {
    public var oracleID: String
    public var scryfallID: String
    public var name: String
    public var manaValue: Int               // bucketed MV — front face for multi-face layouts
    public var manaCost: String
    public var typeLine: String
    public var cardTypes: [String]          // sorted set, match-ANY; supertypes + subtypes stripped
    public var oracleText: String
    public var power: String?               // text — may be "*", "1+*", "X"
    public var toughness: String?
    public var loyalty: String?
    public var colors: String               // WUBRG order, "" = colorless
    public var colorIdentity: String        // WUBRG order
    public var rarity: String
    public var legalities: String           // compact JSON (statuses != not_legal), sorted keys
    public var layout: String
    public var artCropURI: String?
    public var imageURI: String?
    public var isLand: Bool
    public var isBasicLand: Bool
    public var isToken: Bool
    public var rngEligible: Bool            // false for tokens/emblems/non-real layouts + pure-X (still searchable)
    public var banned: Bool                 // local Custom banlist; always false at build time

    public init(
        oracleID: String, scryfallID: String, name: String, manaValue: Int, manaCost: String,
        typeLine: String, cardTypes: [String], oracleText: String, power: String?, toughness: String?,
        loyalty: String?, colors: String, colorIdentity: String, rarity: String, legalities: String,
        layout: String, artCropURI: String?, imageURI: String?, isLand: Bool, isBasicLand: Bool,
        isToken: Bool, rngEligible: Bool, banned: Bool = false
    ) {
        self.oracleID = oracleID; self.scryfallID = scryfallID; self.name = name
        self.manaValue = manaValue; self.manaCost = manaCost; self.typeLine = typeLine
        self.cardTypes = cardTypes; self.oracleText = oracleText; self.power = power
        self.toughness = toughness; self.loyalty = loyalty; self.colors = colors
        self.colorIdentity = colorIdentity; self.rarity = rarity; self.legalities = legalities
        self.layout = layout; self.artCropURI = artCropURI; self.imageURI = imageURI
        self.isLand = isLand; self.isBasicLand = isBasicLand; self.isToken = isToken
        self.rngEligible = rngEligible; self.banned = banned
    }
}

/// A per-face row for multi-face layouts (DESIGN.md §4): transform / modal_dfc / split / adventure / flip.
public struct SlimFace: Equatable, Sendable {
    public var oracleID: String
    public var faceIndex: Int               // 0 front, 1 back
    public var name: String
    public var manaCost: String
    public var typeLine: String
    public var cardTypes: [String]
    public var oracleText: String
    public var power: String?
    public var toughness: String?
    public var loyalty: String?
    public var artCropURI: String?
    public var imageURI: String?

    public init(
        oracleID: String, faceIndex: Int, name: String, manaCost: String, typeLine: String,
        cardTypes: [String], oracleText: String, power: String?, toughness: String?, loyalty: String?,
        artCropURI: String?, imageURI: String?
    ) {
        self.oracleID = oracleID; self.faceIndex = faceIndex; self.name = name
        self.manaCost = manaCost; self.typeLine = typeLine; self.cardTypes = cardTypes
        self.oracleText = oracleText; self.power = power; self.toughness = toughness
        self.loyalty = loyalty; self.artCropURI = artCropURI; self.imageURI = imageURI
    }
}

/// One transformed card plus its faces and any diagnostics the transformer wants to surface.
public struct TransformResult: Sendable {
    public var card: SlimCard
    public var faces: [SlimFace]
    public init(card: SlimCard, faces: [SlimFace]) { self.card = card; self.faces = faces }
}
