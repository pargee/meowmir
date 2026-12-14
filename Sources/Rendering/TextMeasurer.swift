import Foundation

/// Abstracts text measurement so the **layout geometry is deterministic and testable** independent of font
/// rasterization (DESIGN.md §15 Phase 4 golden tests). Production uses a CoreText-backed measurer; tests use
/// the fixed-advance ``MonospaceMeasurer`` so golden geometry is machine-independent.
public protocol TextMeasurer {
    /// Baseline-to-baseline line height for a text size.
    func lineHeight(_ size: TextSize) -> Int
    /// The square pip size used for a symbol glyph in symbol mode.
    func symbolSize(_ size: TextSize) -> Int
    /// Pixel width of a run sequence on a single line.
    func width(_ runs: [TextRun], mode: ManaMode, size: TextSize) -> Int
    /// Greedily wrap runs to `maxWidth`, returning lines (each a run list). Never splits a word/symbol.
    func wrap(_ runs: [TextRun], maxWidth: Int, mode: ManaMode, size: TextSize) -> [[TextRun]]
}

/// Deterministic fixed-advance measurer (monospace model). Used for tests and as a robust default.
public struct MonospaceMeasurer: TextMeasurer {
    public init() {}

    public func lineHeight(_ size: TextSize) -> Int { GridMetrics.of(size).line }
    public func symbolSize(_ size: TextSize) -> Int { GridMetrics.of(size).symbol }

    /// Width of one run.
    private func runWidth(_ run: TextRun, mode: ManaMode, size: TextSize) -> Int {
        let m = GridMetrics.of(size)
        switch run {
        case .text(let t): return t.count * m.char
        case .symbol(let sym):
            return mode == .symbols ? sym.pipWidth(size) : sym.shorthand.count * m.char
        }
    }

    public func width(_ runs: [TextRun], mode: ManaMode, size: TextSize) -> Int {
        runs.reduce(0) { $0 + runWidth($1, mode: mode, size: size) }
    }

    public func wrap(_ runs: [TextRun], maxWidth: Int, mode: ManaMode, size: TextSize) -> [[TextRun]] {
        // Break text runs into word/space atoms; symbols are atomic. Pack greedily.
        var atoms: [(run: TextRun, isSpace: Bool)] = []
        for run in runs {
            switch run {
            case .symbol: atoms.append((run, false))
            case .text(let t):
                var word = ""
                func flushWord() { if !word.isEmpty { atoms.append((.text(word), false)); word = "" } }
                for ch in t {
                    if ch == " " { flushWord(); atoms.append((.text(" "), true)) }
                    else { word.append(ch) }
                }
                flushWord()
            }
        }

        var lines: [[TextRun]] = []
        var current: [TextRun] = []
        var currentWidth = 0
        for atom in atoms {
            let w = runWidth(atom.run, mode: mode, size: size)
            if atom.isSpace {
                // Defer leading spaces; otherwise keep if it fits.
                if current.isEmpty { continue }
                if currentWidth + w > maxWidth { lines.append(current); current = []; currentWidth = 0; continue }
                current.append(atom.run); currentWidth += w
            } else {
                if currentWidth + w > maxWidth && !current.isEmpty {
                    // Drop a trailing space before wrapping.
                    if case .text(" ") = current.last { current.removeLast() }
                    lines.append(current); current = []; currentWidth = 0
                }
                current.append(atom.run); currentWidth += w
            }
        }
        if !current.isEmpty {
            if case .text(" ") = current.last { current.removeLast() }
            lines.append(current)
        }
        return lines.isEmpty ? [[]] : lines
    }
}
