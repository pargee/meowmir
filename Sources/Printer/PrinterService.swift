import Foundation
import Rendering

/// Drives a print job over a ``PrinterTransport`` (DESIGN.md §7): pre-print connectivity check with
/// auto-reconnect, init → flow-control-gated rows → finalize, partial-print detection (offer reprint), and
/// device-status surfacing. An actor so notification handling and the send loop don't race.
public actor PrinterService {
    private let transport: PrinterTransport
    public private(set) var model: PrinterModel
    private let gate = FlowGate()
    private var lastState: DeviceState?
    /// MXW01 notification gates, keyed by the command byte we're awaiting (status / print-request / done).
    private var waiters: [UInt8: CheckedContinuation<Void, Error>] = [:]
    private var isPrinting = false

    public init(transport: PrinterTransport, model: PrinterModel = .mx06) {
        self.transport = transport
        self.model = model
    }

    /// Pick the driver for the connected device (set from its advertised name on connect).
    public func setModel(_ model: PrinterModel) { self.model = model }

    /// The connected peripheral's advertised name (for driver auto-selection).
    public var connectedDeviceName: String? { transport.connectedDeviceName }

    /// Drop the BLE link (manual Disconnect).
    public func disconnect() { transport.disconnect() }

    public var currentState: DeviceState? { lastState }

    private var isMXW01: Bool { model.name == PrinterModel.mxw01.name }

    /// Entry point for `ae02` notifications. The real transport routes here; tests call it directly.
    public func handleNotification(_ data: [UInt8]) async {
        if isMXW01 {
            if let cmd = MXW01.notificationCommand(data), let waiter = waiters[cmd] {
                waiters[cmd] = nil
                waiter.resume()
            }
            return
        }
        switch PrinterNotification.classify(data) {
        case .pause: await gate.pause()
        case .resume: await gate.resume()
        case .deviceState(let state): lastState = state
        case .unknown: break
        }
    }

    /// Await an MXW01 notification for `cmd`, with a timeout so a missing/early notification can't hang.
    private func waitFor(_ cmd: UInt8, timeout: TimeInterval) async throws {
        // Never drop an existing waiter for this cmd — resuming it first avoids leaking its continuation.
        if let existing = waiters.removeValue(forKey: cmd) { existing.resume(throwing: CancellationError()) }
        let timeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            await self?.fireTimeout(cmd)
        }
        defer { timeoutTask.cancel() }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            waiters[cmd] = cont
        }
    }

    private func fireTimeout(_ cmd: UInt8) {
        if let waiter = waiters[cmd] { waiters[cmd] = nil; waiter.resume(throwing: PrinterError.connectFailed) }
    }

    /// Manual Reconnect control (§7).
    public func reconnect() async throws {
        try await transport.connect()
        if !transport.isConnected { throw PrinterError.notConnected }
    }

    /// Discovery for the manual device picker (§7): list nearby BLE devices, then connect to a chosen one.
    public func startScan(onDiscover: @escaping @Sendable (DiscoveredDevice) -> Void) {
        transport.startScan(onDiscover: onDiscover)
    }
    public func stopScan() { transport.stopScan() }
    public func connect(to id: UUID) async throws {
        try await transport.connect(to: id)
        if !transport.isConnected { throw PrinterError.notConnected }
    }

    /// Verify the link before a job; attempt one automatic reconnect if it's down (§7).
    private func ensureConnected() async throws {
        if transport.isConnected { return }
        do { try await transport.connect() } catch { throw PrinterError.connectFailed }
        if !transport.isConnected { throw PrinterError.notConnected }
    }

    /// Print a token. Honors `ae02` pause/resume; a mid-job drop throws `.partialPrint` so the caller can
    /// offer a reprint rather than wasting paper on a half-print.
    public func print(_ bitmap: Bitmap1, settings: PrintSettings = .default) async throws -> PrintResult {
        // One job at a time — overlapping jobs (e.g. auto-print + a manual Print tap) would collide on the
        // shared notification waiters. A concurrent request is skipped rather than corrupting the in-flight one.
        guard !isPrinting else { return PrintResult(rowsPrinted: 0, finalState: lastState, warnings: []) }
        isPrinting = true
        defer { isPrinting = false }

        try await ensureConnected()
        transport.onNotification = { [weak self] bytes in
            Task { await self?.handleNotification(bytes) }
        }
        if isMXW01 { return try await printMXW01(bitmap, settings: settings) }

        let seq = PrintSequence.build(bitmap, settings: settings, model: model)
        var rowsSent = 0

        do {
            for packet in seq.initPackets { try await writeChunked(packet) }
            for row in seq.rowPackets {
                await gate.waitUntilOpen()   // buffer + wait on ae02 flow control
                try await writeChunked(row)
                rowsSent += 1
            }
            for packet in seq.finalizePackets { try await writeChunked(packet) }
        } catch {
            throw PrinterError.partialPrint(rowsSent: rowsSent)
        }

        return PrintResult(rowsPrinted: rowsSent, finalState: lastState, warnings: lastState?.warnings ?? [])
    }

    private func writeChunked(_ packet: [UInt8]) async throws {
        let mtu = max(20, transport.maxWriteLength)
        var i = 0
        while i < packet.count {
            let end = min(i + mtu, packet.count)
            try await transport.write(Data(packet[i..<end]))
            i = end
        }
    }

    // MARK: - MXW01 driver

    /// MXW01 print flow: control handshake on ae01, raw image rows streamed to ae03, gated by ae02 status /
    /// completion notifications (best-effort waits — a missing notification times out rather than hanging, so
    /// we can see what the hardware actually does while validating the protocol).
    private func printMXW01(_ bitmap: Bitmap1, settings: PrintSettings) async throws -> PrintResult {
        let rows = MXW01.encodeRows(bitmap)
        let imageBytes = rows.flatMap { $0 }

        // Notification-driven handshake (matches the moblin MXW01 flow): version → status → print(count) →
        // stream image to ae03 → printer auto-completes. No separate intensity or flush command.
        try await transport.write(Data(MXW01.getVersion()))
        try? await waitFor(MXW01.Cmd.getVersion.rawValue, timeout: 4)
        try await transport.write(Data(MXW01.getStatus()))
        try? await waitFor(MXW01.Cmd.getStatus.rawValue, timeout: 4)

        try await transport.write(Data(MXW01.printRequest(lines: rows.count)))
        try? await waitFor(MXW01.Cmd.print.rawValue, timeout: 5)

        // Stream the raw rows to the data characteristic (ae03) in MTU-sized chunks; the transport blocks
        // until the BLE buffer can accept each write (canSendWriteWithoutResponse).
        let mtu = max(20, transport.maxWriteLength)
        var i = 0
        while i < imageBytes.count {
            let end = min(i + mtu, imageBytes.count)
            try await transport.writeData(Data(imageBytes[i..<end]))
            i = end
        }

        try? await waitFor(MXW01.Cmd.printComplete.rawValue, timeout: 20)
        return PrintResult(rowsPrinted: rows.count, finalState: lastState, warnings: lastState?.warnings ?? [])
    }
}
