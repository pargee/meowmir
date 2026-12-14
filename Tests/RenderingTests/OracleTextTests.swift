import XCTest
@testable import Rendering

/// §15 Phase 4 — oracle text is templated (ability line breaks preserved), reminder text optionally
/// stripped, flavor text absent.
final class OracleTextTests: XCTestCase {

    func testKeepsAbilityLineBreaks() {
        let text = "Flying\nWhen this creature dies, draw a card."
        XCTAssertEqual(OracleText.template(text, stripReminder: false),
                       ["Flying", "When this creature dies, draw a card."])
    }

    func testStripsReminderText() {
        let text = "Flying (It can't be blocked except by creatures with flying or reach.)"
        XCTAssertEqual(OracleText.template(text, stripReminder: true), ["Flying"])
        XCTAssertEqual(OracleText.template(text, stripReminder: false),
                       ["Flying (It can't be blocked except by creatures with flying or reach.)"])
    }

    func testStripsNestedAndCollapsesSpaces() {
        XCTAssertEqual(OracleText.removeReminders("Trample (some (nested) note) here"), "Trample  here")
        XCTAssertEqual(OracleText.collapseSpaces("Trample  here"), "Trample here")
    }

    func testDropsEmptyLines() {
        XCTAssertEqual(OracleText.template("(only reminder)", stripReminder: true), [])
    }

    func testLoyaltyAndChapterLinesPreserved() {
        let pw = "+1: Draw a card.\n−3: Destroy target creature.\n−7: You get an emblem."
        XCTAssertEqual(OracleText.template(pw, stripReminder: true).count, 3)
    }
}
