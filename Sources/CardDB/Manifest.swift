import Foundation
import CryptoKit

/// The card-DB version manifest (DESIGN.md §2/§3). Mirrors what `tools/preprocess` emits, so the app can
/// compare its local manifest to the hosted one and decide whether to update.
public struct Manifest: Codable, Equatable, Sendable {
    public var version: Int
    public var schemaVersion: Int
    public var date: String
    public var sourceUpdatedAt: String?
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

    public static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func decode(_ data: Data) throws -> Manifest {
        try JSONDecoder().decode(Manifest.self, from: data)
    }

    public static func load(fromFileAt path: String) throws -> Manifest {
        try decode(try Data(contentsOf: URL(fileURLWithPath: path)))
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}
