import Foundation
import GRDB

/// The slim-DB schema as the *reader* sees it. Mirrors `tools/preprocess` `SQLiteWriter.schema` — the two
/// must stay in lock-step (same tables/columns, same `user_version`). Schema versioning rides on SQLite's
/// `PRAGMA user_version`, which the preprocessor stamps and the app's migrator reads (DESIGN.md §3/§4).
public enum CardSchema {

    /// The schema version this build understands. A DB stamped higher than this is from a newer app.
    public static let version: Int = 1

    /// DDL for a fresh v1 database (no `PRAGMA page_size` — set at file creation time).
    static let createV1 = """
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

    public enum SchemaError: Error, CustomStringConvertible {
        case unsupportedVersion(found: Int, supported: Int)
        public var description: String {
            switch self {
            case let .unsupportedVersion(found, supported):
                return "DB schema version \(found) is newer than supported \(supported)"
            }
        }
    }

    /// Bring `db` up to ``version``. A fresh DB (`user_version == 0`) gets the full v1 schema; a DB already at
    /// the current version is left untouched. A DB stamped *newer* than we understand is a hard error.
    /// (Future versions add `case n: …` steps below and bump ``version``.)
    public static func migrate(_ db: Database) throws {
        var current = try Int.fetchOne(db, sql: "PRAGMA user_version") ?? 0
        if current > version {
            throw SchemaError.unsupportedVersion(found: current, supported: version)
        }
        while current < version {
            switch current {
            case 0:
                try db.execute(sql: createV1)
            default:
                break
            }
            current += 1
        }
        try db.execute(sql: "PRAGMA user_version = \(version)")
    }
}
