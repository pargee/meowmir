#if canImport(CoreGraphics)
import XCTest
import CoreGraphics
@testable import CardDB
@testable import Rendering

/// §15 Phase 4 — the renderer produces a width-parameterized 1-bit raster; art dithered + text thresholded;
/// DFC fold. CoreText rasterization isn't pixel-golden (font-dependent); these assert dimensions and the
/// mixed-pipeline structure. Deterministic algorithms are golden-tested in `DitherTests`.
final class TokenRendererTests: XCTestCase {

    private let measurer = MonospaceMeasurer()
    private let mx06 = PrinterModel.mx06

    private func bearContent(hasArt: Bool = true) -> TokenContent {
        TokenContent.build(card: TestCards.card(
            name: "Grizzly Bears", manaCost: "{1}{G}", typeLine: "Creature — Bear",
            oracleText: "Vanilla.", power: "2", toughness: "2", hasArt: hasArt), faces: [])
    }

    func testRasterMatchesLayoutDimensions() {
        let options = RenderOptions.default
        let result = TokenLayout.layout(bearContent(), options: options, printer: mx06, measurer: measurer)
        let bmp = TokenRenderer(options: options).render(result, art: TestArt.gradient())
        XCTAssertEqual(bmp.width, result.width)
        XCTAssertEqual(bmp.height, result.height)
        XCTAssertEqual(bmp.width, 384)
    }

    func testArtRegionIsDitheredAndTextHasInk() {
        let options = RenderOptions.default
        let result = TokenLayout.layout(bearContent(), options: options, printer: mx06, measurer: measurer)
        let bmp = TokenRenderer(options: options).render(result, art: TestArt.gradient())

        // The art band shows a dither pattern (both ink and white present).
        let art = result.regions.first { $0.kind == .art }!
        let artCrop = bmp.crop(x: art.rect.x, y: art.rect.y, width: art.rect.w, height: art.rect.h)
        XCTAssertGreaterThan(artCrop.blackCount, 0)
        XCTAssertLessThan(artCrop.blackCount, art.rect.w * art.rect.h)

        // The name region has ink (text was drawn).
        let name = result.regions.first { $0.kind == .name }!
        let nameCrop = bmp.crop(x: name.rect.x, y: name.rect.y, width: name.rect.w, height: name.rect.h)
        XCTAssertGreaterThan(nameCrop.blackCount, 0)
    }

    func testWidthParameterizedRaster() {
        let wide = PrinterModel(name: "wide", widthPixels: 576, dpi: 203)
        let result = TokenLayout.layout(bearContent(hasArt: false), options: .default, printer: wide, measurer: measurer)
        let bmp = TokenRenderer().render(result)
        XCTAssertEqual(bmp.width, 576)
    }

    func testTextOnlyRendersWithoutArt() {
        let options = RenderOptions(artEnabled: false)
        let result = TokenLayout.layout(bearContent(hasArt: true), options: options, printer: mx06, measurer: measurer)
        XCTAssertFalse(result.regions.contains { $0.kind == .art })
        let bmp = TokenRenderer(options: options).render(result, art: nil)
        XCTAssertGreaterThan(bmp.blackCount, 0)   // still has text ink
    }

    func testFoldRendersFullHeight() {
        let werewolf = TokenContent(faces: [
            TokenFace(name: "Front", manaCost: "{R}", typeLine: "Creature", oracleText: "A", powerToughness: "1/1", loyalty: nil, hasArt: false),
            TokenFace(name: "Back", manaCost: "", typeLine: "Creature", oracleText: "B", powerToughness: "3/2", loyalty: nil, hasArt: false),
        ], foldBothSides: true)
        let options = RenderOptions(foldDFC: true)
        let result = TokenLayout.layout(werewolf, options: options, printer: mx06, measurer: measurer)
        let bmp = TokenRenderer(options: options).render(result)
        XCTAssertEqual(bmp.height, result.height)
        XCTAssertGreaterThan(bmp.blackCount, 0)
    }
}
#endif
