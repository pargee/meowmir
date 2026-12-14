import Foundation

/// Supplies the hosted manifest and DB bytes. Abstracted so the update flow is testable without network
/// (DESIGN.md §3: GitHub Releases hosts `manifest.json` + `cards-vN.sqlite`).
public protocol ManifestTransport: Sendable {
    func fetchManifest() async throws -> Manifest
    func downloadDB(filename: String) async throws -> Data
}

/// Checks the hosted manifest against the local copy and, when newer, downloads + verifies + atomically
/// swaps the slim DB (DESIGN.md §15 Phase 2). A failed/corrupt download **keeps the old DB** — never bricks.
public struct UpdateChecker {

    public enum Outcome: Equatable, Sendable {
        case upToDate(localVersion: Int)
        case updated(Manifest)
        case failedKeptOld(reason: String)
    }

    public let localManifestPath: String
    public let localDBPath: String
    public let transport: ManifestTransport

    public init(localManifestPath: String, localDBPath: String, transport: ManifestTransport) {
        self.localManifestPath = localManifestPath
        self.localDBPath = localDBPath
        self.transport = transport
    }

    public func checkAndUpdate() async -> Outcome {
        let localVersion = (try? Manifest.load(fromFileAt: localManifestPath))?.version ?? Int.min

        // 1. Fetch the hosted manifest.
        let remote: Manifest
        do {
            remote = try await transport.fetchManifest()
        } catch {
            return .failedKeptOld(reason: "manifest fetch failed: \(error)")
        }

        // 2. Already current?
        guard remote.version > localVersion else {
            return .upToDate(localVersion: max(localVersion, 0))
        }

        // 3. Refuse a DB stamped for a newer schema than this app understands — keep the working DB and let
        //    the user update the app instead of corrupting state.
        guard remote.schemaVersion <= CardSchema.version else {
            return .failedKeptOld(reason:
                "remote schema v\(remote.schemaVersion) newer than supported v\(CardSchema.version)")
        }

        // 4. Download.
        let data: Data
        do {
            data = try await transport.downloadDB(filename: remote.dbFilename)
        } catch {
            return .failedKeptOld(reason: "download failed: \(error)")
        }

        // 5. Verify checksum before touching the live file.
        let digest = Manifest.sha256Hex(of: data)
        guard digest == remote.sha256 else {
            return .failedKeptOld(reason: "checksum mismatch (got \(digest.prefix(12))…)")
        }

        // 6. Atomic install + manifest bump + migration.
        do {
            try installAtomically(data)
            try Manifest(
                version: remote.version, schemaVersion: remote.schemaVersion, date: remote.date,
                sourceUpdatedAt: remote.sourceUpdatedAt, cardCount: remote.cardCount,
                dbFilename: remote.dbFilename, dbBytes: data.count, sha256: remote.sha256
            ).encoded().write(to: URL(fileURLWithPath: localManifestPath))
            // Bring the freshly-installed DB up to the app's schema (no-op when already current).
            _ = try CardDatabase(path: localDBPath, readonly: false)
        } catch {
            return .failedKeptOld(reason: "install failed: \(error)")
        }

        return .updated(remote)
    }

    /// Write to a sibling temp file, then atomically replace the live DB so a crash never leaves a
    /// half-written file. The previous file is only discarded once the replace succeeds.
    private func installAtomically(_ data: Data) throws {
        let fm = FileManager.default
        let dstURL = URL(fileURLWithPath: localDBPath)
        let dir = dstURL.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmpURL = dir.appendingPathComponent(".\(dstURL.lastPathComponent).incoming-\(UUID().uuidString)")

        try data.write(to: tmpURL, options: .atomic)
        defer { try? fm.removeItem(at: tmpURL) }

        if fm.fileExists(atPath: dstURL.path) {
            _ = try fm.replaceItemAt(dstURL, withItemAt: tmpURL)
        } else {
            try fm.moveItem(at: tmpURL, to: dstURL)
        }
    }
}
