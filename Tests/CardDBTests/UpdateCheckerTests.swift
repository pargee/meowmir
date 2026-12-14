import XCTest
import GRDB
@testable import CardDB

/// §15 Phase 2 — the OTA update flow: compare versions, download, verify checksum, atomic swap, and
/// **keep the old DB** on any failure.
final class UpdateCheckerTests: XCTestCase {

    struct MockTransport: ManifestTransport {
        var manifest: Manifest
        var dbBytes: Data
        var failFetch = false
        var failDownload = false

        func fetchManifest() async throws -> Manifest {
            if failFetch { throw URLError(.notConnectedToInternet) }
            return manifest
        }
        func downloadDB(filename: String) async throws -> Data {
            if failDownload { throw URLError(.timedOut) }
            return dbBytes
        }
    }

    private func tempDir() -> String {
        let dir = NSTemporaryDirectory() + "upd-\(UUID().uuidString)"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(atPath: dir) }
        return dir
    }

    /// Bytes of a freshly built, valid v1 slim DB (so post-install migration succeeds).
    private func validDBBytes() throws -> Data {
        let path = try TestSupport.buildFixtureDB(self)
        return try Data(contentsOf: URL(fileURLWithPath: path))
    }

    private func writeLocal(version: Int, dir: String) throws -> (manifestPath: String, dbPath: String) {
        let manifestPath = dir + "/manifest.json"
        let dbPath = dir + "/cards.sqlite"
        let local = Manifest(version: version, schemaVersion: 1, date: "old", sourceUpdatedAt: nil,
                             cardCount: 0, dbFilename: "cards.sqlite", dbBytes: 3, sha256: "old")
        try local.encoded().write(to: URL(fileURLWithPath: manifestPath))
        try Data("OLD".utf8).write(to: URL(fileURLWithPath: dbPath))   // sentinel old DB
        return (manifestPath, dbPath)
    }

    func testHappyPathInstallsAndVerifies() async throws {
        let dir = tempDir()
        let (mPath, dbPath) = try writeLocal(version: 1, dir: dir)
        let bytes = try validDBBytes()
        let remote = Manifest(version: 2, schemaVersion: 1, date: "new", sourceUpdatedAt: "2026-06-01",
                              cardCount: 13, dbFilename: "cards.sqlite", dbBytes: bytes.count,
                              sha256: Manifest.sha256Hex(of: bytes))
        let checker = UpdateChecker(localManifestPath: mPath, localDBPath: dbPath,
                                    transport: MockTransport(manifest: remote, dbBytes: bytes))

        let outcome = await checker.checkAndUpdate()
        guard case .updated(let m) = outcome else { return XCTFail("expected .updated, got \(outcome)") }
        XCTAssertEqual(m.version, 2)

        // The live DB was replaced with a real, queryable DB and the local manifest advanced.
        let installed = try CardDatabase(path: dbPath)
        XCTAssertGreaterThan(try installed.count(CardQuery(rngEligibleOnly: false)), 0)
        XCTAssertEqual(try Manifest.load(fromFileAt: mPath).version, 2)
    }

    func testChecksumMismatchKeepsOldDB() async throws {
        let dir = tempDir()
        let (mPath, dbPath) = try writeLocal(version: 1, dir: dir)
        let bytes = try validDBBytes()
        let remote = Manifest(version: 2, schemaVersion: 1, date: "new", sourceUpdatedAt: nil,
                              cardCount: 13, dbFilename: "cards.sqlite", dbBytes: bytes.count,
                              sha256: String(repeating: "0", count: 64))   // wrong checksum
        let checker = UpdateChecker(localManifestPath: mPath, localDBPath: dbPath,
                                    transport: MockTransport(manifest: remote, dbBytes: bytes))

        let outcome = await checker.checkAndUpdate()
        guard case .failedKeptOld(let reason) = outcome else { return XCTFail("expected failedKeptOld") }
        XCTAssertTrue(reason.contains("checksum"))
        // Old DB + manifest untouched.
        XCTAssertEqual(try String(contentsOf: URL(fileURLWithPath: dbPath), encoding: .utf8), "OLD")
        XCTAssertEqual(try Manifest.load(fromFileAt: mPath).version, 1)
    }

    func testUpToDateNoChange() async throws {
        let dir = tempDir()
        let (mPath, dbPath) = try writeLocal(version: 5, dir: dir)
        let remote = Manifest(version: 5, schemaVersion: 1, date: "same", sourceUpdatedAt: nil, cardCount: 0,
                              dbFilename: "cards.sqlite", dbBytes: 0, sha256: "x")
        let checker = UpdateChecker(localManifestPath: mPath, localDBPath: dbPath,
                                    transport: MockTransport(manifest: remote, dbBytes: Data()))
        guard case .upToDate = await checker.checkAndUpdate() else { return XCTFail("expected .upToDate") }
        XCTAssertEqual(try String(contentsOf: URL(fileURLWithPath: dbPath), encoding: .utf8), "OLD")
    }

    func testNewerSchemaRefused() async throws {
        let dir = tempDir()
        let (mPath, dbPath) = try writeLocal(version: 1, dir: dir)
        let remote = Manifest(version: 9, schemaVersion: 99, date: "new", sourceUpdatedAt: nil, cardCount: 0,
                              dbFilename: "cards.sqlite", dbBytes: 0, sha256: "x")
        let checker = UpdateChecker(localManifestPath: mPath, localDBPath: dbPath,
                                    transport: MockTransport(manifest: remote, dbBytes: Data()))
        guard case .failedKeptOld(let reason) = await checker.checkAndUpdate() else {
            return XCTFail("expected failedKeptOld")
        }
        XCTAssertTrue(reason.contains("schema"))
        XCTAssertEqual(try String(contentsOf: URL(fileURLWithPath: dbPath), encoding: .utf8), "OLD")
    }

    func testFetchFailureKeepsOld() async throws {
        let dir = tempDir()
        let (mPath, dbPath) = try writeLocal(version: 1, dir: dir)
        let remote = Manifest(version: 2, schemaVersion: 1, date: "new", sourceUpdatedAt: nil, cardCount: 0,
                              dbFilename: "cards.sqlite", dbBytes: 0, sha256: "x")
        let checker = UpdateChecker(localManifestPath: mPath, localDBPath: dbPath,
                                    transport: MockTransport(manifest: remote, dbBytes: Data(), failFetch: true))
        guard case .failedKeptOld(let reason) = await checker.checkAndUpdate() else {
            return XCTFail("expected failedKeptOld")
        }
        XCTAssertTrue(reason.contains("manifest fetch"))
        XCTAssertEqual(try String(contentsOf: URL(fileURLWithPath: dbPath), encoding: .utf8), "OLD")
    }
}
