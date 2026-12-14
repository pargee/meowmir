import XCTest
import GRDB
@testable import CardDB

/// §15 Phase 2 — schema migration / version handling.
final class CardSchemaTests: XCTestCase {

    private func tempPath(_ ext: String = "sqlite") -> String {
        let p = NSTemporaryDirectory() + "schema-\(UUID().uuidString).\(ext)"
        addTeardownBlock { try? FileManager.default.removeItem(atPath: p) }
        return p
    }

    func testMigrateFreshDBCreatesTablesAndStampsVersion() throws {
        let path = tempPath()
        let q = try DatabaseQueue(path: path)
        try q.write { try CardSchema.migrate($0) }
        try q.read { db in
            XCTAssertEqual(try Int.fetchOne(db, sql: "PRAGMA user_version"), CardSchema.version)
            let tables = try String.fetchAll(db,
                sql: "SELECT name FROM sqlite_master WHERE type='table' ORDER BY name")
            XCTAssertTrue(Set(tables).isSuperset(of: ["card", "card_face", "card_type_map"]))
        }
    }

    func testMigrateIsIdempotent() throws {
        let path = tempPath()
        let q = try DatabaseQueue(path: path)
        try q.write { try CardSchema.migrate($0) }
        try q.write { try CardSchema.migrate($0) }   // second run must be a no-op
        try q.read { XCTAssertEqual(try Int.fetchOne($0, sql: "PRAGMA user_version"), CardSchema.version) }
    }

    func testUnsupportedNewerSchemaThrows() throws {
        let path = tempPath()
        let q = try DatabaseQueue(path: path)
        try q.write { db in
            try CardSchema.migrate(db)
            try db.execute(sql: "PRAGMA user_version = 99")
        }
        try q.write { db in
            XCTAssertThrowsError(try CardSchema.migrate(db)) { error in
                guard case CardSchema.SchemaError.unsupportedVersion = error else {
                    return XCTFail("expected unsupportedVersion, got \(error)")
                }
            }
        }
    }

    // Opening a read-only DB stamped newer than the app understands fails fast.
    func testReadOnlyOpenRejectsNewerSchema() throws {
        let path = tempPath()
        let q = try DatabaseQueue(path: path)
        try q.write { db in
            try CardSchema.migrate(db)
            try db.execute(sql: "PRAGMA user_version = 99")
        }
        _ = q   // ensure the writer is closed before reopening
        XCTAssertThrowsError(try CardDatabase(path: path, readonly: true))
    }
}
