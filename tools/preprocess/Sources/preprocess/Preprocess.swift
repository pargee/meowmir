import Foundation
import PreprocessCore

// Meowmir preprocessor CLI (DESIGN.md Phase 1): Scryfall oracle_cards → slim cards.sqlite + manifest.json.

func usage() -> String {
    """
    meowmir preprocess — build the slim card DB from Scryfall oracle_cards.

    USAGE:
      preprocess [--input <oracle_cards.json>] [--out <dir>] [options]

    OPTIONS:
      --input <path>          Use a local oracle_cards JSON (skip download).
      --out <dir>             Output directory (default: ./dist).
      --db-name <file>        DB filename (default: cards.sqlite).
      --version <int>         Manifest content version (default: 1).
      --date <iso8601>        Build date for the manifest (default: now).
      --prev-manifest <path>  Prior manifest.json to compare card counts against (anomaly guard).
      --shrink-threshold <f>  Fractional drop that triggers the alert (default: 0.10).
      --allow-shrink          Warn instead of failing on a sharp count drop.
      -h, --help              Show this help.

    Card data, the bulk JSON, and generated DBs are never committed (see .gitignore).
    """
}

struct Args {
    var input: String?
    var out = "./dist"
    var dbName = "cards.sqlite"
    var version = 1
    var date: String?
    var prevManifest: String?
    var shrinkThreshold = 0.10
    var allowShrink = false
    var help = false
}

func parseArgs(_ argv: [String]) -> Args {
    var a = Args()
    var i = 0
    func next() -> String? { i += 1; return i < argv.count ? argv[i] : nil }
    while i < argv.count {
        switch argv[i] {
        case "--input": a.input = next()
        case "--out": a.out = next() ?? a.out
        case "--db-name": a.dbName = next() ?? a.dbName
        case "--version": a.version = next().flatMap(Int.init) ?? a.version
        case "--date": a.date = next()
        case "--prev-manifest": a.prevManifest = next()
        case "--shrink-threshold": a.shrinkThreshold = next().flatMap(Double.init) ?? a.shrinkThreshold
        case "--allow-shrink": a.allowShrink = true
        case "-h", "--help": a.help = true
        default: FileHandle.standardError.write(Data("warning: ignoring unknown argument \(argv[i])\n".utf8))
        }
        i += 1
    }
    return a
}

func isoNow() -> String {
    let f = ISO8601DateFormatter()
    return f.string(from: Date())
}

@main
struct Preprocess {
    static func main() async {
        let argv = Array(CommandLine.arguments.dropFirst())
        let args = parseArgs(argv)
        if args.help {
            print(usage())
            return
        }

        do {
            // 1. Obtain bulk JSON — local file or download.
            let bulkJSON: Data
            var sourceUpdatedAt: String? = nil
            if let input = args.input {
                FileHandle.standardError.write(Data("reading bulk JSON from \(input)\n".utf8))
                bulkJSON = try Data(contentsOf: URL(fileURLWithPath: input))
            } else {
                FileHandle.standardError.write(Data("downloading oracle_cards from Scryfall…\n".utf8))
                let bulk = try await Downloader().fetchOracleCards()
                bulkJSON = bulk.data
                sourceUpdatedAt = bulk.updatedAt
            }

            // 2. Run the pipeline.
            let opts = Pipeline.Options(
                outputDir: args.out,
                dbFilename: args.dbName,
                version: args.version,
                date: args.date ?? isoNow(),
                sourceUpdatedAt: sourceUpdatedAt,
                prevManifestPath: args.prevManifest,
                shrinkThreshold: args.shrinkThreshold,
                allowShrink: args.allowShrink
            )
            let report = try Pipeline(options: opts).run(bulkJSON: bulkJSON)

            // 3. Report.
            let d = report.diagnostics
            var lines: [String] = []
            lines.append("✅ wrote \(report.dbPath) (\(report.manifest.dbBytes.formattedBytes))")
            lines.append("   manifest: \(report.manifestPath)  sha256=\(report.manifest.sha256.prefix(12))…")
            lines.append("   cards: \(d.emitted) emitted / \(d.inputCount) input  "
                         + "(\(d.rngIneligible) rng-ineligible, \(d.skippedMissingOracleID) skipped)")
            if !d.unknownLayouts.isEmpty {
                let layouts = d.unknownLayouts.sorted { $0.key < $1.key }
                    .map { "\($0.key)×\($0.value)" }.joined(separator: ", ")
                lines.append("   ⚠️ unknown layouts (kept, treated as normal): \(layouts)")
            }
            if let anomaly = report.anomaly {
                lines.append("   \(anomaly)")
            }
            print(lines.joined(separator: "\n"))
        } catch {
            FileHandle.standardError.write(Data("error: \(error)\n".utf8))
            exit(1)
        }
    }
}

private extension Int {
    var formattedBytes: String {
        let mb = Double(self) / 1_000_000
        return mb >= 1 ? String(format: "%.1f MB", mb) : "\(self) bytes"
    }
}
