// swift-tools-version: 6.0
import PackageDescription

// Meowmir app modules (DESIGN.md §2). Built phase by phase; the SwiftUI `App` target arrives in
// Phase 6 as an Xcode project that depends on these libraries. `tools/preprocess` is a separate, standalone
// package.
let package = Package(
    name: "Meowmir",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "CardDB", targets: ["CardDB"]),
        .library(name: "GameEngine", targets: ["GameEngine"]),
        .library(name: "Rendering", targets: ["Rendering"]),
        .library(name: "Printer", targets: ["Printer"]),
        .library(name: "MeowmirApp", targets: ["MeowmirApp"]),
        // Shared with the standalone `tools/preprocess` CLI, which depends on this package.
        .library(name: "PreprocessCore", targets: ["PreprocessCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "6.29.0"),
    ],
    targets: [
        // Phase 2 — slim-DB reader: GRDB models, filtered queries by MV/type/color/rarity/format, search,
        // and the OTA update checker.
        .target(
            name: "CardDB",
            dependencies: [.product(name: "GRDB", package: "GRDB.swift")]
        ),
        .testTarget(
            name: "CardDBTests",
            dependencies: ["CardDB"]
        ),
        // Phase 3 — pure rules engine: buckets, uniform RNG, per-face/layout-aware selection, land gating,
        // no-repeat sessions, history, create-token vs cast-copy annotation. No UI, no printer.
        .target(
            name: "GameEngine",
            dependencies: ["CardDB"]
        ),
        .testTarget(
            name: "GameEngineTests",
            dependencies: ["GameEngine", "CardDB"]
        ),
        // Phase 4 — token layout → width-parameterized 1-bit raster (mixed dither/threshold), mana-symbol
        // parsing, oracle templating, DFC fold, and the shared on-screen card model.
        .target(
            name: "Rendering",
            dependencies: ["CardDB"]
        ),
        .testTarget(
            name: "RenderingTests",
            dependencies: ["Rendering", "CardDB"]
        ),
        // Phase 5 — MX06 BLE transport + protocol commander. Pure packet building is golden-tested; the full
        // print flow runs in tests via a capturing BLE mock (no hardware).
        .target(
            name: "Printer",
            dependencies: ["Rendering"]
        ),
        .testTarget(
            name: "PrinterTests",
            dependencies: ["Printer", "Rendering"]
        ),
        // Scryfall bulk → slim records → SQLite. Lives here rather than inside `tools/preprocess` so the
        // CLI and the on-device refresh share one definition of the transform (ADR-0007, amended by 0018).
        // Pure Swift over Foundation, Compression and the system SQLite3 — no macOS-only API, so it builds
        // for iOS too.
        .target(
            name: "PreprocessCore",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .testTarget(
            name: "PreprocessCoreTests",
            dependencies: ["PreprocessCore"],
            resources: [.copy("Fixtures")]
        ),
        // The CLI driver. A target rather than its own package: a path dependency is identified by its
        // *directory* name, so `tools/preprocess` referring back here would break the moment the repo
        // folder is renamed. Its sources stay where they were.
        .executableTarget(
            name: "preprocess",
            dependencies: ["PreprocessCore"],
            path: "tools/preprocess/Sources/preprocess"
        ),
        // Phase 6 — SwiftUI app: AppModel (single source of truth), the CardStage state machine, and the
        // views. The @main entry + Info.plist live in a thin Xcode wrapper (see docs/adr/0013).
        .target(
            name: "MeowmirApp",
            dependencies: ["CardDB", "GameEngine", "Rendering", "Printer", "PreprocessCore"]
        ),
        .testTarget(
            name: "MeowmirAppTests",
            dependencies: ["MeowmirApp", "CardDB", "GameEngine", "Rendering", "Printer"]
        ),
    ]
)
