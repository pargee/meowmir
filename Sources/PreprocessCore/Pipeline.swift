import Foundation

/// Orchestrates decode → transform → write → manifest, and computes the count-drop anomaly guard (§3/§15).
/// I/O-light and synchronous so it's testable end-to-end with in-memory JSON + a temp file path.
public struct Pipeline {

    public struct Options: Sendable {
        public var outputDir: String
        public var dbFilename: String
        public var version: Int
        public var date: String                 // ISO-8601; injected for determinism
        public var sourceUpdatedAt: String?
        public var prevManifestPath: String?
        public var shrinkThreshold: Double      // alert if newCount < prevCount * (1 - threshold)
        public var allowShrink: Bool

        public init(
            outputDir: String, dbFilename: String = "cards.sqlite", version: Int = 1, date: String,
            sourceUpdatedAt: String? = nil, prevManifestPath: String? = nil,
            shrinkThreshold: Double = 0.10, allowShrink: Bool = false
        ) {
            self.outputDir = outputDir; self.dbFilename = dbFilename; self.version = version
            self.date = date; self.sourceUpdatedAt = sourceUpdatedAt; self.prevManifestPath = prevManifestPath
            self.shrinkThreshold = shrinkThreshold; self.allowShrink = allowShrink
        }
    }

    public struct Report: Sendable {
        public var manifest: Manifest
        public var diagnostics: CardTransformer.Diagnostics
        public var dbPath: String
        public var manifestPath: String
        public var anomaly: String?             // non-nil when the count dropped sharply
    }

    public enum PipelineError: Error, CustomStringConvertible {
        case decode(String)
        case countAnomaly(String)
        public var description: String {
            switch self {
            case .decode(let m): return "failed to decode Scryfall JSON: \(m)"
            case .countAnomaly(let m): return m
            }
        }
    }

    public var options: Options
    public init(options: Options) { self.options = options }

    /// Decode a bulk payload in whichever shape it arrives.
    ///
    /// Scryfall switched bulk exports to gzipped **JSONL** on 2026-07-20 (announced 2026-07-01): one card
    /// object per line, no wrapping array, no commas. A plain JSON array is still accepted so `--input`
    /// keeps working with an older dump, and the test fixtures don't have to be regenerated. Gzip is
    /// unwrapped here too, so `--input` accepts a `.gz` straight off Scryfall.
    static func decodeCards(_ payload: Data) throws -> [ScryfallCard] {
        var cards: [ScryfallCard] = []
        cards.reserveCapacity(40_000)
        try forEachCard(payload) { cards.append($0) }
        return cards
    }

    /// Stream the payload one card at a time, never holding the whole export in memory.
    ///
    /// JSONL is what makes this possible: one object per line means we can inflate a megabyte, split on
    /// newlines, decode each line and drop it. The alternative — inflate 193 MB, then build an array of
    /// 38,000 decoded cards on top of it — is comfortable on a Mac and a jetsam risk on a phone, and the
    /// on-device refresh runs this exact code.
    static func forEachCard(_ payload: Data, _ body: (ScryfallCard) throws -> Void) throws {
        let decoder = JSONDecoder()

        // The legacy shape is a single JSON array, which can't be streamed — decode it whole. Only reached
        // by `--input` with an old local dump, or the fixtures.
        let head = payload.prefix(64)
        let whitespace: Set<UInt8> = [0x20, 0x09, 0x0a, 0x0d]
        if !Gzip.isGzipped(payload), head.first(where: { !whitespace.contains($0) }) == UInt8(ascii: "[") {
            for card in try decoder.decode([ScryfallCard].self, from: payload) { try body(card) }
            return
        }

        // Carries the tail of a chunk that stopped mid-line into the next one.
        var pending = Data()
        func consume(_ chunk: Data) throws {
            pending.append(chunk)
            var lineStart = pending.startIndex
            while let newline = pending[lineStart...].firstIndex(of: UInt8(ascii: "\n")) {
                try decodeLine(pending[lineStart..<newline])
                lineStart = pending.index(after: newline)
            }
            // Copy the remainder into fresh storage rather than re-slicing. A Data slice keeps its *entire*
            // backing buffer alive, so slicing the consumed prefix away in a loop grows the retained
            // allocation to the size of the whole export — 500 MB resident by the end of a run.
            pending = Data(pending[lineStart...])
        }
        func decodeLine(_ line: Data.SubSequence) throws {
            // Tolerate a trailing \r and stray blank lines rather than failing the whole export.
            let trimmed = line.last == UInt8(ascii: "\r") ? line.dropLast() : line
            guard !trimmed.isEmpty else { return }
            try body(try decoder.decode(ScryfallCard.self, from: Data(trimmed)))
        }

        if Gzip.isGzipped(payload) {
            try Gzip.decompress(payload) { try consume($0) }
        } else {
            try consume(payload)
        }
        try decodeLine(pending[...])   // a final line with no trailing newline
    }

    /// Run against already-loaded bulk JSON bytes.
    public func run(bulkJSON: Data) throws -> Report {
        var accumulator = CardTransformer.Accumulator()
        do {
            try Self.forEachCard(bulkJSON) { accumulator.add($0) }
        } catch {
            throw PipelineError.decode("\(error)")
        }
        let (results, diag) = accumulator.finish()

        let fm = FileManager.default
        try fm.createDirectory(atPath: options.outputDir, withIntermediateDirectories: true)
        let dbPath = (options.outputDir as NSString).appendingPathComponent(options.dbFilename)

        try SQLiteWriter().write(results, to: dbPath)

        let attrs = try? fm.attributesOfItem(atPath: dbPath)
        let bytes = (attrs?[.size] as? Int) ?? 0
        let sha = try Manifest.sha256Hex(ofFileAt: dbPath)

        let manifest = Manifest(
            version: options.version,
            schemaVersion: SQLiteWriter.schemaVersion,
            date: options.date,
            sourceUpdatedAt: options.sourceUpdatedAt,
            cardCount: results.count,
            dbFilename: options.dbFilename,
            dbBytes: bytes,
            sha256: sha
        )

        let manifestPath = (options.outputDir as NSString).appendingPathComponent("manifest.json")
        try manifest.jsonData().write(to: URL(fileURLWithPath: manifestPath))

        let anomaly = try checkCountAnomaly(newCount: results.count)

        return Report(
            manifest: manifest, diagnostics: diag, dbPath: dbPath,
            manifestPath: manifestPath, anomaly: anomaly
        )
    }

    /// Compares against a prior manifest's card count. Returns an alert string if the drop exceeds the
    /// threshold; throws (hard fail) unless `allowShrink`. Returns nil when there's nothing to compare.
    public func checkCountAnomaly(newCount: Int) throws -> String? {
        guard let prevPath = options.prevManifestPath,
              let prev = try? Manifest.load(fromFileAt: prevPath) else { return nil }
        let floor = Double(prev.cardCount) * (1.0 - options.shrinkThreshold)
        guard Double(newCount) < floor else { return nil }
        let pct = prev.cardCount == 0 ? 0 : Int((1.0 - Double(newCount) / Double(prev.cardCount)) * 100)
        let msg = "⚠️ card count dropped \(pct)% (\(prev.cardCount) → \(newCount)); " +
                  "threshold is \(Int(options.shrinkThreshold * 100))%"
        if options.allowShrink { return msg }
        throw PipelineError.countAnomaly(msg)
    }
}
