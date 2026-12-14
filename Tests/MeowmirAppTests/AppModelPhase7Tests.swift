import XCTest
@testable import CardDB
@testable import GameEngine
@testable import MeowmirApp

/// §15 Phase 7 — AppModel polish: ranked search, banlist, presets, provably-fair, present-card, odds.
@available(iOS 17, macOS 14, *)
@MainActor
final class AppModelPhase7Tests: XCTestCase {

    private func model(_ presetBox: PresetBox = PresetBox(), config: GameConfig = .customDefault,
                       serverSeed: String = "seed", artProvider: ArtProvider = NullArtProvider()) throws -> AppModel {
        let db = try AppFixture.database(self)
        return AppModel(engine: GameEngine(provider: db), db: db, artProvider: artProvider, config: config,
                        presetStore: memoryPresetStore(presetBox), serverSeed: serverSeed)
    }

    func testRevealResolvesFrontAndBackImageURIs() async throws {
        let art = RecordingArtProvider()
        let m = try model(artProvider: art)
        m.present(card: AppFixture.werewolf())          // transform DFC, revealed at face 0
        _ = await m.faceImage(for: try XCTUnwrap(m.stage))
        m.flip()                                        // → back face
        _ = await m.faceImage(for: try XCTUnwrap(m.stage))
        XCTAssertEqual(art.requestedURIs, ["front-img", "back-img"], "reveal uses each face's own image URI")
    }

    func testRankedSearch() throws {
        let m = try model()
        m.search("bear")
        XCTAssertEqual(Set(m.searchResults.map(\.name)), ["Bear One", "Bear Two"])
        m.search("light")
        XCTAssertEqual(m.searchResults.first?.name, "Lightning Bolt")
    }

    func testBanlistShrinksBucket() throws {
        let m = try model()
        m.selection = Selection(manaValue: 1, typeSelection: .types(["creature"]))
        XCTAssertEqual(m.eligibleCount, 2)        // Bear One, Bear Two
        m.ban("c1")
        XCTAssertEqual(m.eligibleCount, 1)
        m.unban("c1")
        XCTAssertEqual(m.eligibleCount, 2)
    }

    func testPresetsSaveApplyDelete() throws {
        let box = PresetBox()
        let m = try model(box, config: .customDefault)
        m.config.mvCap = 9
        m.savePreset(named: "Niche")
        m.config = .classic
        XCTAssertEqual(m.config.mode, .classic)
        let preset = try XCTUnwrap(m.presets.first { $0.name == "Niche" })
        m.applyPreset(preset)
        XCTAssertEqual(m.config.mvCap, 9)
        m.deletePreset(named: "Niche")
        XCTAssertTrue(m.presets.isEmpty)
    }

    func testProvablyFairReproducible() throws {
        let a = try model(serverSeed: "same")
        let b = try model(serverSeed: "same")
        for m in [a, b] {
            m.reduceMotion = true
            m.provablyFairEnabled = true
            m.selection = Selection(manaValue: 1, typeSelection: .types(["creature"]),
                                    colors: ColorPool(colors: [.green]))
        }
        a.getCard(); b.getCard()
        XCTAssertEqual(a.stage?.result.card.oracleID, b.stage?.result.card.oracleID)
        XCTAssertNotNil(a.lastSeedReveal)
        XCTAssertEqual(a.provablyFair.nonce, 1, "nonce advanced after a pull")
    }

    func testPresentCardRevealsImmediately() throws {
        let m = try model()
        let bolt = AppFixture.card("bolt", "Lightning Bolt", mv: 1, types: "instant", colors: "R")
        m.present(card: bolt)
        XCTAssertEqual(m.stage?.phase, .revealed)
        XCTAssertEqual(m.stage?.result.annotation, .castCopy)   // instant → cast a copy
    }

    func testMinEligibleGatesAndGreysTypes() throws {
        let m = try model()                              // customDefault, minEligible 1
        m.selection = Selection(manaValue: 1, typeSelection: .types(["instant"]))
        XCTAssertEqual(m.eligibleCount, 1)               // only Lightning Bolt
        XCTAssertTrue(m.canGetCard)

        m.config.minEligible = 2                         // forbid single-card buckets
        XCTAssertFalse(m.canGetCard, "1 < 2 → disallowed")
        XCTAssertFalse(m.isTypeAvailable("instant"), "instant (1) greyed at min 2")
        XCTAssertTrue(m.isTypeAvailable("creature"), "creature (2) still allowed")
    }

    func testLandAvailabilityTracksCMC() throws {
        let m = try model()                              // landCost 4
        m.selection.manaValue = 3
        XCTAssertFalse(m.landChipAvailable)
        m.selection.manaValue = 4
        XCTAssertTrue(m.landChipAvailable)
        XCTAssertTrue(m.isLandAvailable())               // Command Tower (nonbasic) present
    }

    func testThumbnailUsesArtCrop() async throws {
        let art = RecordingArtProvider()
        let m = try model(artProvider: art)
        _ = await m.thumbnail(oracleID: "wolf")
        XCTAssertEqual(art.requestedURIs, ["front-art"], "row thumbnails use the art_crop")
    }

    func testOddsText() throws {
        let m = try model()
        m.selection = Selection(manaValue: 1, typeSelection: .types(["creature"]))
        XCTAssertEqual(m.oddsText, "1 in 2")
    }
}
