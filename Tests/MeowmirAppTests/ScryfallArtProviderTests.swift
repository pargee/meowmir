#if canImport(CoreGraphics) && canImport(ImageIO)
import XCTest
@testable import CardDB
@testable import MeowmirApp

/// §15 Phase 7 / §3 — art is fetched once and served from disk thereafter; offline cache-miss → nil.
@available(iOS 17, macOS 14, *)
final class ScryfallArtProviderTests: XCTestCase {

    private func tempDir() -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("art-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func cardWithArt() -> Card {
        Card(oracleID: "oid", scryfallID: "s", name: "Card", manaValue: 1, manaCost: "", typeLine: "",
             cardTypes: "", oracleText: "", power: nil, toughness: nil, loyalty: nil, colors: "",
             colorIdentity: "", rarity: "common", legalities: "{}", layout: "normal",
             artCropURI: "https://img.test/art", imageURI: "https://img.test/full",
             isLand: false, isBasicLand: false, isToken: false, rngEligible: true, banned: false)
    }

    func testFetchesOnceThenCaches() async {
        let png = tinyPNG()
        let counter = Counter()
        let provider = ScryfallArtProvider(cacheDir: tempDir()) { _ in counter.bump(); return png }
        let card = cardWithArt()

        let first = await provider.art(for: card, faceIndex: 0, kind: .full)
        XCTAssertNotNil(first)
        let second = await provider.art(for: card, faceIndex: 0, kind: .full)
        XCTAssertNotNil(second)
        XCTAssertEqual(counter.value, 1, "fetched once; second call hits the disk cache")
    }

    func testOfflineCacheMissReturnsNil() async {
        let provider = ScryfallArtProvider(cacheDir: tempDir()) { _ in throw URLError(.notConnectedToInternet) }
        let result = await provider.art(for: cardWithArt(), faceIndex: 0, kind: .full)
        XCTAssertNil(result, "no cached art + offline → nil (text-only / placeholder fallback)")
    }

    func testNoURIReturnsNilWithoutFetching() async {
        let counter = Counter()
        let provider = ScryfallArtProvider(cacheDir: tempDir()) { _ in counter.bump(); return Data() }
        var card = cardWithArt(); card.artCropURI = nil
        let result = await provider.art(for: card, faceIndex: 0, kind: .artCrop)
        XCTAssertNil(result)
        XCTAssertEqual(counter.value, 0)
    }

    final class Counter: @unchecked Sendable {
        private let lock = NSLock(); private var n = 0
        func bump() { lock.lock(); n += 1; lock.unlock() }
        var value: Int { lock.lock(); defer { lock.unlock() }; return n }
    }
}
#endif
