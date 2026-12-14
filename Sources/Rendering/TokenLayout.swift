import Foundation

public struct Rect: Equatable, Sendable {
    public var x, y, w, h: Int
    public init(x: Int, y: Int, w: Int, h: Int) { self.x = x; self.y = y; self.w = w; self.h = h }
}

/// The stacked regions of a token (DESIGN.md §8).
public enum RegionKind: Sendable, Equatable {
    case name, cost, art, typeLine, oracle, powerToughness, foldLine
}

/// How a region converts to 1-bit: text/line-art is **threshold** (crisp); art is **dithered**.
public enum RegionMode: Sendable, Equatable { case threshold, dither }

public enum RegionAlign: Sendable, Equatable { case left, right }

public struct LaidOutRegion: Sendable, Equatable {
    public var kind: RegionKind
    public var rect: Rect
    public var mode: RegionMode
    public var lines: [[TextRun]]    // wrapped text lines (empty for art / fold line)
    public var rotated: Bool         // a fold-mode back face
    public var textSize: TextSize
    public var align: RegionAlign
    public var faceIndex: Int = 0     // which face this region belongs to (0 front, 1 back) — selects its art
}

public struct TokenLayoutResult: Sendable, Equatable {
    public var width: Int
    public var height: Int
    public var regions: [LaidOutRegion]

    public func regions(_ kind: RegionKind) -> [LaidOutRegion] { regions.filter { $0.kind == kind } }
}

/// Measures and stacks token regions top→bottom into a flexible-length column (DESIGN.md §8). Geometry is
/// deterministic given a ``TextMeasurer`` → golden-testable.
public enum TokenLayout {

    static let margin = 6
    static let gap = 4
    static let foldLineHeight = 16
    static let truncationMarker = "… (full text in app)"

    public static func layout(
        _ content: TokenContent, options: RenderOptions, printer: PrinterModel,
        measurer: TextMeasurer, maxHeight: Int? = nil
    ) -> TokenLayoutResult {
        let width = printer.widthPixels
        let inner = width - 2 * margin
        var regions: [LaidOutRegion] = []
        var y = margin

        if content.foldBothSides, content.faces.count >= 2 {
            let (aRegions, aEnd) = faceRegions(content.faces[0], options: options, measurer: measurer,
                                               inner: inner, originY: y, oracleSize: options.textSize,
                                               oracleMaxLines: nil, rotated: false)
            regions += aRegions
            y = aEnd + gap * 3                 // breathing room above the fold divider
            // Fold line (dashed in fold mode, plain divider otherwise).
            regions.append(LaidOutRegion(kind: .foldLine, rect: Rect(x: margin, y: y, w: inner, h: foldLineHeight),
                                         mode: .threshold, lines: [], rotated: false, textSize: options.textSize,
                                         align: .left))
            y += foldLineHeight + gap * 3       // …and below it
            let (bRegions, bEnd) = faceRegions(content.faces[1], options: options, measurer: measurer,
                                               inner: inner, originY: y, oracleSize: options.textSize,
                                               oracleMaxLines: nil, rotated: options.foldDFC, faceIndex: 1)
            regions += bRegions
            y = bEnd + margin
        } else {
            let face = content.faces[0]
            let (size, maxLines) = planOracle(face, options: options, measurer: measurer,
                                              inner: inner, maxHeight: maxHeight)
            let (faceRegs, end) = faceRegions(face, options: options, measurer: measurer, inner: inner,
                                              originY: y, oracleSize: size, oracleMaxLines: maxLines,
                                              rotated: false)
            regions += faceRegs
            y = end + margin
        }

        var total = y
        if options.lengthMode == .cardHeight {
            total = max(total, printer.cardHeightPixels)
        }
        return TokenLayoutResult(width: width, height: total, regions: regions)
    }

    // MARK: - Single face

    private static func faceRegions(
        _ face: TokenFace, options: RenderOptions, measurer: TextMeasurer, inner: Int, originY: Int,
        oracleSize: TextSize, oracleMaxLines: Int?, rotated: Bool, faceIndex: Int = 0
    ) -> ([LaidOutRegion], Int) {
        var regions: [LaidOutRegion] = []
        var y = originY
        let mode = options.manaMode
        // Name / mana cost / P/T print large for legibility (P/T was unreadably small at the body size).
        let nameSize = TextSize.large

        func addText(_ kind: RegionKind, _ lines: [[TextRun]], size: TextSize, align: RegionAlign = .left) {
            guard !lines.isEmpty else { return }
            let h = lines.count * measurer.lineHeight(size)
            regions.append(LaidOutRegion(kind: kind, rect: Rect(x: margin, y: y, w: inner, h: h),
                                         mode: .threshold, lines: lines, rotated: rotated, textSize: size,
                                         align: align, faceIndex: faceIndex))
            y += h + gap
        }

        // 1. Name (wraps to a second line rather than truncating).
        addText(.name, measurer.wrap([.text(face.name)], maxWidth: inner, mode: mode, size: nameSize),
                size: nameSize)

        // 2. Mana cost on its own line, right-aligned (reads like a card's top-right cost).
        if !face.manaCost.isEmpty {
            addText(.cost, [TextRun.parse(face.manaCost)], size: nameSize, align: .right)
        }

        // 3. Art (dithered) — only if enabled and available.
        if options.artEnabled, face.hasArt {
            // Taller so the aspect-preserved art (≈1.37:1 at 384px wide ⇒ ~280px tall) isn't heavily cropped.
            let artH = options.lengthMode == .condensed ? 240 : 280
            regions.append(LaidOutRegion(kind: .art, rect: Rect(x: margin, y: y, w: inner, h: artH),
                                         mode: .dither, lines: [], rotated: rotated, textSize: oracleSize,
                                         align: .left, faceIndex: faceIndex))
            y += artH + gap
        }

        // 4. Type line.
        if !face.typeLine.isEmpty {
            addText(.typeLine, measurer.wrap([.text(face.typeLine)], maxWidth: inner, mode: mode, size: oracleSize),
                    size: oracleSize)
            y += gap                          // extra space between the type line and the rules text
        }

        // 5. Oracle text (templated, threshold, shrink/truncate handled by the caller's plan).
        var oracle = oracleLines(face, options: options, measurer: measurer, inner: inner, size: oracleSize)
        if let maxLines = oracleMaxLines, oracle.count > maxLines {
            oracle = Array(oracle.prefix(max(0, maxLines - 1)))
            oracle.append([.text(truncationMarker)])
        }
        addText(.oracle, oracle, size: oracleSize)

        // 6. P/T or loyalty — right-aligned stat badge, set off from the body text.
        if face.loyalty != nil || face.powerToughness != nil { y += gap * 2 }
        if let loyalty = face.loyalty {
            addText(.powerToughness, [[.text(loyalty)]], size: nameSize, align: .right)
        } else if let pt = face.powerToughness {
            addText(.powerToughness, [[.text(pt)]], size: nameSize, align: .right)
        }

        return (regions, y - gap)   // trim the trailing gap
    }

    private static func oracleLines(
        _ face: TokenFace, options: RenderOptions, measurer: TextMeasurer, inner: Int, size: TextSize
    ) -> [[TextRun]] {
        OracleText.template(face.oracleText, stripReminder: options.stripReminderText)
            .flatMap { measurer.wrap(TextRun.parse($0), maxWidth: inner, mode: options.manaMode, size: size) }
    }

    /// Choose the oracle text size (shrink toward a floor) and a truncation line cap when a max height is set.
    private static func planOracle(
        _ face: TokenFace, options: RenderOptions, measurer: TextMeasurer, inner: Int, maxHeight: Int?
    ) -> (TextSize, Int?) {
        guard let maxHeight else { return (options.textSize, nil) }
        let other = nonOracleHeight(face, options: options, measurer: measurer, inner: inner)
        let budget = maxHeight - other
        for size in sizesDown(from: options.textSize) {
            let lines = oracleLines(face, options: options, measurer: measurer, inner: inner, size: size)
            if lines.count * measurer.lineHeight(size) <= budget { return (size, nil) }
        }
        let floor = TextSize.small
        let maxLines = max(1, budget / measurer.lineHeight(floor))
        return (floor, maxLines)
    }

    private static func sizesDown(from size: TextSize) -> [TextSize] {
        switch size {
        case .large: return [.large, .medium, .small]
        case .medium: return [.medium, .small]
        case .small: return [.small]
        }
    }

    /// Height of everything except the oracle region (used to budget the oracle).
    private static func nonOracleHeight(
        _ face: TokenFace, options: RenderOptions, measurer: TextMeasurer, inner: Int
    ) -> Int {
        let nameSize = options.textSize
        var h = 0
        let nameLines = measurer.wrap([.text(face.name)], maxWidth: inner, mode: options.manaMode, size: nameSize)
        h += nameLines.count * measurer.lineHeight(nameSize) + gap
        if !face.manaCost.isEmpty { h += measurer.lineHeight(nameSize) + gap }
        if options.artEnabled, face.hasArt { h += (options.lengthMode == .condensed ? 240 : 280) + gap }
        if !face.typeLine.isEmpty {
            let t = measurer.wrap([.text(face.typeLine)], maxWidth: inner, mode: options.manaMode, size: options.textSize)
            h += t.count * measurer.lineHeight(options.textSize) + gap
        }
        if face.loyalty != nil || face.powerToughness != nil { h += measurer.lineHeight(nameSize) + gap }
        return h + 2 * margin
    }
}
