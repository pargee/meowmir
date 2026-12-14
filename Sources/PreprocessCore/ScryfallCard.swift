import Foundation

/// The subset of a Scryfall `oracle_cards` object we read. Everything is optional/defensive: the bulk file
/// spans many layouts and the preprocessor must never crash on a field it didn't expect.
public struct ScryfallCard: Decodable, Sendable {
    public var oracleID: String?
    public var id: String?
    public var name: String?
    public var manaCost: String?
    public var cmc: Double?
    public var typeLine: String?
    public var oracleText: String?
    public var power: String?
    public var toughness: String?
    public var loyalty: String?
    public var colors: [String]?
    public var colorIdentity: [String]?
    public var rarity: String?
    public var legalities: [String: String]?
    public var layout: String?
    public var digital: Bool?
    public var setType: String?
    public var imageURIs: ImageURIs?
    public var cardFaces: [Face]?

    public struct ImageURIs: Decodable, Sendable {
        public var artCrop: String?
        public var normal: String?
        public var large: String?
        public var png: String?
        public var small: String?

        enum CodingKeys: String, CodingKey {
            case artCrop = "art_crop"
            case normal, large, png, small
        }

        /// Best full-card image for the on-screen reveal (§3: `normal`/`png`).
        public var fullImage: String? { normal ?? png ?? large ?? small }
    }

    public struct Face: Decodable, Sendable {
        public var oracleID: String?
        public var name: String?
        public var manaCost: String?
        public var cmc: Double?
        public var typeLine: String?
        public var oracleText: String?
        public var power: String?
        public var toughness: String?
        public var loyalty: String?
        public var colors: [String]?
        public var imageURIs: ImageURIs?

        enum CodingKeys: String, CodingKey {
            case oracleID = "oracle_id"
            case name
            case manaCost = "mana_cost"
            case cmc
            case typeLine = "type_line"
            case oracleText = "oracle_text"
            case power, toughness, loyalty, colors
            case imageURIs = "image_uris"
        }
    }

    enum CodingKeys: String, CodingKey {
        case oracleID = "oracle_id"
        case id, name
        case manaCost = "mana_cost"
        case cmc
        case typeLine = "type_line"
        case oracleText = "oracle_text"
        case power, toughness, loyalty, colors
        case colorIdentity = "color_identity"
        case rarity, legalities, layout, digital
        case setType = "set_type"
        case imageURIs = "image_uris"
        case cardFaces = "card_faces"
    }
}
