import SwiftUI
import CardDB
import GameEngine
import Printer
import MeowmirApp

/// The iOS app entry (ADR-0013 / docs/app-packaging.md). Copies the bundled seed DB to a writable location
/// on first launch, wires the dependencies, and keeps the screen awake while playing (§7).
@main
struct MeowmirMain: App {
    @State private var model: AppModel

    init() {
        let db = Self.openDatabase()
        let engine = GameEngine(provider: db)
        let printer = PrinterService(transport: CoreBluetoothTransport())
        let artDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ArtCache")
        let art = ScryfallArtProvider(cacheDir: artDir)

        let version = (try? Manifest.load(fromFileAt: Self.manifestURL().path))?.version ?? 0
        let count = (try? db.count(CardQuery(rngEligibleOnly: false))) ?? 0

        // On-device card refresh: checks Scryfall cheaply at launch, rebuilds only when asked. Points at the
        // writable copies, never the read-only bundled seed.
        let sync = CardDataSync(localManifestPath: Self.manifestURL().path,
                                localDBPath: Self.writableDBURL().path)

        _model = State(initialValue: AppModel(
            engine: engine, db: db, printerService: printer, artProvider: art,
            config: .classic, dataState: DataState(dbVersion: version, cardCount: count),
            cardDataSync: sync,
            reopenDatabase: { try CardDatabase(path: Self.writableDBURL().path, readonly: false) }))
    }

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
                .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        }
    }

    // MARK: - Seed DB

    private static func appSupportDir() -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func writableDBURL() -> URL { appSupportDir().appendingPathComponent("cards.sqlite") }
    private static func manifestURL() -> URL { appSupportDir().appendingPathComponent("manifest.json") }

    /// Copy the read-only bundled seed into Application Support on first launch, then open the writable copy.
    /// The bundled seed remains a permanent fallback (ADR-0003).
    private static func openDatabase() -> CardDatabase {
        let writable = writableDBURL()
        let fm = FileManager.default

        if let seed = Bundle.main.url(forResource: "cards", withExtension: "sqlite") {
            if !fm.fileExists(atPath: writable.path) {
                try? fm.copyItem(at: seed, to: writable)
                if let seedManifest = Bundle.main.url(forResource: "manifest", withExtension: "json") {
                    try? fm.copyItem(at: seedManifest, to: manifestURL())
                }
            }
            if let db = try? CardDatabase(path: writable.path, readonly: false) { return db }
            return try! CardDatabase(path: seed.path)   // fallback: read-only bundled seed
        }

        // No bundled seed (shouldn't happen in a shipped build): open/seed an empty writable DB.
        return try! CardDatabase(path: writable.path, readonly: false)
    }
}
