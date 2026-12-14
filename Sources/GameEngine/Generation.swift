import Foundation
import CardDB

/// A chooseable face in a bucket (DESIGN.md §5): the card plus which face was indexed. `faceIndex == 0` is
/// the front (single-faced cards and front-of-multi); `> 0` is an independently-chooseable back face of a
/// modal_dfc / adventure / split card.
public struct PickCandidate: Equatable, Hashable, Sendable {
    public let oracleID: String
    public let faceIndex: Int
    public init(oracleID: String, faceIndex: Int) { self.oracleID = oracleID; self.faceIndex = faceIndex }
}

/// The house-rule annotation for a generated card (DESIGN.md §5): permanents become token copies;
/// instants/sorceries are cast once.
public enum Annotation: String, Sendable, Equatable {
    case createToken   // permanent → create a token copy
    case castCopy      // instant/sorcery → cast a copy once

    /// Nonpermanent types are cast; everything else is a token copy.
    public static func forTypes(_ types: Set<String>) -> Annotation {
        types.contains("instant") || types.contains("sorcery") ? .castCopy : .createToken
    }
}

/// The outcome of a single, logged generation (DESIGN.md §5/§8): never a dead-end.
public enum GenerationOutcome: Sendable, Equatable {
    case generated(GenerationResult)
    /// No card matches this selection at all (e.g. 1-CMC Battle).
    case empty
    /// No-repeats is on and the bucket has been exhausted this session.
    case noMoreUnique
}

/// A successful pick.
public struct GenerationResult: Sendable, Equatable {
    public let card: Card
    public let faceIndex: Int
    /// The mana value billed (the selection's CMC; landCost for a land pick).
    public let manaValue: Int
    public let annotation: Annotation

    public init(card: Card, faceIndex: Int, manaValue: Int, annotation: Annotation) {
        self.card = card; self.faceIndex = faceIndex; self.manaValue = manaValue; self.annotation = annotation
    }
}

/// A history record (DESIGN.md §5): oracle_id, MV, timestamp, and an optional `playerNo` carried for the
/// future per-player feature (unused in v1).
public struct HistoryEntry: Sendable, Equatable {
    public let oracleID: String
    public let faceIndex: Int
    public let manaValue: Int
    public let timestamp: Date
    public let annotation: Annotation
    public var playerNo: Int?

    public init(oracleID: String, faceIndex: Int, manaValue: Int, timestamp: Date,
                annotation: Annotation, playerNo: Int? = nil) {
        self.oracleID = oracleID; self.faceIndex = faceIndex; self.manaValue = manaValue
        self.timestamp = timestamp; self.annotation = annotation; self.playerNo = playerNo
    }
}
