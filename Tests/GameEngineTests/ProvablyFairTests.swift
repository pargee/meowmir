import XCTest
@testable import CardDB
@testable import GameEngine

/// §15 Phase 7 — provably-fair seeding: deterministic, reproducible, verifiable.
final class ProvablyFairTests: XCTestCase {

    func testSeedDeterministic() {
        let a = ProvablyFair.seed(serverSeed: "S", clientSeed: "C", nonce: 0)
        let b = ProvablyFair.seed(serverSeed: "S", clientSeed: "C", nonce: 0)
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, ProvablyFair.seed(serverSeed: "S", clientSeed: "C", nonce: 1))
        XCTAssertNotEqual(a, ProvablyFair.seed(serverSeed: "S", clientSeed: "D", nonce: 0))
    }

    func testGeneratorReproducesSequence() {
        let pf = ProvablyFair(serverSeed: "server", clientSeed: "me", nonce: 3)
        var g1 = pf.generator(), g2 = pf.generator()
        XCTAssertEqual(g1.next(), g2.next())
        XCTAssertEqual(g1.next(), g2.next())
    }

    func testAdvanceIncrementsNonce() {
        var pf = ProvablyFair(serverSeed: "s")
        XCTAssertEqual(pf.nonce, 0)
        pf.advance()
        XCTAssertEqual(pf.nonce, 1)
        XCTAssertTrue(pf.revealString.contains("nonce=1"))
    }

    // A pick is reproducible from the revealed seed.
    func testReproduciblePick() throws {
        let db = try CardDatabase(path: EngineFixture.build(self))
        let engine = GameEngine(provider: db)
        let pf = ProvablyFair(serverSeed: "fixed-seed", clientSeed: "table", nonce: 0)
        let selection = Selection(manaValue: 1, typeSelection: .types(["creature"]),
                                  colors: ColorPool(colors: [.green]))

        var g1 = pf.generator()
        var g2 = pf.generator()
        guard case .generated(let r1) = try engine.generate(selection, config: .customDefault, session: Session(), using: &g1),
              case .generated(let r2) = try engine.generate(selection, config: .customDefault, session: Session(), using: &g2)
        else { return XCTFail() }
        XCTAssertEqual(r1.card.oracleID, r2.card.oracleID, "same seed → same card")
    }
}
