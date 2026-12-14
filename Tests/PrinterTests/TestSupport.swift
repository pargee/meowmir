import Foundation
import XCTest
@testable import Printer
@testable import Rendering

/// A capturing BLE mock (DESIGN.md §15 Phase 5): records the concatenated byte stream and can simulate
/// connection failure and mid-job drops — the whole print flow runs in tests with no hardware.
final class MockTransport: PrinterTransport, @unchecked Sendable {
    var isConnected: Bool
    var maxWriteLength: Int = 180
    var onNotification: (@Sendable ([UInt8]) -> Void)?

    private(set) var written = Data()
    var connectError: Error?
    var connectSucceeds = true
    var dropAfterBytes: Int?          // simulate a disconnect once this many bytes have been written

    init(connected: Bool = true) { isConnected = connected }

    func connect() async throws {
        if let connectError { throw connectError }
        isConnected = connectSucceeds
    }

    func disconnect() { isConnected = false }

    func write(_ data: Data) async throws {
        if let limit = dropAfterBytes, written.count + data.count > limit {
            isConnected = false
            throw PrinterError.notConnected
        }
        written.append(data)
    }
}

func testBitmap() -> Bitmap1 {
    var b = Bitmap1(width: 16, height: 4)
    b.set(0, 0, true); b.set(8, 1, true); b.set(15, 2, true); b.set(3, 3, true)
    return b
}

/// Committed golden helper (same pattern as RenderingTests): self-bootstraps then compares.
enum PrinterGolden {
    static func dir(_ file: StaticString = #filePath) -> URL {
        URL(fileURLWithPath: "\(file)").deletingLastPathComponent().appendingPathComponent("Goldens")
    }
    static func assertText(_ text: String, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        try? FileManager.default.createDirectory(at: dir(), withIntermediateDirectories: true)
        let url = dir().appendingPathComponent("\(name).txt")
        guard FileManager.default.fileExists(atPath: url.path) else {
            try? Data(text.utf8).write(to: url)
            return XCTFail("generated golden \(name).txt — re-run to compare", file: file, line: line)
        }
        let golden = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        XCTAssertEqual(text, golden, "golden mismatch: \(name)", file: file, line: line)
    }
}
