import Foundation
import SQLite3

/// Writes the slim records to a fresh `cards.sqlite` (DESIGN.md §4). Uses the system SQLite3 C library so the
/// preprocessor has zero external dependencies; the output is plain SQLite that GRDB reads in Phase 2.
public final class SQLiteWriter {

    public enum WriteError: Error, CustomStringConvertible {
        case open(String), exec(String), prepare(String), step(String)
        public var description: String {
            switch self {
            case .open(let m): return "sqlite open failed: \(m)"
            case .exec(let m): return "sqlite exec failed: \(m)"
            case .prepare(let m): return "sqlite prepare failed: \(m)"
            case .step(let m): return "sqlite step failed: \(m)"
            }
        }
    }

    // Transient destructor so SQLite copies bound text immediately.
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public static let schemaVersion = 1

    public static let schema = """
    PRAGMA page_size = 4096;
    PRAGMA user_version = \(schemaVersion);

    CREATE TABLE card (
        oracle_id       TEXT PRIMARY KEY,
        scryfall_id     TEXT,
        name            TEXT NOT NULL,
        mana_value      INTEGER NOT NULL,
        mana_cost       TEXT,
        type_line       TEXT,
        card_types      TEXT,
        oracle_text     TEXT,
        power           TEXT,
        toughness       TEXT,
        loyalty         TEXT,
        colors          TEXT,
        color_identity  TEXT,
        rarity          TEXT,
        legalities      TEXT,
        layout          TEXT,
        art_crop_uri    TEXT,
        image_uri       TEXT,
        is_land         INTEGER NOT NULL DEFAULT 0,
        is_basic_land   INTEGER NOT NULL DEFAULT 0,
        is_token        INTEGER NOT NULL DEFAULT 0,
        rng_eligible    INTEGER NOT NULL DEFAULT 1,
        banned          INTEGER NOT NULL DEFAULT 0
    );

    CREATE TABLE card_face (
        oracle_id       TEXT NOT NULL,
        face_index      INTEGER NOT NULL,
        name            TEXT,
        mana_cost       TEXT,
        type_line       TEXT,
        card_types      TEXT,
        oracle_text     TEXT,
        power           TEXT,
        toughness       TEXT,
        loyalty         TEXT,
        art_crop_uri    TEXT,
        image_uri       TEXT,
        PRIMARY KEY (oracle_id, face_index)
    );

    -- Match-ANY type membership (DESIGN.md §4): one row per (card, type).
    CREATE TABLE card_type_map (
        oracle_id       TEXT NOT NULL,
        card_type       TEXT NOT NULL,
        PRIMARY KEY (oracle_id, card_type)
    );

    CREATE INDEX idx_card_mana_value ON card(mana_value);
    CREATE INDEX idx_card_rng_mv     ON card(rng_eligible, mana_value);
    CREATE INDEX idx_card_banned     ON card(banned);
    CREATE INDEX idx_ctm_type        ON card_type_map(card_type);
    """

    private var db: OpaquePointer?

    public init() {}

    /// Write all results to `path`, replacing any existing file. Single transaction → deterministic + fast.
    public func write(_ results: [TransformResult], to path: String) throws {
        try? FileManager.default.removeItem(atPath: path)

        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK else {
            throw WriteError.open(lastMessage())
        }
        defer { sqlite3_close(db); db = nil }

        try exec(Self.schema)
        try exec("BEGIN TRANSACTION;")

        let cardSQL = """
        INSERT INTO card (oracle_id,scryfall_id,name,mana_value,mana_cost,type_line,card_types,oracle_text,
        power,toughness,loyalty,colors,color_identity,rarity,legalities,layout,art_crop_uri,image_uri,
        is_land,is_basic_land,is_token,rng_eligible,banned)
        VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?);
        """
        let faceSQL = """
        INSERT INTO card_face (oracle_id,face_index,name,mana_cost,type_line,card_types,oracle_text,
        power,toughness,loyalty,art_crop_uri,image_uri) VALUES (?,?,?,?,?,?,?,?,?,?,?,?);
        """
        let mapSQL = "INSERT OR IGNORE INTO card_type_map (oracle_id,card_type) VALUES (?,?);"

        let cardStmt = try prepare(cardSQL)
        let faceStmt = try prepare(faceSQL)
        let mapStmt = try prepare(mapSQL)
        defer { sqlite3_finalize(cardStmt); sqlite3_finalize(faceStmt); sqlite3_finalize(mapStmt) }

        for r in results {
            let c = r.card
            bind(cardStmt, [
                .text(c.oracleID), .text(c.scryfallID), .text(c.name), .int(c.manaValue), .text(c.manaCost),
                .text(c.typeLine), .text(c.cardTypes.joined(separator: ",")), .text(c.oracleText),
                .textOpt(c.power), .textOpt(c.toughness), .textOpt(c.loyalty), .text(c.colors),
                .text(c.colorIdentity), .text(c.rarity), .text(c.legalities), .text(c.layout),
                .textOpt(c.artCropURI), .textOpt(c.imageURI), .bool(c.isLand), .bool(c.isBasicLand),
                .bool(c.isToken), .bool(c.rngEligible), .bool(c.banned),
            ])
            try stepReset(cardStmt)

            for t in c.cardTypes {
                bind(mapStmt, [.text(c.oracleID), .text(t)])
                try stepReset(mapStmt)
            }

            for f in r.faces {
                bind(faceStmt, [
                    .text(f.oracleID), .int(f.faceIndex), .text(f.name), .text(f.manaCost), .text(f.typeLine),
                    .text(f.cardTypes.joined(separator: ",")), .text(f.oracleText), .textOpt(f.power),
                    .textOpt(f.toughness), .textOpt(f.loyalty), .textOpt(f.artCropURI), .textOpt(f.imageURI),
                ])
                try stepReset(faceStmt)
            }
        }

        try exec("COMMIT;")
    }

    // MARK: - C API plumbing

    private enum Value {
        case text(String), textOpt(String?), int(Int), bool(Bool)
    }

    private func bind(_ stmt: OpaquePointer?, _ values: [Value]) {
        sqlite3_reset(stmt)
        sqlite3_clear_bindings(stmt)
        for (i, v) in values.enumerated() {
            let idx = Int32(i + 1)
            switch v {
            case .text(let s): sqlite3_bind_text(stmt, idx, s, -1, Self.transient)
            case .textOpt(let s):
                if let s { sqlite3_bind_text(stmt, idx, s, -1, Self.transient) }
                else { sqlite3_bind_null(stmt, idx) }
            case .int(let n): sqlite3_bind_int64(stmt, idx, Int64(n))
            case .bool(let b): sqlite3_bind_int(stmt, idx, b ? 1 : 0)
            }
        }
    }

    private func stepReset(_ stmt: OpaquePointer?) throws {
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw WriteError.step(lastMessage()) }
        sqlite3_reset(stmt)
    }

    private func prepare(_ sql: String) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw WriteError.prepare(lastMessage())
        }
        return stmt
    }

    private func exec(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw WriteError.exec(lastMessage()) }
    }

    private func lastMessage() -> String {
        guard let db, let c = sqlite3_errmsg(db) else { return "unknown error" }
        return String(cString: c)
    }
}
