#if canImport(CoreGraphics) && canImport(CoreText)
import Foundation
import CoreGraphics
import CoreText

/// Rasterizes a ``TokenLayoutResult`` to a 1-bit ``Bitmap1`` (DESIGN.md §8): text/line-art regions are
/// drawn then **thresholded**; the art region is scaled then **dithered**; fold-mode back faces are rotated
/// 180°. Width-parameterized via the `PrinterModel` baked into the layout.
public struct TokenRenderer {

    public var options: RenderOptions
    public init(options: RenderOptions = .default) { self.options = options }

    /// Render a laid-out token. `art` is the (already-fetched) card art for the dithered region, or nil.
    public func render(_ result: TokenLayoutResult, art: CGImage? = nil) -> Bitmap1 {
        render(result, faceArt: art.map { [0: $0] } ?? [:])
    }

    /// Render a laid-out token with per-face art (keyed by `LaidOutRegion.faceIndex`) — a folded double-faced
    /// card draws each face's own art instead of reusing the front's.
    public func render(_ result: TokenLayoutResult, faceArt: [Int: CGImage]) -> Bitmap1 {
        var bmp = Bitmap1(width: result.width, height: result.height)

        for region in result.regions where !region.rotated {
            renderRegion(region, art: faceArt[region.faceIndex], into: &bmp)
        }

        // Fold-mode back face: render the rotated band into its own bitmap, rotate 180°, blit.
        let rotated = result.regions.filter { $0.rotated }
        if !rotated.isEmpty {
            let minY = rotated.map { $0.rect.y }.min() ?? 0
            let maxY = rotated.map { $0.rect.y + $0.rect.h }.max() ?? 0
            var band = Bitmap1(width: result.width, height: max(0, maxY - minY))
            for region in rotated {
                var local = region
                local.rect.y -= minY
                local.rotated = false
                renderRegion(local, art: faceArt[region.faceIndex], into: &band)
            }
            bmp.draw(band.rotated180(), at: 0, minY)
        }
        return bmp
    }

    private func renderRegion(_ region: LaidOutRegion, art: CGImage?, into bmp: inout Bitmap1) {
        switch region.kind {
        case .art:
            guard let art else { return }
            let gray = scaleToGrayscale(art, width: region.rect.w, height: region.rect.h)
            bmp.draw(Dither.atkinson(gray), at: region.rect.x, region.rect.y)   // art is dithered
        case .foldLine:
            drawDashedLine(in: region.rect, into: &bmp)
        case .powerToughness:
            let gray = rasterizeText(region)
            bmp.draw(Dither.threshold(gray, level: 168), at: region.rect.x, region.rect.y)
            drawPowerToughnessBox(region, into: &bmp)                            // a card-like stat badge
        default:
            let gray = rasterizeText(region)                                    // text is thresholded
            // Thermal heads under-burn thin strokes; a higher threshold keeps small text solid/legible.
            bmp.draw(Dither.threshold(gray, level: 168), at: region.rect.x, region.rect.y)
        }
    }

    /// Horizontal padding inside the P/T badge; shared so the text inset and the box stay centered.
    static let ptBadgePad = 8

    /// Boxes the right-aligned P/T (or loyalty) so it reads as a key stat, like a card's bottom-right badge.
    private func drawPowerToughnessBox(_ region: LaidOutRegion, into bmp: inout Bitmap1) {
        guard let line = region.lines.first else { return }
        let textW = lineWidthPixels(line, mode: options.manaMode, size: region.textSize)
        let padX = Self.ptBadgePad, padY = 3, thickness = 2
        let boxW = textW + padX * 2
        let boxH = region.rect.h + padY * 2
        let x0 = region.rect.x + region.rect.w - boxW       // hug the right edge (text is right-aligned)
        let y0 = region.rect.y - padY
        for dy in 0..<boxH {
            for t in 0..<thickness {
                bmp.set(x0 + t, y0 + dy, true)              // left edge
                bmp.set(x0 + boxW - 1 - t, y0 + dy, true)   // right edge
            }
        }
        for dx in 0..<boxW {
            for t in 0..<thickness {
                bmp.set(x0 + dx, y0 + t, true)              // top edge
                bmp.set(x0 + dx, y0 + boxH - 1 - t, true)   // bottom edge
            }
        }
    }

    // MARK: - Text

    private func rasterizeText(_ region: LaidOutRegion) -> Grayscale {
        let m = GridMetrics.of(region.textSize)
        let w = region.rect.w, h = region.rect.h
        guard w > 0, h > 0 else { return Grayscale(width: max(0, w), height: max(0, h)) }
        let ctx = grayContext(width: w, height: h)
        // Bold monospace — heavier strokes survive the 1-bit threshold far better than regular weight, which
        // prints thin/broken on a thermal head. Same advance widths, so the monospace grid still holds.
        let font = CTFontCreateWithName("Menlo-Bold" as CFString, CGFloat(m.line) * 0.72, nil)

        for (i, line) in region.lines.enumerated() {
            let baselineFromTop = i * m.line + Int(CGFloat(m.line) * 0.75)
            let y = h - baselineFromTop          // CG origin is bottom-left
            let lineWidth = lineWidthPixels(line, mode: options.manaMode, size: region.textSize)
            // P/T sits in a badge box; inset it from the right wall so it's centered in that box.
            let rightInset = region.kind == .powerToughness ? Self.ptBadgePad : 0
            let startX = region.align == .right ? max(0, w - lineWidth - rightInset) : 0
            drawLine(line, font: font, size: region.textSize, x: startX, baselineY: y, into: ctx)
        }
        return readGrayscale(ctx, width: w, height: h)
    }

    private func drawLine(_ runs: [TextRun], font: CTFont, size: TextSize, x: Int, baselineY: Int,
                          into ctx: CGContext) {
        let m = GridMetrics.of(size)
        var cursor = x
        for run in runs {
            switch run {
            case .text(let s):
                drawString(s, font: font, x: cursor, baselineY: baselineY, into: ctx)
                cursor += s.count * m.char
            case .symbol(let sym):
                if options.manaMode == .text {
                    let s = sym.shorthand
                    drawString(s, font: font, x: cursor, baselineY: baselineY, into: ctx)
                    cursor += s.count * m.char
                } else {
                    drawPip(sym, size: size, x: cursor, baselineY: baselineY, into: ctx)
                    cursor += sym.pipWidth(size)
                }
            }
        }
    }

    private func drawString(_ s: String, font: CTFont, x: Int, baselineY: Int, into ctx: CGContext) {
        guard !s.isEmpty else { return }
        ctx.textPosition = CGPoint(x: CGFloat(x), y: CGFloat(baselineY))
        CTLineDraw(makeLine(s, font: font, gray: 0), ctx)
    }

    /// Build a CTLine using CoreText attribute keys (no UIKit/AppKit dependency).
    private func makeLine(_ s: String, font: CTFont, gray: CGFloat) -> CTLine {
        let attrs: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: CGColor(gray: gray, alpha: 1),
        ]
        let astr = CFAttributedStringCreate(kCFAllocatorDefault, s as CFString, attrs as CFDictionary)!
        return CTLineCreateWithAttributedString(astr)
    }

    /// A mana/ability pip: the symbol label in **black** inside a stroked outline. (White-knocked-out text on
    /// a filled disc vanishes below the 1-bit threshold at small sizes; black ink on white thresholds cleanly,
    /// and reads like a card's "number in a circle".) Single symbols get a circle; hybrids ({G/W}, {2/U},
    /// {U/P}) get a wider **pill** so the full "G/W" fits instead of being clipped at the slash. (The OFL
    /// "Mana" font remains a later asset swap — ADR-0011.) Solid line-art → never dithered.
    private func drawPip(_ token: ManaToken, size: TextSize, x: Int, baselineY: Int, into ctx: CGContext) {
        let m = GridMetrics.of(size)
        let d = CGFloat(m.symbol) - 2
        let w = CGFloat(token.pipWidth(size)) - 2
        // Center the pip in the line cell so it can't extend past its region and get clipped by the art below.
        let originY = CGFloat(baselineY) - CGFloat(m.line) * 0.25 + (CGFloat(m.line) - d) / 2
        let rect = CGRect(x: CGFloat(x) + 1, y: originY, width: w, height: d).insetBy(dx: 1, dy: 1)
        ctx.setStrokeColor(CGColor(gray: 0, alpha: 1))
        ctx.setLineWidth(2)

        if case .hybrid = token {
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2,
                               transform: nil))
            ctx.strokePath()
            let font = CTFontCreateWithName("Menlo-Bold" as CFString, d * 0.56, nil)
            drawLabel(token.shorthand, font: font, in: rect, into: ctx)        // full "G/W" / "2/U" / "U/P"
        } else {
            ctx.strokeEllipse(in: rect)
            let font = CTFontCreateWithName("Menlo-Bold" as CFString, d * 0.62, nil)
            drawLabel(String(token.glyphLabel.prefix(2)), font: font, in: rect, into: ctx)
        }
    }

    /// Draw `s` in black, centered in `rect` by its inked image bounds. `CTLineGetImageBounds` is measured
    /// relative to the context's text position, so zero it first — otherwise the previous draw's position
    /// leaks into the bounds and throws the centering off.
    private func drawLabel(_ s: String, font: CTFont, in rect: CGRect, into ctx: CGContext) {
        let line = makeLine(s, font: font, gray: 0)
        ctx.textPosition = .zero
        let b = CTLineGetImageBounds(line, ctx)
        ctx.textPosition = CGPoint(x: rect.midX - (b.minX + b.width / 2),
                                   y: rect.midY - (b.minY + b.height / 2))
        CTLineDraw(line, ctx)
    }

    private func lineWidthPixels(_ runs: [TextRun], mode: ManaMode, size: TextSize) -> Int {
        let m = GridMetrics.of(size)
        return runs.reduce(0) {
            switch $1 {
            case .text(let t): return $0 + t.count * m.char
            case .symbol(let sym): return $0 + (mode == .text ? sym.shorthand.count * m.char : sym.pipWidth(size))
            }
        }
    }

    // MARK: - Art & lines

    private func drawDashedLine(in rect: Rect, into bmp: inout Bitmap1) {
        let y = rect.y + rect.h / 2
        var x = rect.x
        while x < rect.x + rect.w {
            for dx in 0..<4 where x + dx < rect.x + rect.w { bmp.set(x + dx, y, true) }
            x += 8   // 4 on, 4 off
        }
    }

    private func scaleToGrayscale(_ image: CGImage, width: Int, height: Int) -> Grayscale {
        guard width > 0, height > 0 else { return Grayscale(width: max(0, width), height: max(0, height)) }
        let ctx = grayContext(width: width, height: height)
        ctx.interpolationQuality = .high
        // Preserve the art's aspect ratio: fill the full width and center vertically (cropping top/bottom)
        // instead of stretching it into the region — stretching is what made the printed art look squished.
        let iw = CGFloat(image.width), ih = CGFloat(image.height)
        let scale = (iw > 0 && ih > 0) ? CGFloat(width) / iw : 1
        let drawH = ih * scale
        let offsetY = (CGFloat(height) - drawH) / 2
        ctx.draw(image, in: CGRect(x: 0, y: offsetY, width: CGFloat(width), height: drawH))
        return readGrayscale(ctx, width: width, height: height)
    }

    // MARK: - CG helpers

    private func grayContext(width: Int, height: Int) -> CGContext {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                            bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))   // white background
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx
    }

    private func readGrayscale(_ ctx: CGContext, width: Int, height: Int) -> Grayscale {
        guard let data = ctx.data else { return Grayscale(width: width, height: height) }
        let ptr = data.bindMemory(to: UInt8.self, capacity: width * height)
        var pixels = [UInt8](repeating: 255, count: width * height)
        // CG rows are top-down here (no flip applied), bytesPerRow == width.
        for i in 0..<(width * height) { pixels[i] = ptr[i] }
        return Grayscale(width: width, height: height, pixels: pixels)
    }
}
#endif
