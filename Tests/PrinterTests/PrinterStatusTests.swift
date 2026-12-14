import XCTest
@testable import Printer

/// §15 Phase 5 — device-state parsing (out-of-paper / low-battery) and notification classification
/// (flow control + status).
final class PrinterStatusTests: XCTestCase {

    func testDeviceStateFlags() {
        XCTAssertEqual(DeviceState.parse(payload: [0x00]).warnings, [])
        XCTAssertTrue(DeviceState.parse(payload: [0x01]).outOfPaper)
        XCTAssertTrue(DeviceState.parse(payload: [0x02]).lowBattery)
        XCTAssertTrue(DeviceState.parse(payload: [0x04]).overheated)
        let all = DeviceState.parse(payload: [0x07])
        XCTAssertEqual(Set(all.warnings), [.outOfPaper, .lowBattery, .overheated])
    }

    func testClassifyFlowControl() {
        XCTAssertEqual(PrinterNotification.classify(Commander.pausePacket), .pause)
        XCTAssertEqual(PrinterNotification.classify(Commander.resumePacket), .resume)
    }

    func testClassifyDeviceState() {
        let packet = Commander.packet(.getDeviceState, [0x01])   // out-of-paper
        guard case .deviceState(let state) = PrinterNotification.classify(packet) else {
            return XCTFail("expected deviceState")
        }
        XCTAssertTrue(state.outOfPaper)
    }

    func testClassifyUnknown() {
        if case .unknown = PrinterNotification.classify([0xDE, 0xAD]) {} else { XCTFail("expected unknown") }
    }
}
