import XCTest
@testable import CardDB
@testable import Rendering

/// §15 Phase 4 — token layout geometry: region stack, toggles (art / text size / length / strip-reminder),
/// DFC fold, overflow shrink+truncate, and the mixed-pipeline region modes. Deterministic via the
/// fixed-advance MonospaceMeasurer → committed geometry goldens.
final class TokenLayoutTests: XCTestCase {

    private let measurer = MonospaceMeasurer()
    private let mx06 = PrinterModel.mx06

    private func bear(oracle: String = "Trample\nWhen this dies, draw a card.") -> TokenContent {
        TokenContent.build(card: TestCards.card(
            name: "Grizzly Bears", manaCost: "{1}{G}", typeLine: "Creature — Bear",
            oracleText: oracle, power: "2", toughness: "2"), faces: [])
    }

    private func layout(_ content: TokenContent, _ options: RenderOptions, maxHeight: Int? = nil) -> TokenLayoutResult {
        TokenLayout.layout(content, options: options, printer: mx06, measurer: measurer, maxHeight: maxHeight)
    }

    /// Stable, machine-independent serialization of geometry for golden comparison.
    private func serialize(_ r: TokenLayoutResult) -> String {
        var s = "size \(r.width)x\(r.height)\n"
        for reg in r.regions {
            s += "\(reg.kind) \(reg.rect.x),\(reg.rect.y),\(reg.rect.w),\(reg.rect.h) "
            s += "\(reg.mode) rot=\(reg.rotated) sz=\(reg.textSize) al=\(reg.align) lines=\(reg.lines.count)\n"
        }
        return s
    }

    func testRegionStackPresent() {
        let kinds = layout(bear(), .default).regions.map(\.kind)
        XCTAssertEqual(kinds, [.name, .cost, .art, .typeLine, .oracle, .powerToughness])
    }

    func testWidthParameterized() {
        let wide = PrinterModel(name: "wide", widthPixels: 576, dpi: 203)
        let r = TokenLayout.layout(bear(), options: .default, printer: wide, measurer: measurer)
        XCTAssertEqual(r.width, 576)
        XCTAssertEqual(r.regions.first?.rect.w, 576 - 2 * 6)
    }

    func testTextSizeGrowsLength() {
        let small = layout(bear(), RenderOptions(textSize: .small)).height
        let medium = layout(bear(), RenderOptions(textSize: .medium)).height
        let large = layout(bear(), RenderOptions(textSize: .large)).height
        XCTAssertLessThan(small, medium)
        XCTAssertLessThan(medium, large)
    }

    func testArtToggle() {
        XCTAssertTrue(layout(bear(), RenderOptions(artEnabled: true)).regions.contains { $0.kind == .art })
        XCTAssertFalse(layout(bear(), RenderOptions(artEnabled: false)).regions.contains { $0.kind == .art })
    }

    func testLengthModes() {
        let condensed = layout(bear(), RenderOptions(lengthMode: .condensed))
        let cardHeight = layout(bear(), RenderOptions(lengthMode: .cardHeight))
        XCTAssertEqual(condensed.regions.first { $0.kind == .art }?.rect.h, 240)
        XCTAssertGreaterThanOrEqual(cardHeight.height, mx06.cardHeightPixels)
        XCTAssertEqual(cardHeight.regions.first { $0.kind == .art }?.rect.h, 280)
    }

    func testMixedPipelineModes() {
        let r = layout(bear(), .default)
        XCTAssertEqual(r.regions.first { $0.kind == .art }?.mode, .dither)
        for text in r.regions where text.kind != .art && text.kind != .foldLine {
            XCTAssertEqual(text.mode, .threshold, "\(text.kind) must be thresholded, never dithered")
        }
    }

    func testStripReminderShrinksOracle() {
        let withReminder = "Flying (It can't be blocked except by flyers.)\nVigilance"
        let kept = layout(bear(oracle: withReminder), RenderOptions(stripReminderText: false))
        let stripped = layout(bear(oracle: withReminder), RenderOptions(stripReminderText: true))
        let keptLines = kept.regions.first { $0.kind == .oracle }?.lines.count ?? 0
        let strippedLines = stripped.regions.first { $0.kind == .oracle }?.lines.count ?? 0
        XCTAssertLessThan(strippedLines, keptLines)
    }

    func testDFCFoldGeometry() {
        let werewolf = TokenContent(faces: [
            TokenFace(name: "Front", manaCost: "{R}", typeLine: "Creature", oracleText: "A", powerToughness: "1/1", loyalty: nil, hasArt: false),
            TokenFace(name: "Back", manaCost: "", typeLine: "Creature", oracleText: "B", powerToughness: "3/2", loyalty: nil, hasArt: false),
        ], foldBothSides: true)
        let r = layout(werewolf, RenderOptions(foldDFC: true))
        XCTAssertEqual(r.regions(.foldLine).count, 1)
        XCTAssertTrue(r.regions.contains { $0.rotated }, "back face is rotated for fold")
        XCTAssertTrue(r.regions.contains { $0.kind == .name && !$0.rotated })
    }

    func testModalDFCSingleFace() {
        let mdfc = TokenContent.build(
            card: TestCards.card(name: "Front // Back", typeLine: "Creature", layout: "modal_dfc"),
            faces: [TestCards.face(0, "Front", type: "Creature"), TestCards.face(1, "Back", type: "Land")],
            selectedFaceIndex: 0)
        let r = layout(mdfc, .default)
        XCTAssertEqual(r.regions(.foldLine).count, 0, "modal_dfc prints one face")
        XCTAssertFalse(r.regions.contains { $0.rotated })
    }

    func testOverflowShrinksThenTruncates() {
        let wordy = (1...40).map { "Ability number \($0) does a thing." }.joined(separator: "\n")
        let r = layout(bear(oracle: wordy), RenderOptions(textSize: .large), maxHeight: 300)
        let oracle = r.regions.first { $0.kind == .oracle }
        XCTAssertEqual(oracle?.textSize, .small, "shrinks to the floor first")
        let lastLine = oracle?.lines.last.map { TextRun.flattenToText($0) } ?? ""
        XCTAssertTrue(lastLine.contains("full text in app"), "then truncates with the marker")
    }

    func testGeometryGolden() {
        Golden.assertText(serialize(layout(bear(), .default)), "bear-default-geometry")
    }
}
