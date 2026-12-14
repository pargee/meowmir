#if canImport(CoreBluetooth)
import Foundation
import CoreBluetooth

/// Real MX06 BLE transport (DESIGN.md §7): scan by name prefix → connect → discover ae01 (write) /
/// ae02 (notify) → subscribe. Device-only; the flow logic is tested via the mock, not here.
/// `@unchecked Sendable`: CoreBluetooth delivers on its own queue and internal state is confined to it.
public final class CoreBluetoothTransport: NSObject, PrinterTransport, @unchecked Sendable {

    nonisolated(unsafe) public static let writeCharacteristicUUID =
        CBUUID(string: "0000ae01-0000-1000-8000-00805f9b34fb")
    nonisolated(unsafe) public static let notifyCharacteristicUUID =
        CBUUID(string: "0000ae02-0000-1000-8000-00805f9b34fb")
    /// MXW01-family image data characteristic (absent on MX06/GB01 printers).
    nonisolated(unsafe) public static let dataCharacteristicUUID =
        CBUUID(string: "0000ae03-0000-1000-8000-00805f9b34fb")
    public static let namePrefixes = ["MXW01", "MX06", "MX05", "MX08", "MX10", "GB01", "GB02", "GB03", "GT01"]

    private let queue = DispatchQueue(label: "meowmir.printer.ble")
    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var dataCharacteristic: CBCharacteristic?

    private var connectContinuation: CheckedContinuation<Void, Error>?
    private var pendingPeripheralUUID: UUID?
    private var targetPeripheralUUID: UUID?            // set when connecting to a user-picked device

    private var writeReadyWaiters: [CheckedContinuation<Void, Never>] = []
    private var onDiscover: (@Sendable (DiscoveredDevice) -> Void)?
    private var discovering = false
    private var seenDevices: [UUID: CBPeripheral] = [:]   // retained so we can connect to a picked one
    private var connectTimedOut = false

    /// How long to wait for a connection before giving up (so the UI never hangs).
    private static let connectTimeout: TimeInterval = 15

    public var onNotification: (@Sendable ([UInt8]) -> Void)?
    /// Optional debug sink (connection, discovered services/characteristics, notification bytes).
    public var onLog: (@Sendable (String) -> Void)?
    private func log(_ s: String) { onLog?(s) }
    private func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02X", $0) }.joined(separator: " ") }

    public private(set) var isConnected = false

    public var connectedDeviceName: String? { peripheral?.name }

    public var maxWriteLength: Int {
        peripheral?.maximumWriteValueLength(for: .withoutResponse) ?? 180
    }

    public override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: queue)
    }

    /// Persisted peripheral UUID for quick reconnect (§7).
    public init(rememberedPeripheral: UUID?) {
        self.pendingPeripheralUUID = rememberedPeripheral
        super.init()
        central = CBCentralManager(delegate: self, queue: queue)
    }

    /// Auto-connect: scan and connect to the first known-name (or remembered) printer.
    public func connect() async throws {
        try await beginConnect {
            self.targetPeripheralUUID = nil
            self.discovering = false
            self.startScan()
        }
    }

    /// Connect to a specific peripheral the user picked from the scan list.
    public func connect(to id: UUID) async throws {
        try await beginConnect {
            self.targetPeripheralUUID = id
            self.discovering = false
            self.central.stopScan()
            // Use a peripheral we already saw, or retrieve it by identifier.
            let p = self.seenDevices[id] ?? self.central.retrievePeripherals(withIdentifiers: [id]).first
            guard let p else {
                self.log("connect: peripheral \(id) not found")
                self.finishConnect(.failure(PrinterError.connectFailed)); return
            }
            self.log("connecting to \(p.name ?? "?") …")
            self.peripheral = p
            p.delegate = self
            self.central.connect(p)
        }
    }

    /// Shared connect scaffolding: guards Bluetooth state, arms a timeout, and runs `start` on the BLE queue.
    private func beginConnect(_ start: @escaping @Sendable () -> Void) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            queue.async {
                switch self.central.state {
                case .poweredOff, .unauthorized, .unsupported:
                    cont.resume(throwing: PrinterError.connectFailed); return
                default: break
                }
                self.connectContinuation = cont
                self.connectTimedOut = false
                self.queue.asyncAfter(deadline: .now() + Self.connectTimeout) { [weak self] in
                    guard let self, self.connectContinuation != nil else { return }
                    self.connectTimedOut = true
                    self.central.stopScan()
                    self.log("connect timed out after \(Int(Self.connectTimeout))s")
                    self.finishConnect(.failure(PrinterError.connectFailed))
                }
                if self.central.state == .poweredOn { start() }
                // else: deferred until centralManagerDidUpdateState reports poweredOn.
            }
        }
    }

    public func startScan(onDiscover: @escaping @Sendable (DiscoveredDevice) -> Void) {
        queue.async {
            self.onDiscover = onDiscover
            self.discovering = true
            self.seenDevices.removeAll()
            if self.central.state == .poweredOn {
                self.central.scanForPeripherals(withServices: nil)
            }
        }
    }

    public func stopScan() {
        queue.async {
            self.discovering = false
            self.onDiscover = nil
            self.central.stopScan()
        }
    }

    public func disconnect() {
        queue.async {
            if let p = self.peripheral { self.central.cancelPeripheralConnection(p) }
            self.isConnected = false
        }
    }

    public func write(_ data: Data) async throws {
        guard let peripheral, let characteristic = writeCharacteristic else { throw PrinterError.notConnected }
        await awaitWriteReady()
        let bytes = [UInt8](data)
        if bytes.count <= 16 { log("→ ctrl \(hex(bytes))") }   // command frames are short; rows aren't
        peripheral.writeValue(data, for: characteristic, type: .withoutResponse)
    }

    /// Write to the MXW01 image-data characteristic (ae03); falls back to ae01 if the device has no data char.
    public func writeData(_ data: Data) async throws {
        guard let peripheral else { throw PrinterError.notConnected }
        await awaitWriteReady()
        if let dataCharacteristic {
            peripheral.writeValue(data, for: dataCharacteristic, type: .withoutResponse)
        } else {
            peripheral.writeValue(data, for: writeCharacteristic!, type: .withoutResponse)
        }
    }

    /// iOS silently drops write-without-response when the buffer is full; wait for it to drain first.
    private func awaitWriteReady() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            queue.async {
                if self.peripheral?.canSendWriteWithoutResponse ?? true { cont.resume() }
                else { self.writeReadyWaiters.append(cont) }
            }
        }
    }

    private func startScan() {
        central.scanForPeripherals(withServices: nil)
    }

    private func finishConnect(_ result: Result<Void, Error>) {
        guard let cont = connectContinuation else { return }
        connectContinuation = nil
        switch result {
        case .success: cont.resume()
        case .failure(let e): cont.resume(throwing: e)
        }
    }
}

extension CoreBluetoothTransport: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else {
            // Powered off / unauthorized while a connect is pending → fail rather than hang.
            if connectContinuation != nil { finishConnect(.failure(PrinterError.connectFailed)) }
            return
        }
        if discovering { central.scanForPeripherals(withServices: nil) }
        else if connectContinuation != nil, targetPeripheralUUID == nil { startScan() }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any], rssi RSSI: NSNumber) {
        // Discovery mode: surface only known printer families (otherwise the list fills with every BLE
        // gadget in range). A new model just needs its prefix added to `namePrefixes`.
        if discovering {
            let name = peripheral.name
                ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? ""
            guard Self.namePrefixes.contains(where: { name.hasPrefix($0) }) else { return }
            seenDevices[peripheral.identifier] = peripheral
            onDiscover?(DiscoveredDevice(id: peripheral.identifier, name: name))
            return
        }
        // Auto-connect mode: match a known name prefix or the remembered device.
        let name = peripheral.name ?? ""
        let matches = Self.namePrefixes.contains { name.hasPrefix($0) }
        guard matches || peripheral.identifier == pendingPeripheralUUID else { return }
        central.stopScan()
        self.peripheral = peripheral
        peripheral.delegate = self
        central.connect(peripheral)
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("connected — discovering services")
        pendingPeripheralUUID = peripheral.identifier
        peripheral.discoverServices(nil)
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral,
                               error: Error?) {
        log("connect failed: \(error?.localizedDescription ?? "unknown")")
        finishConnect(.failure(error ?? PrinterError.connectFailed))
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                               error: Error?) {
        log("disconnected\(error.map { ": \($0.localizedDescription)" } ?? "")")
        isConnected = false
    }

    public func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        let waiters = writeReadyWaiters
        writeReadyWaiters = []
        for waiter in waiters { waiter.resume() }
    }
}

extension CoreBluetoothTransport: CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let services = peripheral.services ?? []
        log("services: " + services.map { $0.uuid.uuidString }.joined(separator: ", "))
        for service in services {
            // Discover *all* characteristics so the log shows the real GATT layout (not just ae01/02/03).
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                           error: Error?) {
        let chars = service.characteristics ?? []
        log("chars in \(service.uuid.uuidString): " + chars.map { $0.uuid.uuidString }.joined(separator: ", "))
        for ch in chars {
            if ch.uuid == Self.writeCharacteristicUUID { writeCharacteristic = ch }
            if ch.uuid == Self.dataCharacteristicUUID { dataCharacteristic = ch }   // MXW01 image channel
            if ch.uuid == Self.notifyCharacteristicUUID { peripheral.setNotifyValue(true, for: ch) }
        }
        if writeCharacteristic != nil, !isConnected {
            isConnected = true
            log("ready — ae01:yes ae02:\(service.characteristics?.contains { $0.uuid == Self.notifyCharacteristicUUID } ?? false ? "yes" : "?") ae03:\(dataCharacteristic != nil ? "yes" : "no")")
            finishConnect(.success(()))
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                           error: Error?) {
        guard characteristic.uuid == Self.notifyCharacteristicUUID, let value = characteristic.value else { return }
        let bytes = [UInt8](value)
        log("notify ← \(hex(bytes))")
        onNotification?(bytes)
    }
}
#endif
