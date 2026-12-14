import Foundation
import Observation
import CardDB
import GameEngine
import Rendering
import Printer
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// The single source of truth (DESIGN.md §16): GameConfig + Selection + Session + PrinterState + DataState,
/// with the generate → reveal → history orchestration. Views are thin; all game rules stay in GameEngine.
@available(iOS 17, macOS 14, *)
@MainActor @Observable
public final class AppModel {
    // Dependencies (injected). `engine`/`db` are `var` because an on-device card refresh replaces the
    // database file underneath us and the open connection has to be reopened onto the new one.
    private var engine: GameEngine
    private var db: CardDatabase
    /// Reopens the database after a refresh swaps the file. Absent in tests, which inject a fixture DB.
    private let reopenDatabase: (() throws -> CardDatabase)?
    /// Card-data refresh. Absent in tests and previews.
    private let cardDataSync: CardDataSync?
    private let printerService: PrinterService?
    private let artProvider: ArtProvider
    private let measurer: TextMeasurer

    // State.
    public var config: GameConfig { didSet { refreshEligibleCount() } }
    public var selection: Selection { didSet { normalizeSelection(); refreshEligibleCount() } }
    public private(set) var reelArt: [CGImage] = []
    public let session: Session
    /// Observable mirror of `session.history` (`Session` is a plain reference type in `GameEngine`, so SwiftUI
    /// wouldn't observe mutations to `session.history` directly). Synced on reveal/close so an unrevealed
    /// roll is never spoiled behind the card stage transition.
    public private(set) var history: [HistoryEntry] = []
    /// Most recent card the player has actually revealed (drives the Play screen's "Last:" pill without
    /// spoiling face-down rolls).
    public private(set) var lastRevealed: HistoryEntry?
    public var printerState: PrinterState
    public var dataState: DataState
    public private(set) var eligibleCount: Int = 0
    public var stage: CardStageModel?
    public var notice: String?
    public var reduceMotion: Bool = false
    public var rollDuration: TimeInterval = 1.0   // crisp, decelerating roll (DESIGN.md §8)
    public private(set) var searchResults: [Card] = []
    public private(set) var lastPrintTask: Task<Void, Never>?
    public private(set) var isPrinting: Bool = false
    public private(set) var lastPrintSucceededAt: Date?

    /// Cached Scryfall rulings keyed by `oracleID`, fetched on demand when opening Rulings.
    private var rulingsCache: [String: [CardRuling]] = [:]

    /// A single Scryfall ruling entry for the card detail sheet (DESIGN.md §8).
    public struct CardRuling: Identifiable, Sendable, Equatable {
        public let id: String
        public let publishedAt: String
        public let comment: String

        public init(id: String, publishedAt: String, comment: String) {
            self.id = id
            self.publishedAt = publishedAt
            self.comment = comment
        }
    }

    // Provably-fair (§5), named presets (§14), and first-run disclosure (§10).
    public var provablyFairEnabled = false
    public private(set) var provablyFair: ProvablyFair
    public private(set) var lastSeedReveal: String?
    private let presetStore: PresetStore
    public private(set) var presets: [GamePreset] = []

    public init(
        engine: GameEngine, db: CardDatabase, printerService: PrinterService? = nil,
        artProvider: ArtProvider = NullArtProvider(), measurer: TextMeasurer = MonospaceMeasurer(),
        config: GameConfig = .classic, dataState: DataState = DataState(),
        presetStore: PresetStore = .userDefaults(), serverSeed: String = UUID().uuidString,
        cardDataSync: CardDataSync? = nil, reopenDatabase: (() throws -> CardDatabase)? = nil
    ) {
        self.cardDataSync = cardDataSync
        self.reopenDatabase = reopenDatabase
        self.engine = engine
        self.db = db
        self.printerService = printerService
        self.artProvider = artProvider
        self.measurer = measurer
        self.config = config
        self.selection = Selection(manaValue: 0, typeSelection: .all)
        self.session = Session(capacity: config.historyCapacity)
        self.printerState = PrinterState(isConnected: false)   // becomes true only after a real connect
        self.dataState = dataState
        self.presetStore = presetStore
        self.provablyFair = ProvablyFair(serverSeed: serverSeed)
        self.presets = presetStore.all()
        refreshEligibleCount()
    }

    /// 1-in-N odds string for the eligible bucket (opponent trust, §5).
    public var oddsText: String { eligibleCount > 0 ? "1 in \(eligibleCount)" : "—" }

    // MARK: - Derived UI state

    /// The Land chip is *shown* whenever the land bucket is on (Custom) — but it's only *selectable* at
    /// CMC == landCost; elsewhere it greys out rather than disappearing (§6/§16).
    public var landChipVisible: Bool { config.mode == .custom && config.landBucketEnabled }

    /// The Land chip is selectable only at CMC == landCost (Custom, land bucket on) — §6/§16.
    public var landChipAvailable: Bool { landChipVisible && selection.manaValue == config.landCost }

    /// Keeps the selection coherent after any change (called from `selection.didSet`; the re-entrant set
    /// converges because the guard becomes false once applied).
    ///
    /// A Land selection is *kept* when the CMC moves off `landCost` — the chip just greys out, exactly like a
    /// type chip that has no cards at the current CMC. (The engine already drops the land bucket from the
    /// pool while it's unavailable, so a greyed-but-selected Land never leaks into a pull.) The only thing we
    /// normalize is the fully-empty state: with no land and no types, fall back to "All".
    private func normalizeSelection() {
        if !selection.landSelected, case .types(let s) = selection.typeSelection, s.isEmpty {
            selection.typeSelection = .all
        }
    }

    // MARK: - Type / Land selection
    //
    // "All" is the only exclusive chip: picking any specific filter turns it off, and picking "All" clears
    // every specific filter. The individual types and the Land chip are independent peers — toggling one
    // never disturbs the others, and the engine unions whatever is selected.

    /// "All" types, no land — the default bucket. Clears every specific filter.
    public func selectAllTypes() {
        selection.landSelected = false
        selection.typeSelection = .all
    }

    /// Toggle one nonland type. Independent of Land; turns "All" off (an explicit type set is no longer .all).
    public func toggleType(_ type: String) {
        var chosen: Set<String>
        if case .types(let s) = selection.typeSelection { chosen = s } else { chosen = [] }
        if chosen.contains(type) { chosen.remove(type) } else { chosen.insert(type) }
        selection.typeSelection = .types(chosen)   // normalizeSelection reverts empty→.all when no land
    }

    /// Toggle the Land bucket. Independent of the type chips; turning it on drops the implicit "All" default
    /// (so it's "lands only" until a type is added, not "all types + lands").
    public func toggleLand() {
        if selection.landSelected {
            selection.landSelected = false
        } else {
            selection.landSelected = true
            if selection.typeSelection == .all { selection.typeSelection = .types([]) }
        }
    }

    /// Get Card is disabled when the bucket has fewer than `minEligible` cards (§8 "no dead ends" + the
    /// anti-"cheaty" guard). A bucket of 0 is always disallowed regardless of the setting.
    public var canGetCard: Bool { isAvailable(eligibleCount) }

    public var maxCMC: Int { config.mvCap }

    /// A count clears the bar when it meets the minimum (and is never 0).
    public func isAvailable(_ count: Int) -> Bool { count >= max(1, config.minEligible) }

    /// Cached chip-availability for the current CMC + colors (DESIGN.md §6 chip greying). Recomputed once per
    /// state *change* — not per SwiftUI render — so the type-chip DB probes don't run on every body pass.
    public private(set) var availability = ChipAvailability()
    public struct ChipAvailability: Equatable {
        public var all = false
        public var byType: [String: Bool] = [:]
        public var land = false
    }

    /// Eligible count for a hypothetical type/land choice at the *current* CMC + colors.
    private func probeCount(types: TypeSelection, landSelected: Bool = false) -> Int {
        let probe = Selection(manaValue: selection.manaValue, typeSelection: types,
                              colors: selection.colors, landSelected: landSelected)
        return (try? engine.eligibleCount(probe, config: config)) ?? 0
    }

    public func isTypeAvailable(_ type: String) -> Bool { availability.byType[type] ?? false }
    public func isAllAvailable() -> Bool { availability.all }
    public func isLandAvailable() -> Bool { availability.land }

    private func refreshEligibleCount() {
        eligibleCount = (try? engine.eligibleCount(selection, config: config)) ?? 0
        refreshAvailability()
    }

    /// Recompute the cached chip-availability. Only Custom shows the chips, so Classic skips the probes.
    private func refreshAvailability() {
        guard config.mode == .custom else {
            if availability != ChipAvailability() { availability = ChipAvailability() }
            return
        }
        var byType: [String: Bool] = [:]
        for type in config.allowedTypes { byType[type] = isAvailable(probeCount(types: .types([type]))) }
        let next = ChipAvailability(
            all: isAvailable(probeCount(types: .all)),
            byType: byType,
            land: landChipAvailable && isAvailable(probeCount(types: .types([]), landSelected: true)))
        if next != availability { availability = next }   // avoid spurious observation churn
    }

    // MARK: - Generate / reveal

    #if DEBUG
    /// DEBUG: force the next Get Card to roll a transform (two-faced) creature, to exercise the reveal flip.
    public var debugForceTransform = false
    #endif

    /// Get Card → roll → face-down (+ background print if connected). An independent, logged event.
    public func getCard() {
        notice = nil
        let outcome: GenerationOutcome
        do {
            #if DEBUG
            if debugForceTransform, let forced = debugTransformOutcome() {
                outcome = forced
            } else {
                outcome = try rollOutcome()
            }
            #else
            outcome = try rollOutcome()
            #endif
        } catch { notice = "Couldn’t generate a card."; return }

        switch outcome {
        case .empty:
            notice = "No cards match. Try a different mana value or loosen the filters."
        case .noMoreUnique:
            notice = "Every card at this mana value has already been generated. Start a new game to reset."
        case .generated(let result):
            let faces = (try? db.faces(of: result.card.oracleID)) ?? []
            stage = CardStageModel(result: result, faces: faces, reduceMotion: reduceMotion,
                                   rollDuration: rollDuration)
            if printerState.shouldAutoPrint(annotation: result.annotation) {
                // Keep the pour going through the print, then reveal automatically once it finishes.
                lastPrintTask = Task {
                    await self.printInBackground(card: result.card, faceIndex: result.faceIndex)
                    self.revealAfterPrint()
                }
            }
        }
        refreshEligibleCount()
    }

    /// The normal random roll (provably-fair or system RNG), logged to the session by the engine.
    private func rollOutcome() throws -> GenerationOutcome {
        if provablyFairEnabled {
            var rng = provablyFair.generator()
            let outcome = try engine.generate(selection, config: config, session: session, using: &rng)
            lastSeedReveal = provablyFair.revealString
            provablyFair.advance()
            return outcome
        }
        return try engine.generate(selection, config: config, session: session)
    }

    #if DEBUG
    /// DEBUG: build a generation outcome forced to a transform creature (prefers the current CMC). Logs to
    /// history like a real roll so the rest of the flow (stage, reveal, flip, history) behaves normally.
    private func debugTransformOutcome() -> GenerationOutcome? {
        let atCMC: Card? = (try? db.debugTransformCreature(manaValue: selection.manaValue)) ?? nil
        let anyMV: Card? = (try? db.debugTransformCreature(manaValue: nil)) ?? nil
        guard let card = atCMC ?? anyMV else { return nil }
        let annotation = Annotation.forTypes(Set(card.typeSet))
        session.record(HistoryEntry(oracleID: card.oracleID, faceIndex: 0, manaValue: card.manaValue,
                                    timestamp: Date(), annotation: annotation))
        return .generated(GenerationResult(card: card, faceIndex: 0, manaValue: card.manaValue,
                                           annotation: annotation))
    }
    #endif

    /// The token face for the side currently shown on the stage (drives the reveal UI).
    public func faceCard(for stage: CardStageModel) -> TokenFace {
        faceCard(for: stage, side: stage.shownSide)
    }

    /// The token face for an explicit side (used while a flip is mid-turn, before `shownSide` settles).
    public func faceCard(for stage: CardStageModel, side: CardSide) -> TokenFace {
        let card = stage.result.card
        if case .face(let i) = side, i > 0,
           let face = (try? db.faces(of: card.oracleID))?.first(where: { $0.faceIndex == i }) {
            return TokenContent.face(from: face)
        }
        return TokenContent.face(from: card)
    }

    /// Display name for a history row (falls back to the oracle_id if the card is gone after a DB update).
    public func cardName(_ oracleID: String) -> String {
        (try? db.card(oracleID: oracleID))?.name ?? oracleID
    }

    /// Look up a full card record by oracle ID (for History metadata and quick previews).
    public func card(oracleID: String) -> Card? {
        try? db.card(oracleID: oracleID)
    }

    /// Check whether a given mana value has enough eligible cards under the current mode/filters
    /// (used by the quick-jump mana ruler to subtly dim empty buckets like 14 in Classic).
    public func hasEligibleCards(atManaValue mv: Int) -> Bool {
        let probe = Selection(manaValue: mv, typeSelection: selection.typeSelection,
                              colors: selection.colors, landSelected: selection.landSelected)
        let count = (try? engine.eligibleCount(probe, config: config)) ?? 0
        return isAvailable(count)
    }

    /// Scryfall page URL for the on-screen table QR code (DESIGN.md §8 — never printed on slips).
    public func scryfallURL(for card: Card) -> URL? {
        guard !card.scryfallID.isEmpty else { return nil }
        return URL(string: "https://scryfall.com/card/\(card.scryfallID)")
    }

    /// Fetch and cache Scryfall rulings for a card (DESIGN.md §8). Returns empty when offline.
    public func rulings(for card: Card) async -> [CardRuling] {
        if let cached = rulingsCache[card.oracleID] { return cached }
        guard !card.scryfallID.isEmpty,
              let url = URL(string: "https://api.scryfall.com/cards/\(card.scryfallID)/rulings") else {
            return []
        }
        var req = URLRequest(url: url)
        req.setValue(ScryfallArtProvider.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            let decoded = try JSONDecoder().decode(ScryfallRulingsResponse.self, from: data)
            let items = decoded.data.enumerated().map { idx, r in
                CardRuling(id: "\(card.oracleID)-\(idx)", publishedAt: r.published_at, comment: r.comment)
            }
            rulingsCache[card.oracleID] = items
            return items
        } catch {
            return []
        }
    }

    private struct ScryfallRulingsResponse: Decodable {
        struct Entry: Decodable {
            let published_at: String
            let comment: String
        }
        let data: [Entry]
    }

    /// Representative card for the Settings → Print Layout live preview. Prefers a real transform creature
    /// (so the DFC fold toggle visibly updates the slip), falling back to any creature in the database.
    public func samplePreviewCard() -> Card? {
        if let huntmaster = (try? db.suggest("Huntmaster of the Fells", limit: 3))?.first(where: { $0.layout == "transform" }) {
            return huntmaster
        }
        #if DEBUG
        if let dfc = (try? db.debugTransformCreature(manaValue: 4)) ?? nil { return dfc }
        #endif
        return (try? db.randomCards(1))?.first
    }

    /// Fetch sample cards for quick Search browsing (e.g., Tokens & Emblems or Double-Faced filters when
    /// the search query is empty).
    public func browseCards(filter: SearchQuickFilter, limit: Int = 40) -> [Card] {
        switch filter {
        case .all:
            return []
        case .tokens:
            return Array(((try? db.cards(layouts: ["token", "emblem", "double_faced_token"])) ?? []).prefix(limit))
        case .creatures:
            return (try? db.fetchAll(CardQuery(types: ["creature"]), limit: limit)) ?? []
        case .doubleFaced:
            return Array(((try? db.cards(layouts: ["transform", "modal_dfc"])) ?? []).prefix(limit))
        case .lands:
            return (try? db.fetchAll(CardQuery(landOnly: true, excludeBasic: true), limit: limit)) ?? []
        }
    }

    /// Quick-filter chips on the Search screen.
    public enum SearchQuickFilter: String, CaseIterable, Sendable, Identifiable {
        case all = "All"
        case tokens = "Tokens"
        case creatures = "Creatures"
        case doubleFaced = "Double-Faced"
        case lands = "Lands"

        public var id: String { rawValue }
    }

    /// Render the exact 384px 1-bit thermal slip image for on-screen preview and sharing.
    public func renderSlipPreview(card: Card, faceIndex: Int = 0) async -> CGImageBox? {
        #if canImport(CoreGraphics) && canImport(CoreText)
        let bitmap = await renderTokenBitmap(card: card, faceIndex: faceIndex)
        return bitmap.toCGImage().map(CGImageBox.init)
        #else
        return nil
        #endif
    }

    /// Present a chosen card (Search / History detail) in the CardStage — straight to revealed, no reel
    /// (the user already picked it). Manual print stays available.
    public func present(card: Card, revealed: Bool = true) {
        let faces = (try? db.faces(of: card.oracleID)) ?? []
        let annotation = Annotation.forTypes(Set(card.typeSet))
        let result = GenerationResult(card: card, faceIndex: 0, manaValue: card.manaValue, annotation: annotation)
        let s = CardStageModel(result: result, faces: faces, reduceMotion: true)
        if revealed { s.reveal() }
        stage = s
    }

    /// Open a history entry's card in the CardStage (reveal / reprint / flip).
    public func presentHistory(_ entry: HistoryEntry) {
        if let card = try? db.card(oracleID: entry.oracleID) { present(card: card) }
    }

    /// The full card image for the side currently shown on the stage (§3 reveal). `nil` while the card is
    /// face-down, offline with no cache, or art-unavailable — the view falls back to text.
    public func faceImage(for stage: CardStageModel) async -> CGImageBox? {
        await faceImage(for: stage, side: stage.shownSide)
    }

    /// The full card image for an explicit side — lets the reveal prefetch the front face during the roll
    /// (and load a DFC's back face the instant a flip starts) so the turn-over never shows a pop-in.
    public func faceImage(for stage: CardStageModel, side: CardSide) async -> CGImageBox? {
        let card = stage.result.card
        guard case .face(let index) = side else { return nil }
        let uri: String?
        if index == 0 {
            uri = card.imageURI
        } else {
            uri = (try? db.faces(of: card.oracleID))?.first { $0.faceIndex == index }?.imageURI
        }
        guard let uri else { return nil }
        return await artProvider.image(uri: uri, cacheKey: "\(card.oracleID)-\(index)-full")
    }

    // MARK: - Card data refresh

    /// The cheap launch check: asks Scryfall whether its export has been rebuilt since ours was. A couple of
    /// KB, and it only ever sets a flag — nothing downloads until the player asks from Settings. Silent when
    /// offline, so a plane trip never reads as "your cards are out of date".
    public func checkForCardUpdates() async {
        guard let cardDataSync else { return }
        if case .updateAvailable = await cardDataSync.checkFreshness() {
            dataState.updateAvailable = true
        }
    }

    /// Download the current export and rebuild the database in place. Only ever called from Settings.
    public func refreshCardData() async {
        guard let cardDataSync, !dataState.isRefreshing else { return }
        dataState.refreshError = nil
        dataState.refreshProgress = CardDataSync.Progress(fraction: 0, message: "Starting…")

        do {
            let manifest = try await cardDataSync.rebuild { progress in
                Task { @MainActor in self.dataState.refreshProgress = progress }
            }
            // Reopen onto the swapped file — the old connection still points at the replaced database.
            if let reopenDatabase {
                let fresh = try reopenDatabase()
                db = fresh
                engine = GameEngine(provider: fresh)
            }
            dataState.dbVersion = manifest.version
            dataState.cardCount = manifest.cardCount
            dataState.updateAvailable = false
            // The pool changed underneath the session: history entries and the no-repeat set point at a
            // database that no longer exists, so start clean rather than half-stale.
            newGame()
        } catch {
            dataState.refreshError = "\(error)"
        }
        dataState.refreshProgress = nil
    }

    /// The Vanguard avatar the format is named for. Meowmir stands in for its activated ability, so the
    /// How-to-play screen shows the real card and quotes its oracle text rather than paraphrasing. The
    /// preprocessor marks it `rng_eligible = 0`, so it can never be generated as a result.
    public static let momirAvatarOracleID = "2057571e-3ee0-4100-8fd9-00dedb8a0b2f"

    public var momirAvatar: Card? { try? db.card(oracleID: Self.momirAvatarOracleID) }

    /// Full image for the avatar, fetched and cached like any other card image. `nil` offline on a cache miss.
    public func momirAvatarImage() async -> CGImageBox? {
        guard let card = momirAvatar, let uri = card.imageURI else { return nil }
        return await artProvider.image(uri: uri, cacheKey: "\(card.oracleID)-0-full")
    }

    /// A compact thumbnail (the dithered-friendly `art_crop`) for Search/History rows. Fetched once + cached.
    public func thumbnail(oracleID: String) async -> CGImageBox? {
        guard let card = try? db.card(oracleID: oracleID) else { return nil }
        return await artProvider.art(for: card, faceIndex: 0, kind: .artCrop)
    }

    public func reveal() {
        guard let stage, stage.phase != .revealed else { return }
        stage.reveal()
        if stage.phase == .revealed {
            history = session.history
            lastRevealed = session.history.last
        }
    }

    public func flip() { stage?.flipCard() }

    public func closeStage() {
        stage = nil
        history = session.history
    }

    /// Settle the reel and reveal — used when a background print finishes, so the spin lasts exactly as long
    /// as the print and the card turns over on its own. Idempotent if the player already revealed by hand.
    public func revealAfterPrint() {
        stage?.skipRoll()
        reveal()
    }

    /// The Scryfall API's `card_back_id` for the default Magic card back. (Special products — e.g. some
    /// Universes Beyond sets — carry a different `card_back_id`; the standard back covers everything here.)
    public static let defaultCardBackID = "0aeebaf5-8c7d-4636-9e82-8c27447861f7"

    /// Scryfall serves card backs under `backs.scryfall.io/<size>/<id[0]>/<id[1]>/<id>.jpg`. We fetch the
    /// real back at runtime (and cache it) like any other card image, so the face-down state and the shuffle
    /// reel show the actual back rather than a stand-in.
    public static func cardBackURI(id: String = defaultCardBackID, size: String = "large") -> String {
        let a = id.prefix(1), b = id.dropFirst(1).prefix(1)
        return "https://backs.scryfall.io/\(size)/\(a)/\(b)/\(id).jpg"
    }

    public func cardBackImage() async -> CGImageBox? {
        await artProvider.image(uri: Self.cardBackURI(), cacheKey: "card-back-\(Self.defaultCardBackID)")
    }

    /// Loads a pool of random real card arts for the spinning roll reel (cached after first run). Images are
    /// published as they arrive so the reel can start spinning the moment the first few land.
    public func prefetchReelArt(count: Int = 16) async {
        guard reelArt.isEmpty else { return }
        let cards = (try? db.randomCards(count)) ?? []
        var loaded: [CGImage] = []
        for card in cards {
            if let box = await artProvider.art(for: card, faceIndex: 0, kind: .artCrop) {
                loaded.append(box.image)
                reelArt = loaded
            }
        }
    }

    // MARK: - History (§9)

    /// Purge / New game — clears history, the no-repeat set, and rerolls the provably-fair server seed.
    public func newGame() {
        session.purge()
        history = session.history
        lastRevealed = nil
        provablyFair = ProvablyFair(serverSeed: UUID().uuidString)
        lastSeedReveal = nil
        refreshEligibleCount()
    }

    public func setClientSeed(_ seed: String) { provablyFair.clientSeed = seed }

    // MARK: - Search (ranked typeahead — ADR-0014)

    public func search(_ text: String) {
        searchResults = (try? db.suggest(text)) ?? []
    }

    // MARK: - Custom: banlist + presets (§9/§14)

    public func ban(_ oracleID: String) { config.banlist.insert(oracleID) }
    public func unban(_ oracleID: String) { config.banlist.remove(oracleID) }

    public func savePreset(named name: String) {
        let preset = GamePreset(name: name, config: config,
                                typeSelection: selection.typeSelection,
                                landSelected: selection.landSelected,
                                colors: selection.colors)
        presetStore.upsert(preset)
        presets = presetStore.all()
    }

    /// Restore a saved recipe: its config *and* its per-game type/Land/color filters. The mana value is
    /// per-roll, so it's left untouched.
    public func applyPreset(_ preset: GamePreset) {
        config = preset.config
        selection = Selection(manaValue: selection.manaValue,
                              typeSelection: preset.typeSelection,
                              colors: preset.colors,
                              landSelected: preset.landSelected)
    }

    public func deletePreset(named name: String) {
        presetStore.remove(named: name)
        presets = presetStore.all()
    }

    // MARK: - Printing

    /// Manual print of the on-screen card (always available, even for non-permanents — §8).
    public func printCurrentCard() {
        guard let result = stage?.result else { return }
        lastPrintTask = Task { await printInBackground(card: result.card, faceIndex: result.faceIndex) }
    }

    /// Reprint a history entry (no new roll) — §11/§16.
    public func reprint(_ entry: HistoryEntry) {
        guard let card = try? db.card(oracleID: entry.oracleID) else { return }
        lastPrintTask = Task { await printInBackground(card: card, faceIndex: entry.faceIndex) }
    }

    /// Scan for and connect to the printer (pairing / manual Reconnect). Updates the status chip.
    public func connectPrinter() async {
        guard let printer = printerService else { return }
        do {
            try await printer.reconnect()
            printerState.isConnected = true
            printerState.modelName = "MX06"
            printerState.lastPrintError = nil
        } catch {
            printerState.isConnected = false
            printerState.lastPrintError = "Couldn’t connect to a printer."
        }
    }

    // MARK: - Manual device picker (cat printers advertise all sorts of names — let the user pick)

    public private(set) var discoveredPrinters: [DiscoveredDevice] = []
    public private(set) var isScanningPrinter = false

    /// Quietly connect to a supported printer found on launch (no error surfaced if none is around). Keeps
    /// the manual device picker available for everything else.
    public func autoConnectPrinter() async {
        guard let printer = printerService, !printerState.isConnected else { return }
        do {
            try await printer.reconnect()      // scans for known names (incl. MXW01) and connects
            let name = await printer.connectedDeviceName ?? "Printer"
            await printer.setModel(name.uppercased().hasPrefix("MXW01") ? .mxw01 : .mx06)
            printerState.isConnected = true
            printerState.modelName = name
        } catch {
            // No printer nearby → stay screen-only, silently.
        }
    }

    /// Manually drop the printer connection.
    public func disconnectPrinter() async {
        guard let printer = printerService else { return }
        await printer.disconnect()
        printerState.isConnected = false
        printerState.modelName = nil
        printerState.lastPrintError = nil
    }

    public func startPrinterScan() {
        guard let printer = printerService else { return }
        discoveredPrinters = []
        isScanningPrinter = true
        Task {
            await printer.startScan { [weak self] device in
                Task { @MainActor in self?.addDiscoveredPrinter(device) }
            }
        }
    }

    private func addDiscoveredPrinter(_ device: DiscoveredDevice) {
        guard !discoveredPrinters.contains(where: { $0.id == device.id }) else { return }
        discoveredPrinters.append(device)
    }

    public func stopPrinterScan() {
        isScanningPrinter = false
        guard let printer = printerService else { return }
        Task { await printer.stopScan() }
    }

    /// Connect to a device the user tapped in the picker, and select the matching driver from its name.
    public func connectPrinter(to device: DiscoveredDevice) async {
        guard let printer = printerService else { return }
        isScanningPrinter = false
        do {
            try await printer.connect(to: device.id)
            let model: PrinterModel = device.name.uppercased().hasPrefix("MXW01") ? .mxw01 : .mx06
            await printer.setModel(model)
            printerState.isConnected = true
            printerState.modelName = device.name
            printerState.lastPrintError = nil
        } catch {
            printerState.isConnected = false
            printerState.lastPrintError = "Couldn’t connect to \(device.name)."
        }
    }

    private func renderTokenBitmap(card: Card, faceIndex: Int) async -> Bitmap1 {
        let faces = (try? db.faces(of: card.oracleID)) ?? []
        let content = TokenContent.build(card: card, faces: faces, selectedFaceIndex: faceIndex)
        let layout = TokenLayout.layout(content, options: printerState.renderOptions,
                                        printer: .mx06, measurer: measurer)

        // Fetch each rendered face's own art (a folded DFC draws both; a single-face print draws the selected
        // face). Keyed by the region's faceIndex: 0,1 for a fold; 0 for a single face.
        var faceArt: [Int: CGImage] = [:]
        let isFold = content.faces.count >= 2
        for i in 0..<content.faces.count {
            let real = isFold ? i : faceIndex
            let uri = faces.first { $0.faceIndex == real }?.artCropURI ?? (real == 0 ? card.artCropURI : nil)
            guard let uri else { continue }
            if let box = await artProvider.image(uri: uri, cacheKey: "\(card.oracleID)-\(real)-artCrop") {
                faceArt[i] = box.image
            }
        }

        #if canImport(CoreGraphics) && canImport(CoreText)
        return TokenRenderer(options: printerState.renderOptions).render(layout, faceArt: faceArt)
        #else
        return Bitmap1(width: layout.width, height: layout.height)
        #endif
    }

    private func printInBackground(card: Card, faceIndex: Int) async {
        guard let printer = printerService else { return }
        isPrinting = true
        defer { isPrinting = false }

        let bitmap = await renderTokenBitmap(card: card, faceIndex: faceIndex)

        do {
            let result = try await printer.print(bitmap, settings: printerState.settings)
            printerState.lastWarnings = result.warnings
            printerState.lastPrintError = nil
            lastPrintSucceededAt = Date()
        } catch let error as PrinterError {
            printerState.lastPrintError = printErrorMessage(error)
        } catch {
            printerState.lastPrintError = "Print failed."
        }
    }

    private func printErrorMessage(_ error: PrinterError) -> String {
        switch error {
        case .notConnected, .connectFailed: return "Printer disconnected — reconnect?"
        case .partialPrint: return "Print interrupted — reprint from history."
        }
    }
}
