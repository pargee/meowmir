import XCTest
@testable import CardDB

/// §15 Phase 7 / ADR-0014 — ranked prefix+substring search and the typeahead `suggest`.
final class SearchRankerTests: XCTestCase {

    func testScoreTiers() {
        XCTAssertEqual(SearchRanker.score(name: "Bolt", query: "bolt"), 0)               // exact
        XCTAssertEqual(SearchRanker.score(name: "Lightning Bolt", query: "light"), 1)    // prefix
        XCTAssertEqual(SearchRanker.score(name: "Lightning Bolt", query: "bolt"), 2)     // word-start
        XCTAssertEqual(SearchRanker.score(name: "Lightning Bolt", query: "ning"), 3)     // substring
        XCTAssertNil(SearchRanker.score(name: "Lightning Bolt", query: "xyz"))
        XCTAssertNil(SearchRanker.score(name: "Bolt", query: ""))
    }

    func testRankOrderingAndTieBreak() {
        let cards = [
            TestSupport.makeCard(oracleID: "a", name: "Counterspell", manaValue: 2, cardTypes: "instant"),
            TestSupport.makeCard(oracleID: "b", name: "Counter", manaValue: 1, cardTypes: "instant"),
            TestSupport.makeCard(oracleID: "c", name: "Arcane Counter", manaValue: 2, cardTypes: "instant"),
        ]
        let ranked = SearchRanker.rank(cards, query: "counter", limit: 10).map(\.name)
        // "Counter" (exact) < "Counterspell" (prefix) < "Arcane Counter" (word-start).
        XCTAssertEqual(ranked, ["Counter", "Counterspell", "Arcane Counter"])
    }

    func testSuggestIncludesTokensAndRanks() throws {
        let db = try CardDatabase(path: TestSupport.buildFixtureDB(self))
        XCTAssertEqual(try db.suggest("light").first?.name, "Lightning Bolt")
        XCTAssertEqual(try db.suggest("bolt").first?.name, "Lightning Bolt")
        XCTAssertTrue(try db.suggest("goblin").contains { $0.name == "Goblin" }, "tokens are searchable")
        XCTAssertTrue(try db.suggest("").isEmpty)
        XCTAssertLessThanOrEqual(try db.suggest("o", limit: 3).count, 3)
    }
}
