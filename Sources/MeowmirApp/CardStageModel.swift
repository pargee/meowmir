import Foundation
import Observation
import CardDB
import GameEngine
import Rendering

/// The full-screen card moment state machine (DESIGN.md §8/§16): `rolling` (reel decel; tap = skip) →
/// `faceDown` (back graphic; print fires here if connected) → `revealed` (manual tap; **never** automatic).
/// The RNG result is already decided; the reel just dramatizes it.
@available(iOS 17, macOS 14, *)
@MainActor @Observable
public final class CardStageModel: Identifiable {
    public let id = UUID()
    public enum Phase: Equatable, Sendable { case rolling, faceDown, revealed }

    public private(set) var phase: Phase
    public private(set) var shownSide: CardSide
    public let result: GenerationResult
    public let rollDuration: TimeInterval

    private let flip: FlipState

    public init(result: GenerationResult, faces: [CardFace], reduceMotion: Bool,
                rollDuration: TimeInterval = 1.2) {
        self.result = result
        self.rollDuration = rollDuration
        self.flip = FlipState(card: result.card, faceCount: max(faces.count, 1))
        self.shownSide = flip.side
        // Reduce-motion opts straight to face-down (no reel).
        self.phase = reduceMotion ? .faceDown : .rolling
    }

    /// A tap during the roll settles it immediately (shortens, never slows).
    public func skipRoll() { if phase == .rolling { phase = .faceDown } }

    /// The reel finished decelerating on its own (~rollDuration).
    public func finishRoll() { if phase == .rolling { phase = .faceDown } }

    /// The deliberate first turn-over — only from face-down, never automatic, not gated on printing.
    public func reveal() {
        guard phase == .faceDown else { return }
        phase = .revealed
        flip.reveal()
        shownSide = flip.side
    }

    /// Toggle the two-sided object (only meaningful after reveal).
    public func flipCard() {
        flip.flip()
        shownSide = flip.side
    }
}
