import Foundation
import CryptoKit

/// The version manifest the app checks for OTA card updates (DESIGN.md §2/§3): version, date, checksum.
public struct Manifest: Codable, Equatable, Sendable {
    public var version: Int                 // monotonically increasing DB content version
    public var schemaVersion: Int           // slim-DB schema version (migration trigger)
    public var date: String                 // ISO-8601 build date
    public var sourceUpdatedAt: String?     // Scryfall bulk `updated_at`, when known
    public var cardCount: Int
    public var dbFilename: String
    public var dbBytes: Int
    public var sha256: String

    public init(
        version: Int, schemaVersion: Int, date: String, sourceUpdatedAt: String?, cardCount: Int,
        dbFilename: String, dbBytes: Int, sha256: String
    ) {
        self.version = version; self.schemaVersion = schemaVersion; self.date = date
        self.sourceUpdatedAt = sourceUpdatedAt; self.cardCount = cardCount; self.dbFilename = dbFilename
        self.dbBytes = dbBytes; self.sha256 = sha256
    }

    enum CodingKeys: String, CodingKey {
        case version
        case schemaVersion = "schema_version"
        case date
        case sourceUpdatedAt = "source_updated_at"
        case cardCount = "card_count"
        case dbFilename = "db_filename"
        case dbBytes = "db_bytes"
        case sha256
    }

    /// SHA-256 hex digest of a file's bytes.
    public static func sha256Hex(ofFileAt path: String) throws -> String {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        return sha256Hex(of: data)
    }

    public static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Pretty, stable JSON (sorted keys) for committing/diffing the manifest.
    public func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    public static func load(fromFileAt path: String) throws -> Manifest {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        return try JSONDecoder().decode(Manifest.self, from: data)
    }
}
