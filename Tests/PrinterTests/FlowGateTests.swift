import XCTest
@testable import Printer

/// §15 Phase 5 — the ae02 flow-control gate suspends on pause and resumes on resume.
final class FlowGateTests: XCTestCase {

    func testOpenByDefault() async {
        let gate = FlowGate()
        await gate.waitUntilOpen()   // returns immediately
        let open = await gate.isOpen
        XCTAssertTrue(open)
    }

    func testPauseSuspendsUntilResume() async {
        let gate = FlowGate()
        await gate.pause()

        let waiter = Task { () -> Bool in
            await gate.waitUntilOpen()
            return true
        }
        // Resume unblocks the suspended waiter.
        await gate.resume()
        let resumed = await waiter.value
        XCTAssertTrue(resumed)
        let open = await gate.isOpen
        XCTAssertTrue(open)
    }
}
