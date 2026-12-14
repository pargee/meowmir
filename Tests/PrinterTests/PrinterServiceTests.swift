import XCTest
@testable import Printer
@testable import Rendering

/// §15 Phase 5 — the whole print flow over the BLE mock: byte-stream order/contents, pre-print connectivity
/// + auto-reconnect, partial-print, flow control, and status surfacing. No hardware.
final class PrinterServiceTests: XCTestCase {

    func testFullFlowMatchesSequenceStream() async throws {
        let mock = MockTransport(connected: true)
        mock.maxWriteLength = 20   // forces MTU chunking; the mock concatenates
        let service = PrinterService(transport: mock)
        let bitmap = testBitmap()

        let result = try await service.print(bitmap)

        let expected = Data(PrintSequence.build(bitmap).flattened)
        XCTAssertEqual(mock.written, expected, "captured stream must equal the built sequence, in order")
        XCTAssertEqual(result.rowsPrinted, bitmap.height)
    }

    func testPrePrintAutoReconnect() async throws {
        let mock = MockTransport(connected: false)
        mock.connectSucceeds = true
        let service = PrinterService(transport: mock)
        let result = try await service.print(testBitmap())
        XCTAssertEqual(result.rowsPrinted, testBitmap().height)
        XCTAssertTrue(mock.isConnected)
    }

    func testConnectFailureThrows() async {
        let mock = MockTransport(connected: false)
        mock.connectError = PrinterError.connectFailed
        let service = PrinterService(transport: mock)
        do {
            _ = try await service.print(testBitmap())
            XCTFail("expected connectFailed")
        } catch {
            XCTAssertEqual(error as? PrinterError, .connectFailed)
        }
    }

    func testPartialPrintOnMidJobDrop() async {
        let mock = MockTransport(connected: true)
        mock.dropAfterBytes = 100   // drop partway through
        let service = PrinterService(transport: mock)
        do {
            _ = try await service.print(testBitmap())
            XCTFail("expected partialPrint")
        } catch {
            guard case .partialPrint = (error as? PrinterError) else {
                return XCTFail("expected partialPrint, got \(error)")
            }
        }
    }

    func testStatusWarningsSurfaced() async throws {
        let mock = MockTransport(connected: true)
        let service = PrinterService(transport: mock)
        // Simulate an out-of-paper device-state notification before finishing.
        await service.handleNotification(Commander.packet(.getDeviceState, [0x01]))
        let result = try await service.print(testBitmap())
        XCTAssertTrue(result.warnings.contains(.outOfPaper))
    }

    func testFlowControlPauseThenResumeCompletes() async throws {
        let mock = MockTransport(connected: true)
        let service = PrinterService(transport: mock)
        await service.handleNotification(Commander.pausePacket)   // gate closed before rows

        async let printed = service.print(testBitmap())
        await service.handleNotification(Commander.resumePacket)  // reopen
        let result = try await printed
        XCTAssertEqual(result.rowsPrinted, testBitmap().height)
    }

    func testManualReconnect() async throws {
        let mock = MockTransport(connected: false)
        mock.connectSucceeds = true
        let service = PrinterService(transport: mock)
        try await service.reconnect()
        XCTAssertTrue(mock.isConnected)
    }
}
