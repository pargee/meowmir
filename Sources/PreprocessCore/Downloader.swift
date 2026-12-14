import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Fetches Scryfall `oracle_cards` per their etiquette (DESIGN.md §3): descriptive User-Agent, bulk not
/// per-roll, two hops (bulk-data index → the `oracle_cards` download URI). Network is isolated here so the
/// transformer stays offline-testable.
///
/// As of 2026-08 Scryfall serves bulk data as gzipped **JSONL** under `jsonl_download_uri`; the old
/// `download_uri` (a plain JSON array) is gone from the index, so reading it fails outright rather than
/// going stale. This downloader gunzips before returning, and `Pipeline` accepts either shape.
public struct Downloader: Sendable {

    public enum DownloadError: Error, CustomStringConvertible {
        case badResponse(Int), missingEntry, badURL(String)
        public var description: String {
            switch self {
            case .badResponse(let c): return "Scryfall returned HTTP \(c)"
            case .missingEntry: return "no `oracle_cards` entry in bulk-data index"
            case .badURL(let u): return "bad URL: \(u)"
            }
        }
    }

    public static let bulkDataIndexURL = "https://api.scryfall.com/bulk-data"
    public static let userAgent = "Meowmir/1.0 (preprocess; +https://github.com/pargee/meowmir)"

    private struct BulkIndex: Decodable { var data: [Entry] }
    private struct Entry: Decodable {
        var type: String
        /// Scryfall's current key. `download_uri` is accepted as a fallback so an older cached index, or a
        /// future reinstatement, still resolves.
        var jsonlDownloadURI: String?
        var downloadURI: String?
        var updatedAt: String?

        var uri: String? { jsonlDownloadURI ?? downloadURI }

        enum CodingKeys: String, CodingKey {
            case type
            case jsonlDownloadURI = "jsonl_download_uri"
            case downloadURI = "download_uri"
            case updatedAt = "updated_at"
        }
    }

    public struct OracleBulk: Sendable {
        public var data: Data
        public var updatedAt: String?
    }

    /// What the bulk-data index says about `oracle_cards`, without downloading it.
    public struct OracleInfo: Sendable {
        public var downloadURI: String
        /// When Scryfall last rebuilt the export. The freshness check compares this against the local
        /// manifest's `source_updated_at`.
        public var updatedAt: String?
    }

    private let session: URLSession
    public init(session: URLSession = .shared) { self.session = session }

    /// Fetch just the bulk-data index (a couple of KB) and pick out the `oracle_cards` entry. Split from the
    /// download so the app can ask "is there anything new?" cheaply, on launch, without pulling 24 MB.
    public func fetchOracleInfo() async throws -> OracleInfo {
        let indexData = try await get(Self.bulkDataIndexURL)
        let index = try JSONDecoder().decode(BulkIndex.self, from: indexData)
        guard let entry = index.data.first(where: { $0.type == "oracle_cards" }), let uri = entry.uri else {
            throw DownloadError.missingEntry
        }
        return OracleInfo(downloadURI: uri, updatedAt: entry.updatedAt)
    }

    /// Resolve the `oracle_cards` download URI + `updated_at`, then download and gunzip the bulk export.
    public func fetchOracleCards() async throws -> OracleBulk {
        let info = try await fetchOracleInfo()
        return OracleBulk(data: try await downloadBulk(from: info.downloadURI), updatedAt: info.updatedAt)
    }

    /// Download and gunzip an already-resolved bulk URI.
    public func downloadBulk(from uri: String) async throws -> Data {
        let payload = try await get(uri)
        return Gzip.isGzipped(payload) ? try Gzip.decompress(payload) : payload
    }

    private func get(_ urlString: String) async throws -> Data {
        guard let url = URL(string: urlString) else { throw DownloadError.badURL(urlString) }
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw DownloadError.badResponse(http.statusCode)
        }
        return data
    }
}
