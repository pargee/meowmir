import Foundation
import CardDB

/// Which side of the on-screen card object is showing (DESIGN.md §8 "Two-sided card flip").
public enum CardSide: Equatable, Sendable {
    case face(Int)   // a real card face (front = 0; back face for DFCs)
    case cardBack    // the card-back art (single-faced flip-to-back + the face-down state)
}

/// The reveal → flip state machine for the shared on-screen card (DESIGN.md §8). Reveal is the deliberate
/// first turn-over (never automatic); flip then toggles the two-sided object. Double-faced cards
/// (transform / modal_dfc) flip between faces; single-faced cards flip face ⟷ our card back.
public final class FlipState {
    public enum Stage: Equatable, Sendable { case faceDown, revealed }

    public private(set) var stage: Stage = .faceDown
    public private(set) var side: CardSide = .cardBack

    private let sides: [CardSide]
    private var index = 0

    public init(faceCount: Int, isDoubleFaced: Bool) {
        if isDoubleFaced, faceCount >= 2 {
            sides = [.face(0), .face(1)]
        } else {
            sides = [.face(0), .cardBack]
        }
    }

    /// Build from a card: transform & modal_dfc are double-faced (flip = other face).
    public convenience init(card: Card, faceCount: Int) {
        let dfc = (card.layout == "transform" || card.layout == "modal_dfc") && faceCount >= 2
        self.init(faceCount: faceCount, isDoubleFaced: dfc)
    }

    /// The deliberate first turn-over: face-down → the front face. Never automatic; idempotent.
    public func reveal() {
        guard stage == .faceDown else { return }
        stage = .revealed
        index = 0
        side = sides[0]
    }

    /// Toggle the two-sided object — only available after reveal.
    public func flip() {
        guard stage == .revealed else { return }
        index = (index + 1) % sides.count
        side = sides[index]
    }
}
