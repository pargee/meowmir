import Foundation
import GRDB

/// A slim card row (DESIGN.md §4), mirroring the `card` table the preprocessor emits.
/// `cardTypes` is the comma-joined match-any set; per-face data lives in ``CardFace``.
public struct Card: Codable, FetchableRecord, PersistableRecord, Equatable, Identifiable, Sendable {
    public var oracleID: String
    public var scryfallID: String
    public var name: String
    public var manaValue: Int
    public var manaCost: String
    public var typeLine: String
    public var cardTypes: String
    public var oracleText: String
    public var power: String?
    public var toughness: String?
    public var loyalty: String?
    public var colors: String
    public var colorIdentity: String
    public var rarity: String
    public var legalities: String
    public var layout: String
    public var artCropURI: String?
    public var imageURI: String?
    public var isLand: Bool
    public var isBasicLand: Bool
    public var isToken: Bool
    public var rngEligible: Bool
    public var banned: Bool

    public var id: String { oracleID }

    /// The match-any card-type set as parsed values (e.g. ["artifact","creature"]).
    public var typeSet: [String] {
        cardTypes.split(separator: ",").map(String.init)
    }

    public static let databaseTableName = "card"

    enum CodingKeys: String, CodingKey {
        case oracleID = "oracle_id"
        case scryfallID = "scryfall_id"
        case name
        case manaValue = "mana_value"
        case manaCost = "mana_cost"
        case typeLine = "type_line"
        case cardTypes = "card_types"
        case oracleText = "oracle_text"
        case power, toughness, loyalty, colors
        case colorIdentity = "color_identity"
        case rarity, legalities, layout
        case artCropURI = "art_crop_uri"
        case imageURI = "image_uri"
        case isLand = "is_land"
        case isBasicLand = "is_basic_land"
        case isToken = "is_token"
        case rngEligible = "rng_eligible"
        case banned
    }
}

/// A per-face row (DESIGN.md §4) for multi-face layouts (transform / modal_dfc / split / adventure / flip).
public struct CardFace: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
    public var oracleID: String
    public var faceIndex: Int
    public var name: String
    public var manaCost: String
    public var typeLine: String
    public var cardTypes: String
    public var oracleText: String
    public var power: String?
    public var toughness: String?
    public var loyalty: String?
    public var artCropURI: String?
    public var imageURI: String?

    public static let databaseTableName = "card_face"

    enum CodingKeys: String, CodingKey {
        case oracleID = "oracle_id"
        case faceIndex = "face_index"
        case name
        case manaCost = "mana_cost"
        case typeLine = "type_line"
        case cardTypes = "card_types"
        case oracleText = "oracle_text"
        case power, toughness, loyalty
        case artCropURI = "art_crop_uri"
        case imageURI = "image_uri"
    }
}
