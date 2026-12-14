import XCTest
@testable import CardDB
@testable import GameEngine

/// §15 Phase 7 — named presets persist and round-trip; GameConfig is Codable.
final class GamePresetTests: XCTestCase {

    final class Box { var data: Data? }

    private func memoryStore(_ box: Box) -> PresetStore {
        PresetStore(load: { box.data }, save: { box.data = $0 })
    }

    func testGameConfigCodableRoundTrip() throws {
        var config = GameConfig.customDefault
        config.defaultColorPool = ColorPool(colors: [.red, .green], colorlessMode: .exclude)
        config.format = FormatLegality(format: "modern", includeBanned: true)
        config.rarities = ["common"]
        config.banlist = ["x", "y"]
        let data = try JSONEncoder().encode(config)
        XCTAssertEqual(try JSONDecoder().decode(GameConfig.self, from: data), config)
    }

    func testUpsertRemoveAndSort() {
        let box = Box()
        let store = memoryStore(box)
        store.upsert(GamePreset(name: "Pauper Momir", config: .customDefault))
        store.upsert(GamePreset(name: "R/G Momir", config: .customDefault))
        XCTAssertEqual(store.all().map(\.name), ["Pauper Momir", "R/G Momir"])  // sorted

        // Upsert replaces by name (no duplicate).
        var rg = GameConfig.customDefault; rg.mvCap = 12
        store.upsert(GamePreset(name: "R/G Momir", config: rg))
        XCTAssertEqual(store.all().count, 2)
        XCTAssertEqual(store.all().first { $0.name == "R/G Momir" }?.config.mvCap, 12)

        store.remove(named: "Pauper Momir")
        XCTAssertEqual(store.all().map(\.name), ["R/G Momir"])
    }

    /// A recipe captures the per-game filters (types, Land, colors), not just the config.
    func testPresetRoundTripsFilters() throws {
        let preset = GamePreset(
            name: "Lands & Creatures", config: .customDefault,
            typeSelection: .types(["creature", "artifact"]), landSelected: true,
            colors: ColorPool(colors: [.red, .green], colorlessMode: .exclude))
        let data = try JSONEncoder().encode(preset)
        let decoded = try JSONDecoder().decode(GamePreset.self, from: data)
        XCTAssertEqual(decoded, preset)
        XCTAssertEqual(decoded.typeSelection, .types(["creature", "artifact"]))
        XCTAssertTrue(decoded.landSelected)
        XCTAssertEqual(decoded.colors?.colors, [.red, .green])
    }

    /// Recipes saved before the filter fields existed still decode (as "All types", no Land/colors).
    func testLegacyPresetDecodesWithDefaultFilters() throws {
        let config = try JSONEncoder().encode(GameConfig.customDefault)
        let legacy = #"{"name":"Old","config":\#(String(data: config, encoding: .utf8)!)}"#
        let decoded = try JSONDecoder().decode(GamePreset.self, from: Data(legacy.utf8))
        XCTAssertEqual(decoded.name, "Old")
        XCTAssertEqual(decoded.typeSelection, .all)
        XCTAssertFalse(decoded.landSelected)
        XCTAssertNil(decoded.colors)
    }
}
