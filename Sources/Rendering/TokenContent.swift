import Foundation
import CardDB

/// One renderable face of a token.
public struct TokenFace: Sendable, Equatable {
    public var name: String
    public var manaCost: String
    public var typeLine: String
    public var oracleText: String
    public var powerToughness: String?   // "5/3", "*/1+*"; nil for non-creatures
    public var loyalty: String?
    public var hasArt: Bool               // art available to dither (image passed to the renderer separately)

    public init(name: String, manaCost: String, typeLine: String, oracleText: String,
                powerToughness: String?, loyalty: String?, hasArt: Bool) {
        self.name = name; self.manaCost = manaCost; self.typeLine = typeLine
        self.oracleText = oracleText; self.powerToughness = powerToughness
        self.loyalty = loyalty; self.hasArt = hasArt
    }
}

/// What the renderer draws: one face normally, or two faces for a `transform` card printed in fold mode
/// (DESIGN.md §8). Built from a CardDB ``Card`` plus its faces.
public struct TokenContent: Sendable, Equatable {
    public var faces: [TokenFace]
    /// `transform` cards print BOTH sides (fold mode); everything else prints the single selected face.
    public var foldBothSides: Bool

    public init(faces: [TokenFace], foldBothSides: Bool) {
        self.faces = faces; self.foldBothSides = foldBothSides
    }

    static func powerToughness(_ power: String?, _ toughness: String?) -> String? {
        guard let power, let toughness else { return nil }
        return "\(power)/\(toughness)"
    }

    public static func face(from c: Card) -> TokenFace {
        TokenFace(name: c.name, manaCost: c.manaCost, typeLine: c.typeLine, oracleText: c.oracleText,
                  powerToughness: powerToughness(c.power, c.toughness), loyalty: c.loyalty,
                  hasArt: c.artCropURI != nil || c.imageURI != nil)
    }

    public static func face(from f: CardFace) -> TokenFace {
        TokenFace(name: f.name, manaCost: f.manaCost, typeLine: f.typeLine, oracleText: f.oracleText,
                  powerToughness: powerToughness(f.power, f.toughness), loyalty: f.loyalty,
                  hasArt: f.artCropURI != nil || f.imageURI != nil)
    }

    /// Build the content for a generated/selected card. `transform` → both faces (fold); modal_dfc /
    /// adventure / split / single-faced → just the selected face (DESIGN.md §8).
    public static func build(card: Card, faces: [CardFace], selectedFaceIndex: Int = 0) -> TokenContent {
        let isFold = card.layout == "transform" && faces.count >= 2
        if isFold {
            let front = faces.first { $0.faceIndex == 0 }.map(face(from:)) ?? face(from: card)
            if let back = faces.first(where: { $0.faceIndex == 1 }).map(face(from:)) {
                return TokenContent(faces: [front, back], foldBothSides: true)
            }
            return TokenContent(faces: [front], foldBothSides: false)
        }
        if let selected = faces.first(where: { $0.faceIndex == selectedFaceIndex }) {
            return TokenContent(faces: [face(from: selected)], foldBothSides: false)
        }
        return TokenContent(faces: [face(from: card)], foldBothSides: false)
    }
}
