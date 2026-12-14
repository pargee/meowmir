import Foundation

/// The BLE link the print flow drives (DESIGN.md §7). Abstracted so the whole flow runs in tests via a
/// capturing mock — no hardware. The real implementation is `CoreBluetoothTransport`.
/// A nearby BLE peripheral surfaced during a scan, for the manual device picker.
public struct DiscoveredDevice: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let name: String
    public init(id: UUID, name: String) { self.id = id; self.name = name }
}

public protocol PrinterTransport: AnyObject, Sendable {
    var isConnected: Bool { get }
    /// Scan → match name prefix → connect → discover ae01/ae02. Throws on failure.
    func connect() async throws
    func disconnect()
    /// Write to the control characteristic ae01 (write-without-response). The caller chunks to MTU.
    func write(_ data: Data) async throws
    /// Write to the data characteristic ae03 — only MXW01-family printers have one. Default: same as `write`.
    func writeData(_ data: Data) async throws
    /// Maximum write payload (≈180 for this family).
    var maxWriteLength: Int { get }
    /// Called for every `ae02` notification (flow control + status).
    var onNotification: (@Sendable ([UInt8]) -> Void)? { get set }

    /// Start a discovery scan, reporting each named peripheral seen (for the manual picker). Rebadged
    /// "cat printers" advertise all sorts of names, so the picker doesn't rely on a name allow-list.
    func startScan(onDiscover: @escaping @Sendable (DiscoveredDevice) -> Void)
    func stopScan()
    /// Connect to a specific peripheral the user chose from the scan.
    func connect(to id: UUID) async throws
    /// The name of the currently connected peripheral (drives MX06-vs-MXW01 driver selection).
    var connectedDeviceName: String? { get }
}

public extension PrinterTransport {
    // Defaults so non-BLE transports (e.g. the test mock) need no changes.
    func startScan(onDiscover: @escaping @Sendable (DiscoveredDevice) -> Void) {}
    func stopScan() {}
    func connect(to id: UUID) async throws { try await connect() }
    func writeData(_ data: Data) async throws { try await write(data) }
    var connectedDeviceName: String? { nil }
}

public enum PrinterError: Error, Equatable, Sendable {
    case notConnected
    case connectFailed
    case partialPrint(rowsSent: Int)
}

public struct PrintResult: Equatable, Sendable {
    public var rowsPrinted: Int
    public var finalState: DeviceState?
    public var warnings: [PrinterWarning]
}
