import XCTest
@testable import PreprocessCore

/// Scryfall retired the plain-JSON bulk export on 2026-07-20 in favour of gzipped JSONL, so the decoder has
/// to handle both that and the legacy array (which `--input` and the fixtures still use).
final class BulkDecodeTests: XCTestCase {

    func testDecodesJSONL() throws {
        let jsonl = """
        {"oracle_id":"a","name":"Alpha","type_line":"Creature — Bear","layout":"normal"}
        {"oracle_id":"b","name":"Beta","type_line":"Instant","layout":"normal"}
        """
        let cards = try Pipeline.decodeCards(Data(jsonl.utf8))
        XCTAssertEqual(cards.compactMap(\.name), ["Alpha", "Beta"])
    }

    /// Blank lines and CRLF shouldn't sink a 100MB+ export.
    func testJSONLToleratesBlankLinesAndCRLF() throws {
        let jsonl = "{\"oracle_id\":\"a\",\"name\":\"Alpha\"}\r\n\n{\"oracle_id\":\"b\",\"name\":\"Beta\"}\n\n"
        XCTAssertEqual(try Pipeline.decodeCards(Data(jsonl.utf8)).compactMap(\.name), ["Alpha", "Beta"])
    }

    func testStillDecodesLegacyJSONArray() throws {
        let array = #"[{"oracle_id":"a","name":"Alpha"},{"oracle_id":"b","name":"Beta"}]"#
        XCTAssertEqual(try Pipeline.decodeCards(Data(array.utf8)).compactMap(\.name), ["Alpha", "Beta"])
    }

    /// The bytes are a real `.gz` — Scryfall serves a gzipped *file*, not transport-encoded gzip, so
    /// URLSession hands it over still compressed.
    /// The real export inflates to ~193 MB and is consumed a megabyte at a time, so most lines land across
    /// an inflate-chunk boundary. This fixture inflates to ~4.8 MB — several chunks — and every line must
    /// still be reassembled exactly once.
    func testStreamsAcrossInflateChunkBoundaries() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/multichunk", withExtension: "jsonl.gz"))
        let gz = try Data(contentsOf: url)

        var names: [String] = []
        try Pipeline.forEachCard(gz) { names.append($0.name ?? "") }

        XCTAssertEqual(names.count, 20_000, "no line dropped or double-counted at a chunk seam")
        XCTAssertEqual(names.first, "Streamed Bear 0")
        XCTAssertEqual(names.last, "Streamed Bear 19999")
        XCTAssertEqual(Set(names).count, 20_000, "no line merged with its neighbour")
    }

    func testGunzipsJSONL() throws {
        let base64 = """
        H4sIAMBNfWoC/6tWyi9KTM5Jjc9MUbJSSq/STVTSUcpLzE0F8tyrMgsKUlMUHHMKMkDCJZUFqfE5mXkgOeei1MSS\
        0qJUhUcNUxScUhOLgPI5iZX5pSVAybz8otzEHKVarmp005MwTXdKLUE33DOvuCQxrwSrkQDHyqwtsQAAAA==
        """
        let gz = try XCTUnwrap(Data(base64Encoded: base64))
        XCTAssertTrue(Gzip.isGzipped(gz))
        XCTAssertFalse(Gzip.isGzipped(Data("[]".utf8)))

        let cards = try Pipeline.decodeCards(gz)
        XCTAssertEqual(cards.compactMap(\.name), ["Gzipped Alpha", "Gzipped Beta"])
        XCTAssertEqual(cards.first?.typeLine, "Creature — Bear", "UTF-8 survives the round trip")
    }
}

/// §15 Phase 1 — end-to-end: write the slim SQLite + manifest, then verify via the `sqlite3` CLI;
/// plus the manifest checksum, determinism, and the card-count anomaly guard.
final class PipelineTests: XCTestCase {

    private func tempDir() throws -> String {
        let dir = NSTemporaryDirectory() + "meowmir-pp-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(atPath: dir) }
        return dir
    }

    private func runPipeline(into dir: String, prev: String? = nil, allowShrink: Bool = false) throws -> Pipeline.Report {
        let opts = Pipeline.Options(
            outputDir: dir, version: 7, date: "2026-06-03T00:00:00Z",
            sourceUpdatedAt: "2026-06-01T00:00:00Z", prevManifestPath: prev, allowShrink: allowShrink
        )
        return try Pipeline(options: opts).run(bulkJSON: try Fixtures.cardsJSONData())
    }

    /// Query the generated DB with the system `sqlite3` CLI (avoids linking SQLite into the test target).
    @discardableResult
    private func sqlite(_ db: String, _ query: String) throws -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        proc.arguments = [db, query]
        let pipe = Pipe()
        proc.standardOutput = pipe
        try proc.run()
        proc.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func testManifestAndDB() throws {
        let dir = try tempDir()
        let report = try runPipeline(into: dir)

        XCTAssertEqual(report.manifest.cardCount, 18)
        XCTAssertEqual(report.manifest.version, 7)
        XCTAssertEqual(report.manifest.schemaVersion, SQLiteWriter.schemaVersion)
        XCTAssertEqual(report.manifest.sha256.count, 64)
        XCTAssertGreaterThan(report.manifest.dbBytes, 0)
        XCTAssertEqual(report.manifest.sourceUpdatedAt, "2026-06-01T00:00:00Z")

        XCTAssertTrue(FileManager.default.fileExists(atPath: report.dbPath))
        XCTAssertTrue(FileManager.default.fileExists(atPath: report.manifestPath))

        // Recompute checksum to confirm the manifest matches the file on disk.
        XCTAssertEqual(report.manifest.sha256, try Manifest.sha256Hex(ofFileAt: report.dbPath))
    }

    func testSQLiteContents() throws {
        let dir = try tempDir()
        let report = try runPipeline(into: dir)
        let db = report.dbPath

        XCTAssertEqual(try sqlite(db, "SELECT COUNT(*) FROM card;"), "18")
        XCTAssertEqual(try sqlite(db, "SELECT COUNT(*) FROM card WHERE oracle_id='oracle-lightning-bolt';"), "1")
        XCTAssertEqual(try sqlite(db, "SELECT COUNT(*) FROM card WHERE rng_eligible=0;"), "6")
        XCTAssertEqual(try sqlite(db, "SELECT COUNT(*) FROM card_face;"), "4", "tangled (2) + reckless waif (2)")
        XCTAssertEqual(try sqlite(db, "SELECT mana_value FROM card WHERE oracle_id='oracle-fireball';"), "1")
        XCTAssertEqual(try sqlite(db, "SELECT power FROM card WHERE oracle_id='oracle-tarmogoyf';"), "*")

        // Match-any membership: a Golem artifact creature is in BOTH buckets via the join table.
        let wbTypes = try sqlite(db,
            "SELECT card_type FROM card_type_map WHERE oracle_id='oracle-walking-ballista' ORDER BY card_type;")
        XCTAssertEqual(wbTypes, "artifact\ncreature")

        // user_version pragma carries the schema version for migrations.
        XCTAssertEqual(try sqlite(db, "PRAGMA user_version;"), "\(SQLiteWriter.schemaVersion)")
    }

    func testDeterministicDBBytes() throws {
        let a = try runPipeline(into: try tempDir())
        let b = try runPipeline(into: try tempDir())
        XCTAssertEqual(a.manifest.sha256, b.manifest.sha256, "same input → byte-identical DB")
    }

    func testCountAnomalyGuard() throws {
        let dir = try tempDir()
        // Write a prior manifest claiming a much larger DB.
        let prev = Manifest(
            version: 6, schemaVersion: 1, date: "2026-05-01T00:00:00Z", sourceUpdatedAt: nil,
            cardCount: 1000, dbFilename: "cards.sqlite", dbBytes: 1, sha256: "x"
        )
        let prevPath = (dir as NSString).appendingPathComponent("prev.json")
        try prev.jsonData().write(to: URL(fileURLWithPath: prevPath))

        // Hard fail by default on a sharp drop.
        let strict = Pipeline(options: .init(outputDir: dir, date: "d", prevManifestPath: prevPath))
        XCTAssertThrowsError(try strict.checkCountAnomaly(newCount: 16)) { error in
            XCTAssertTrue("\(error)".contains("dropped"))
        }

        // allowShrink downgrades it to a warning.
        let lenient = Pipeline(options: .init(outputDir: dir, date: "d", prevManifestPath: prevPath, allowShrink: true))
        let warning = try lenient.checkCountAnomaly(newCount: 16)
        XCTAssertNotNil(warning)

        // No anomaly when the count holds.
        let steady = Pipeline(options: .init(outputDir: dir, date: "d", prevManifestPath: prevPath))
        XCTAssertNil(try steady.checkCountAnomaly(newCount: 1000))
    }
}
