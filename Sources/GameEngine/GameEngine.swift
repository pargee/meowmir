import Foundation
import CardDB

/// The pure rules engine (DESIGN.md §5): builds buckets from CardDB, picks uniformly at random, gates land
/// generation, honors no-repeat, and annotates create-token vs cast-copy. No UI, no printer — all rules
/// live here so the Phase-3 tests are authoritative.
public struct GameEngine {

    public let provider: any CardProvider
    private let now: @Sendable () -> Date

    /// Layouts whose *every* chooseable face is indexed independently (DESIGN.md §5). transform/flip/saga are
    /// deliberately absent — they bucket by the front face only.
    ///
    /// `prepare` is Scryfall's layout for the creature-plus-sorcery cards that arrived after this shipped;
    /// it's shaped exactly like `adventure`, so both halves are separately rollable.
    static let multiFaceSpellLayouts: Set<String> = ["modal_dfc", "adventure", "split", "prepare"]

    public init(provider: any CardProvider, now: @escaping @Sendable () -> Date = Date.init) {
        self.provider = provider
        self.now = now
    }

    // MARK: - Public API

    /// Exact bucket size for a selection — drives the odds display and the "disable Get Card at 0" rule.
    /// The nonland type bucket and the Land bucket are independent and **unioned**: a selection may include
    /// types, lands, or both (DESIGN.md §6 — Land is a peer filter, not an exclusive mode).
    public func eligibleCount(_ selection: Selection, config: GameConfig) throws -> Int {
        guard (0...config.mvCap).contains(selection.manaValue) else { return 0 }
        var total = 0
        let types = selection.resolvedTypes(config)
        if !types.isEmpty {
            total += try provider.count(frontQuery(selection, config, types))
            total += try backCandidates(selection, config, types).count
        }
        if selection.landSelected, landAvailable(selection, config) {
            total += try provider.count(landQuery(config))
        }
        return total
    }

    /// Generate one card — an independent, logged event (no free reroll). Picks uniformly over the bucket,
    /// excluding already-drawn oracle_ids when no-repeat is on, and appends to the session history.
    public func generate<R: RandomNumberGenerator>(
        _ selection: Selection, config: GameConfig, session: Session, using rng: inout R
    ) throws -> GenerationOutcome {
        let all = try candidates(selection, config)
        guard !all.isEmpty else { return .empty }

        let pool = config.noRepeats ? all.filter { !session.drawnOracleIDs.contains($0.oracleID) } : all
        guard !pool.isEmpty else { return .noMoreUnique }   // had candidates, but all already drawn

        let pick = pool[Int.random(in: 0..<pool.count, using: &rng)]
        guard let card = try provider.card(oracleID: pick.oracleID) else { return .empty }

        let faceTypes = try types(of: card, faceIndex: pick.faceIndex)
        let annotation = Annotation.forTypes(faceTypes)
        let result = GenerationResult(
            card: card, faceIndex: pick.faceIndex, manaValue: selection.manaValue, annotation: annotation)
        session.record(HistoryEntry(
            oracleID: pick.oracleID, faceIndex: pick.faceIndex, manaValue: selection.manaValue,
            timestamp: now(), annotation: annotation))
        return .generated(result)
    }

    /// Convenience using the system RNG (production path).
    public func generate(
        _ selection: Selection, config: GameConfig, session: Session
    ) throws -> GenerationOutcome {
        var rng = SystemRandomNumberGenerator()
        return try generate(selection, config: config, session: session, using: &rng)
    }

    // MARK: - Bucket construction

    /// All chooseable faces for a selection: front-face cards plus back faces of multi-face spells.
    func candidates(_ selection: Selection, _ config: GameConfig) throws -> [PickCandidate] {
        guard (0...config.mvCap).contains(selection.manaValue) else { return [] }

        var result: [PickCandidate] = []

        // Nonland type bucket (front faces + multi-face spell backs). Empty type set → contributes nothing.
        let types = selection.resolvedTypes(config)
        if !types.isEmpty {
            result += try provider.fetchAll(frontQuery(selection, config, types))
                .map { PickCandidate(oracleID: $0.oracleID, faceIndex: 0) }
            result += try backCandidates(selection, config, types)
        }

        // Land bucket — unioned in when the Land filter is on (and offered at this CMC).
        if selection.landSelected, landAvailable(selection, config) {
            result += try provider.fetchAll(landQuery(config))
                .map { PickCandidate(oracleID: $0.oracleID, faceIndex: 0) }
        }
        return result
    }

    /// Back faces of modal_dfc / adventure / split cards whose face MV + type match (and aren't land faces).
    func backCandidates(_ selection: Selection, _ config: GameConfig, _ types: Set<String>) throws -> [PickCandidate] {
        let targetMV = selection.manaValue
        let colors = selection.resolvedColors(config)
        let cards = try provider.cards(layouts: Self.multiFaceSpellLayouts).filter {
            CardMatch.passesCardLevel($0, colors: colors, rarities: config.rarities, format: config.format,
                                      banlist: config.banlist, rngEligibleOnly: true)
        }
        // One batched faces fetch for all matching cards instead of a query per card (was the N+1 hot spot).
        let facesByID = Dictionary(grouping: try provider.faces(ofAny: cards.map(\.oracleID)), by: \.oracleID)
        var out: [PickCandidate] = []
        for card in cards {
            for face in (facesByID[card.oracleID] ?? []) where face.faceIndex > 0 {
                let faceTypes = Set(face.cardTypes.split(separator: ",").map(String.init))
                if faceTypes.contains("land") { continue }          // land faces never join a spell bucket
                if ManaValue.of(face.manaCost) != targetMV { continue }
                if faceTypes.isDisjoint(with: types) { continue }
                out.append(PickCandidate(oracleID: card.oracleID, faceIndex: face.faceIndex))
            }
        }
        return out
    }

    // MARK: - Queries

    private func landAvailable(_ selection: Selection, _ config: GameConfig) -> Bool {
        config.landBucketEnabled && selection.manaValue == config.landCost
    }

    private func frontQuery(_ selection: Selection, _ config: GameConfig, _ types: Set<String>) -> CardQuery {
        CardQuery(
            manaValue: selection.manaValue,
            types: types,
            excludeLand: true,                       // spell buckets and "All" are always nonland
            colorPool: selection.resolvedColors(config),
            rarities: config.rarities,
            format: config.format,
            bannedOracleIDs: config.banlist,
            rngEligibleOnly: true
        )
    }

    /// The land bucket: all nonbasic lands, uniform; color/rarity ignored (§6).
    private func landQuery(_ config: GameConfig) -> CardQuery {
        CardQuery(
            landOnly: true,
            excludeBasic: true,
            format: config.format,
            bannedOracleIDs: config.banlist,
            rngEligibleOnly: true
        )
    }

    private func types(of card: Card, faceIndex: Int) throws -> Set<String> {
        if faceIndex == 0 { return Set(card.typeSet) }
        let face = try provider.faces(of: card.oracleID).first { $0.faceIndex == faceIndex }
        return Set((face?.cardTypes ?? "").split(separator: ",").map(String.init))
    }
}
