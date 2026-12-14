import Foundation
import CardDB

/// A named Custom variant (DESIGN.md §14): "R/G Momir", "Pauper Momir", etc. The in-v1 cousin of the
/// deferred shareable config codes. A recipe captures both the `GameConfig` and the per-game *filters* the
/// player picked (types, Land, colors) — those live on `Selection`, so they're stored alongside here.
public struct GamePreset: Sendable, Equatable, Codable, Identifiable {
    public var id: String { name }
    public var name: String
    public var config: GameConfig
    public var typeSelection: TypeSelection
    public var landSelected: Bool
    public var colors: ColorPool?

    public init(name: String, config: GameConfig,
                typeSelection: TypeSelection = .all, landSelected: Bool = false, colors: ColorPool? = nil) {
        self.name = name
        self.config = config
        self.typeSelection = typeSelection
        self.landSelected = landSelected
        self.colors = colors
    }

    // Decode the filter fields leniently so recipes saved before they existed still load (as "All types").
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        config = try c.decode(GameConfig.self, forKey: .config)
        typeSelection = try c.decodeIfPresent(TypeSelection.self, forKey: .typeSelection) ?? .all
        landSelected = try c.decodeIfPresent(Bool.self, forKey: .landSelected) ?? false
        colors = try c.decodeIfPresent(ColorPool.self, forKey: .colors)
    }
}

/// Persists named presets as JSON (DESIGN.md §9). Backed by an injectable store so it's testable without
/// `UserDefaults`; the app uses the `.userDefaults` factory.
public struct PresetStore {
    private let load: () -> Data?
    private let save: (Data) -> Void

    public init(load: @escaping () -> Data?, save: @escaping (Data) -> Void) {
        self.load = load
        self.save = save
    }

    public func all() -> [GamePreset] {
        guard let data = load() else { return [] }
        return (try? JSONDecoder().decode([GamePreset].self, from: data)) ?? []
    }

    /// Insert or replace by name, then persist.
    public func upsert(_ preset: GamePreset) {
        var presets = all().filter { $0.name != preset.name }
        presets.append(preset)
        presets.sort { $0.name < $1.name }
        persist(presets)
    }

    public func remove(named name: String) {
        persist(all().filter { $0.name != name })
    }

    private func persist(_ presets: [GamePreset]) {
        if let data = try? JSONEncoder().encode(presets) { save(data) }
    }

    #if canImport(Foundation)
    /// UserDefaults-backed store for the app.
    public static func userDefaults(key: String = "meowmir.presets",
                                    defaults: UserDefaults = .standard) -> PresetStore {
        PresetStore(
            load: { defaults.data(forKey: key) },
            save: { defaults.set($0, forKey: key) })
    }
    #endif
}
