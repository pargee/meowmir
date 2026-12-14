import Foundation
import CardDB
import PreprocessCore

/// Keeps the on-device card database current without shipping a new build.
///
/// The app can't wait on someone rebuilding and reinstalling it every time a set drops, and it shouldn't pull
/// 24 MB on every launch either. So this splits in two: a **check** that costs a couple of KB and runs at
/// launch, and a **rebuild** that only happens when the player asks for it from Settings.
///
/// The rebuild runs the very same `PreprocessCore` pipeline the CLI does — download, gunzip, transform, write
/// SQLite — then swaps the file atomically. Any failure leaves the existing database untouched.
public struct CardDataSync: Sendable {

    /// The result of the cheap launch check.
    public enum Freshness: Sendable, Equatable {
        case current
        /// Scryfall has rebuilt its export since ours was built.
        case updateAvailable(sourceUpdatedAt: String)
        /// Couldn't tell — offline, or Scryfall unreachable. Never surfaced as "out of date".
        case unknown
    }

    public struct Progress: Sendable, Equatable {
        public var fraction: Double
        public var message: String
    }

    public let localManifestPath: String
    public let localDBPath: String
    private let downloader: Downloader

    public init(localManifestPath: String, localDBPath: String, downloader: Downloader = Downloader()) {
        self.localManifestPath = localManifestPath
        self.localDBPath = localDBPath
        self.downloader = downloader
    }

    // MARK: - Check

    /// Compare Scryfall's `oracle_cards` build timestamp against the one recorded in our manifest.
    ///
    /// Timestamps rather than card counts: a count can be unchanged while cards are added and removed in the
    /// same update, or while errata rewrites oracle text, so it answers the wrong question. `updated_at`
    /// answers "has the source moved since we last built?", which is exactly what's being asked.
    public func checkFreshness() async -> Freshness {
        guard let info = try? await downloader.fetchOracleInfo(), let remote = info.updatedAt else {
            return .unknown
        }
        guard let local = (try? CardDB.Manifest.load(fromFileAt: localManifestPath))?.sourceUpdatedAt else {
            // No local stamp to compare against — treat the remote build as newer.
            return .updateAvailable(sourceUpdatedAt: remote)
        }
        // ISO-8601 with a fixed offset sorts lexicographically, but parse where we can so a differing
        // fractional-seconds format doesn't read as a change.
        if let remoteDate = Self.parseTimestamp(remote), let localDate = Self.parseTimestamp(local) {
            return remoteDate > localDate ? .updateAvailable(sourceUpdatedAt: remote) : .current
        }
        return remote > local ? .updateAvailable(sourceUpdatedAt: remote) : .current
    }

    static func parseTimestamp(_ string: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: string) { return date }
        return ISO8601DateFormatter().date(from: string)
    }

    // MARK: - Rebuild

    public enum RebuildError: Error, CustomStringConvertible {
        case download(String), transform(String), install(String)
        public var description: String {
            switch self {
            case .download(let m): return "Couldn't download the latest cards. \(m)"
            case .transform(let m): return "Couldn't read the card data. \(m)"
            case .install(let m): return "Couldn't save the new card data. \(m)"
            }
        }
    }

    /// Download the current export, rebuild the slim database, and swap it in.
    ///
    /// Built into a scratch directory first and only moved into place once it opens cleanly, so an
    /// interrupted or corrupt rebuild can't leave the app without a usable database.
    @discardableResult
    public func rebuild(onProgress: @Sendable (Progress) -> Void = { _ in }) async throws -> CardDB.Manifest {
        onProgress(Progress(fraction: 0.05, message: "Checking for new cards…"))
        let info: Downloader.OracleInfo
        do {
            info = try await downloader.fetchOracleInfo()
        } catch {
            throw RebuildError.download("\(error)")
        }

        onProgress(Progress(fraction: 0.1, message: "Downloading card data…"))
        let bulk: Data
        do {
            bulk = try await downloader.downloadBulk(from: info.downloadURI)
        } catch {
            throw RebuildError.download("\(error)")
        }

        onProgress(Progress(fraction: 0.55, message: "Rebuilding the card database…"))
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("meowmir-rebuild-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: scratch) }

        let localManifest = try? CardDB.Manifest.load(fromFileAt: localManifestPath)
        let report: Pipeline.Report
        do {
            let pipeline = Pipeline(options: .init(
                outputDir: scratch.path,
                version: (localManifest?.version ?? 0) + 1,
                date: ISO8601DateFormatter().string(from: Date()),
                sourceUpdatedAt: info.updatedAt,
                // Keeps the CLI's shrink guard: a rebuild that loses more than 10% of the collection is a
                // bad download or an upstream mistake, and refusing it leaves the working database in place.
                prevManifestPath: FileManager.default.fileExists(atPath: localManifestPath)
                    ? localManifestPath : nil))
            report = try pipeline.run(bulkJSON: bulk)
        } catch {
            throw RebuildError.transform("\(error)")
        }

        onProgress(Progress(fraction: 0.9, message: "Saving…"))
        do {
            // Prove it opens before letting it replace the live file.
            _ = try CardDatabase(path: report.dbPath)
            try Self.replaceItem(at: URL(fileURLWithPath: localDBPath),
                                 with: URL(fileURLWithPath: report.dbPath))
            try Self.replaceItem(at: URL(fileURLWithPath: localManifestPath),
                                 with: URL(fileURLWithPath: report.manifestPath))
        } catch {
            throw RebuildError.install("\(error)")
        }

        onProgress(Progress(fraction: 1, message: "Done"))
        return try CardDB.Manifest.load(fromFileAt: localManifestPath)
    }

    /// Move `source` onto `destination`, replacing it if present. Mirrors `UpdateChecker.installAtomically`.
    private static func replaceItem(at destination: URL, with source: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination.path) {
            _ = try fm.replaceItemAt(destination, withItemAt: source)
        } else {
            try fm.moveItem(at: source, to: destination)
        }
    }
}
