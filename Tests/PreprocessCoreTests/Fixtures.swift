import XCTest
import Foundation
@testable import PreprocessCore

enum Fixtures {
    /// Raw bytes of the bundled `Fixtures/cards.json`.
    static func cardsJSONData() throws -> Data {
        let url = try cardsJSONURL()
        return try Data(contentsOf: url)
    }

    static func cardsJSONURL() throws -> URL {
        if let url = Bundle.module.url(forResource: "cards", withExtension: "json", subdirectory: "Fixtures") {
            return url
        }
        if let url = Bundle.module.url(forResource: "cards", withExtension: "json") {
            return url
        }
        throw XCTSkip("cards.json fixture not found in test bundle")
    }

    static func decodedCards() throws -> [ScryfallCard] {
        try JSONDecoder().decode([ScryfallCard].self, from: cardsJSONData())
    }
}
