import Foundation
@preconcurrency import CoreBluetooth

/// A blood-pressure cuff seen on Bluetooth.
struct CuffDevice: Identifiable, Equatable {
    let id: String
    var name: String
    var signal: Int
}

/// The live link to one Bluetooth blood-pressure cuff. Read-only: nothing is ever written to the cuff. All of it stays on
/// this phone: no network call to HolySteps, no account.
///
/// Scan for the Blood Pressure service (0x1810), connect, discover, then turn on Blood Pressure Measurement (0x2A35, which
/// the cuff sends as an INDICATION; setNotifyValue(true) subscribes to both indications and notifications) and, if the
/// cuff offers it, Intermediate Cuff Pressure (0x2A36). The Bluetooth permission is asked when the person taps Scan (the
/// central manager is created then, not before). Pairing, when a cuff wants it, is asked by iOS itself.
@MainActor
final class BloodPressureCuffLink: NSObject, ObservableObject {
    static let shared = BloodPressureCuffLink()

    enum Phase: Equatable { case idle, bluetoothOff, denied, unsupported, scanning, connecting, waiting, lost }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var found: [CuffDevice] = []
    /// A scan ended with nothing found (the screen shows tips and Try again).
    @Published private(set) var scanEmpty = false
    /// The cuff (or phone Bluetooth) said why it couldn't connect, in plain words.
    @Published private(set) var problem: String?
    @Published private(set) var deviceName = ""
    /// The newest reading the cuff sent (nil until one arrives).
    @Published private(set) var reading: CuffReading?
    /// When that reading was taken (the cuff's clock when it is believable, else the moment it arrived).
    @Published private(set) var readingAt = Date()
    /// The cuff pressure while it inflates, mmHg.
    @Published private(set) var livePressure: Int?

    var active: Bool { phase == .connecting || phase == .waiting || phase == .lost }

    private var central: CBCentralManager?
    private var peripherals: [String: CBPeripheral] = [:]
    private var peripheral: CBPeripheral?
    private var wantScan = false
    private var scanTimeout: Task<Void, Never>?
    private var connectTimeout: Task<Void, Never>?

    private static let service = CBUUID(string: BPCuff.serviceUUID)
    private static let measurement = CBUUID(string: BPCuff.measurementUUID)
    private static let intermediate = CBUUID(string: BPCuff.intermediateUUID)
    private static let busy = "Couldn't connect. Wake the cuff (many switch Bluetooth on with a button or by starting a measurement), stand near it, close other apps that use it, and try again."

    /// Tap of "Look for my cuff".
    func scan() {
        guard !active else { return }
        problem = nil; scanEmpty = false; found = []; peripherals = [:]
        if TreadmillLink.bluetoothDenied { phase = .denied; return }
        wantScan = true
        if central == nil { central = CBCentralManager(delegate: self, queue: .main) }   // creating it is what asks for permission
        else { startScanIfReady() }
    }

    func stopScan() {
        wantScan = false
        scanTimeout?.cancel(); scanTimeout = nil
        if central?.isScanning == true { central?.stopScan() }
        if phase == .scanning { phase = .idle }
    }

    private func startScanIfReady() {
        guard let c = central, wantScan else { return }
        switch c.state {
        case .poweredOn:
            phase = .scanning
            c.scanForPeripherals(withServices: [Self.service], options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            scanTimeout?.cancel()
            scanTimeout = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard !Task.isCancelled, let self else { return }
                self.stopScan()
                self.scanEmpty = self.found.isEmpty
            }
        case .poweredOff: phase = .bluetoothOff
        case .unauthorized: phase = .denied
        case .unsupported: phase = .unsupported
        default: break   // .unknown / .resetting: the state callback fires again
        }
    }

    func connect(_ d: CuffDevice) {
        guard let p = peripherals[d.id], let c = central else { return }
        stopScan()
        reading = nil; livePressure = nil; problem = nil; deviceName = d.name
        phase = .connecting
        peripheral = p
        p.delegate = self
        c.connect(p, options: nil)
        connectTimeout?.cancel()
        connectTimeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard !Task.isCancelled, let self, self.phase == .connecting else { return }
            self.fail(Self.busy)
        }
    }

    /// Forget the reading on screen (after Save, or to take another).
    func clearReading() { reading = nil; livePressure = nil }

    func ingest(measurement bytes: [UInt8], now: Date = Date()) {
        guard let r = BPCuffParser.parseMeasurement(bytes) else { return }   // a short or odd packet is skipped
        // A cuff that stores old readings may send several: the newest by its own clock wins.
        let at = BPCuffParser.readingTime(r, now: now)
        if reading != nil, at < readingAt, r.time != nil { return }
        reading = r; readingAt = at; livePressure = nil
    }
    func ingest(intermediate bytes: [UInt8]) {
        if let p = BPCuffParser.parseIntermediate(bytes) { livePressure = p }
    }

    private func goWaiting() {
        guard phase == .connecting else { return }
        connectTimeout?.cancel(); connectTimeout = nil
        phase = .waiting
    }

    /// The connection ended by itself (cuff switched itself off, out of range): keep the reading on screen.
    func connectionLost() {
        guard phase == .waiting || phase == .connecting else { return }
        if phase == .connecting { fail(Self.busy) } else { phase = .lost }
    }

    private func fail(_ text: String) {
        problem = text
        teardown()
        phase = .idle
    }

    /// Ends the link (Done, or leaving the screen). The reading stays until cleared.
    func disconnect() {
        teardown()
        phase = .idle
    }

    private func teardown() {
        connectTimeout?.cancel(); connectTimeout = nil
        if let p = peripheral, let c = central { c.cancelPeripheralConnection(p) }
        peripheral = nil
    }

    /// Back to a clean slate.
    func clear() {
        disconnect()
        stopScan()
        reading = nil; livePressure = nil; found = []; scanEmpty = false; problem = nil
    }
}

// MARK: - CoreBluetooth callbacks (queue: .main; each hops to the main actor with plain values)

extension BloodPressureCuffLink: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            if self.phase == .waiting { if central.state != .poweredOn { self.connectionLost() }; return }
            if self.wantScan { self.startScanIfReady() }
            else if central.state == .poweredOff, self.phase == .connecting { self.connectionLost() }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? ""
        let id = peripheral.identifier.uuidString
        let rssi = RSSI.intValue
        Task { @MainActor in
            self.peripherals[id] = peripheral
            let shown = name.isEmpty ? tr("Blood-pressure cuff") : name
            if let i = self.found.firstIndex(where: { $0.id == id }) { self.found[i].signal = rssi; self.found[i].name = shown }
            else { self.found.append(CuffDevice(id: id, name: shown, signal: rssi)) }
            self.found.sort { $0.signal > $1.signal }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([CBUUID(string: BPCuff.serviceUUID)])
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in self.fail(Self.busy) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            guard self.peripheral?.identifier == peripheral.identifier else { return }
            self.connectionLost()
        }
    }
}

extension BloodPressureCuffLink: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let svc = (peripheral.services ?? []).first { $0.uuid == CBUUID(string: BPCuff.serviceUUID) }
        if let s = svc {
            peripheral.discoverCharacteristics([CBUUID(string: BPCuff.measurementUUID), CBUUID(string: BPCuff.intermediateUUID)], for: s)
        } else {
            Task { @MainActor in self.fail("This device doesn't offer the standard blood-pressure data. Use the reading you type in instead.") }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        var hasMeasurement = false
        for c in service.characteristics ?? [] {
            switch c.uuid {
            case CBUUID(string: BPCuff.measurementUUID):
                hasMeasurement = true
                peripheral.setNotifyValue(true, for: c)   // the measurement is an indication; this subscribes to it
            case CBUUID(string: BPCuff.intermediateUUID):
                peripheral.setNotifyValue(true, for: c)
            default: break
            }
        }
        if !hasMeasurement {
            Task { @MainActor in self.fail("This cuff doesn't send readings over Bluetooth the standard way. Use the reading you type in instead.") }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == CBUUID(string: BPCuff.measurementUUID) else { return }   // the live pressure is optional
        let ok = error == nil && characteristic.isNotifying
        Task { @MainActor in
            if !ok { self.fail("The cuff wouldn't share its readings. If your phone asked to pair, accept; otherwise close other apps that use the cuff and try again.") }
            else { self.goWaiting() }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value else { return }
        let bytes = [UInt8](data)
        let id = characteristic.uuid
        Task { @MainActor in
            switch id {
            case CBUUID(string: BPCuff.measurementUUID): self.ingest(measurement: bytes)
            case CBUUID(string: BPCuff.intermediateUUID): self.ingest(intermediate: bytes)
            default: break
            }
        }
    }
}
