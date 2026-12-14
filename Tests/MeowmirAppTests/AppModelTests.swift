import XCTest
@testable import CardDB
@testable import GameEngine
@testable import Printer
@testable import MeowmirApp

/// §15 Phase 6 — AppModel orchestration: eligible count, Get Card gating, Land chip, generate→stage,
/// history/New game, and background printing per intent.
@available(iOS 17, macOS 14, *)
@MainActor
final class AppModelTests: XCTestCase {

    private func makeModel(printer: PrinterService? = nil, config: GameConfig = .classic) throws -> AppModel {
        let db = try AppFixture.database(self)
        let engine = GameEngine(provider: db)
        let model = AppModel(engine: engine, db: db, printerService: printer, config: config)
        return model
    }

    func testEligibleCountAndGetCardGating() throws {
        let model = try makeModel()
        model.selection.manaValue = 0
        XCTAssertEqual(model.eligibleCount, 0)
        XCTAssertFalse(model.canGetCard)
        model.selection.manaValue = 1            // two creatures at MV1
        XCTAssertEqual(model.eligibleCount, 2)
        XCTAssertTrue(model.canGetCard)
    }

    func testLandChipAvailability() throws {
        let model = try makeModel(config: .customDefault)   // landBucketEnabled, landCost 4
        model.selection.manaValue = 3
        XCTAssertFalse(model.landChipAvailable)
        model.selection.manaValue = 4
        XCTAssertTrue(model.landChipAvailable)

        let classic = try makeModel(config: .classic)
        classic.selection.manaValue = 4
        XCTAssertFalse(classic.landChipAvailable, "Classic never offers lands")
    }

    func testLandChipStaysVisibleOffItsCMC() throws {
        let model = try makeModel(config: .customDefault)
        model.selection.manaValue = 3
        XCTAssertTrue(model.landChipVisible, "Land chip shows (greyed) at any CMC when the bucket is on")
        XCTAssertFalse(model.landChipAvailable, "…but is not selectable off landCost")

        let classic = try makeModel(config: .classic)
        XCTAssertFalse(classic.landChipVisible, "Classic never shows the Land chip")
    }

    func testSelectingLandTurnsAllOff() throws {
        let model = try makeModel(config: .customDefault)
        model.selection.manaValue = 4                       // landCost — Land is selectable
        XCTAssertEqual(model.selection.typeSelection, .all)
        model.toggleLand()
        XCTAssertTrue(model.selection.landSelected)
        // Picking Land drops the implicit "All" default → lands only, "All" reads off.
        XCTAssertEqual(model.selection.typeSelection, .types([]))
    }

    func testTypeAndLandAreIndependentPeers() throws {
        let model = try makeModel(config: .customDefault)
        model.selection.manaValue = 4
        model.toggleLand()                                  // lands only
        XCTAssertTrue(model.selection.landSelected)

        model.toggleType("creature")                        // adds a type; Land stays on
        XCTAssertTrue(model.selection.landSelected, "picking a type must not clear Land")
        XCTAssertEqual(model.selection.typeSelection, .types(["creature"]))

        model.toggleType("artifact")                        // multi-select types alongside Land
        XCTAssertEqual(model.selection.typeSelection, .types(["creature", "artifact"]))
        XCTAssertTrue(model.selection.landSelected)

        model.toggleLand()                                  // dropping Land keeps the types
        XCTAssertFalse(model.selection.landSelected)
        XCTAssertEqual(model.selection.typeSelection, .types(["creature", "artifact"]))

        model.selectAllTypes()                              // "All" clears everything
        XCTAssertFalse(model.selection.landSelected)
        XCTAssertEqual(model.selection.typeSelection, .all)
    }

    func testLandStaysSelectedButGreyedOffItsCMC() throws {
        let model = try makeModel(config: .customDefault)
        model.selection.manaValue = 4
        model.toggleLand()
        model.toggleType("artifact")                        // artifact + land
        XCTAssertTrue(model.selection.landSelected)

        model.selection.manaValue = 5                       // off landCost
        // Consistent with a type that has no cards at this CMC: the selection is kept, the chip just greys.
        XCTAssertTrue(model.selection.landSelected, "Land stays selected off its CMC")
        XCTAssertFalse(model.landChipAvailable, "…but greys out (not available at CMC 5)")
        XCTAssertEqual(model.selection.typeSelection, .types(["artifact"]), "the type selection is untouched")
    }

    func testGetCardCreatesStageAndLogsHistory() throws {
        let model = try makeModel()
        model.reduceMotion = true
        model.selection.manaValue = 1
        model.getCard()
        XCTAssertNotNil(model.stage)
        XCTAssertEqual(model.stage?.phase, .faceDown)
        XCTAssertEqual(model.session.history.count, 1)
        XCTAssertNil(model.lastRevealed, "must not expose the new card name before it is revealed")
        XCTAssertTrue(model.history.isEmpty, "UI history waits for reveal/close so transitions don't spoil")

        model.reveal()
        XCTAssertEqual(model.lastRevealed?.oracleID, model.stage?.result.card.oracleID)
        XCTAssertEqual(model.history.count, 1)
    }

    func testClosingUnrevealedStageDoesNotSpoilLastRevealed() throws {
        let model = try makeModel()
        model.reduceMotion = true
        model.selection.manaValue = 1
        model.getCard()
        let firstID = model.stage?.result.card.oracleID
        model.reveal()
        model.closeStage()
        XCTAssertEqual(model.lastRevealed?.oracleID, firstID)

        model.getCard()
        XCTAssertEqual(model.lastRevealed?.oracleID, firstID, "unrevealed roll keeps previous revealed card")
        model.closeStage()
        XCTAssertEqual(model.lastRevealed?.oracleID, firstID, "closing face-down still doesn't spoil lastRevealed")
        XCTAssertEqual(model.history.count, 2, "History tab still records the roll")

        model.newGame()
        XCTAssertNil(model.lastRevealed)
    }

    func testEmptyBucketShowsNoticeNoStage() throws {
        let model = try makeModel()
        model.selection.manaValue = 7            // nothing at MV7
        model.getCard()
        XCTAssertNil(model.stage)
        XCTAssertNotNil(model.notice)
    }

    func testNewGamePurges() throws {
        let model = try makeModel()
        model.reduceMotion = true
        model.selection.manaValue = 1
        model.getCard()
        XCTAssertEqual(model.session.history.count, 1)
        model.newGame()
        XCTAssertTrue(model.session.history.isEmpty)
    }

    func testBackgroundPrintFiresWhenConnectedAndIntent() async throws {
        let mock = AppMockTransport()
        let model = try makeModel(printer: PrinterService(transport: mock))
        model.printerState.isConnected = true    // simulate a paired printer
        model.reduceMotion = true
        model.selection.manaValue = 1            // creature → createToken → auto-prints
        model.getCard()
        await model.lastPrintTask?.value
        XCTAssertFalse(mock.written.isEmpty, "a connected printer with intent prints in the background")
    }

    func testNonPermanentRespectsAutoPrintToggle() async throws {
        let mock = AppMockTransport()
        let model = try makeModel(printer: PrinterService(transport: mock), config: .customDefault)
        model.reduceMotion = true
        model.selection = Selection(manaValue: 1, typeSelection: .types(["instant"]))
        model.printerState.autoPrintInstantsSorceries = false
        model.getCard()
        await model.lastPrintTask?.value
        XCTAssertTrue(mock.written.isEmpty, "instants don't auto-print unless opted in")
    }

    func testScreenOnlyIntentSkipsPrint() async throws {
        let mock = AppMockTransport()
        let model = try makeModel(printer: PrinterService(transport: mock))
        model.reduceMotion = true
        model.printerState.printIntent = false   // Screen-only
        model.selection.manaValue = 1
        model.getCard()
        await model.lastPrintTask?.value
        XCTAssertTrue(mock.written.isEmpty)
    }
}
