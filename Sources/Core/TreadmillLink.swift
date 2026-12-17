import Foundation
@preconcurrency import CoreBluetooth
import UIKit

/// A treadmill seen on Bluetooth or Wi-Fi.
struct TreadmillDevice: Identifiable, Equatable {
    let id: String
    var name: String
    var signal: Int
}

/// The live link to one treadmill (Bluetooth or Wi-Fi) and the session it feeds. Read-only: nothing is ever written to the
/// treadmill. All of it stays on this phone: no network call to HolySteps, no account.
///
/// Bluetooth: scan for the Fitness Machine service (0x1826), connect, discover, then notifications of Treadmill Data (0x2ACD),
/// plus Fitness Machine Feature (0x2ACC, one read) and, if the treadmill or a strap offers it, Heart Rate (0x180D / 0x2A37).
/// The Bluetooth permission is asked when the person taps Scan (the central manager is created then, not before).
@MainActor
final class TreadmillLink: NSObject, ObservableObject {
    static let shared = TreadmillLink()

    enum Phase: Equatable { case idle, bluetoothOff, denied, unsupported, scanning, connecting, live, lost }
    enum Via: Equatable { case bluetooth, wifi }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var via = Via.bluetooth
    @Published private(set) var found: [TreadmillDevice] = []
    /// A scan ended with nothing found (the screen shows tips and Try again).
    @Published private(set) var scanEmpty = false
    /// The treadmill (or phone Bluetooth) said why it couldn't connect, in plain words.
    @Published private(set) var problem: String?
    @Published private(set) var deviceName = ""
    @Published private(set) var latest: TreadmillSample?
    @Published private(set) var heartRate: Int?
    @Published private(set) var features: FTMSFeatures?
    @Published private(set) var session = TreadmillSession()
    @Published private(set) var startDate = Date()

    var active: Bool { phase == .connecting || phase == .live || phase == .lost }

    private var central: CBCentralManager?
    private var peripherals: [String: CBPeripheral] = [:]
    private var peripheral: CBPeripheral?
    private var wantScan = false
    private var timer: Timer?
    private var scanTimeout: Task<Void, Never>?
    private var connectTimeout: Task<Void, Never>?
    private var latestAt = Date.distantPast
    private var hrAt = Date.distantPast
    private var gotTreadmillData = false
    let wifi = TreadmillWifi()

    private static let ftmsService = CBUUID(string: FTMS.serviceUUID)
    private static let hrService = CBUUID(string: FTMS.heartRateServiceUUID)
    private static let dataChar = CBUUID(string: FTMS.treadmillDataUUID)
    private static let featureChar = CBUUID(string: FTMS.featureUUID)
    private static let hrChar = CBUUID(string: FTMS.heartRateMeasurementUUID)

    override init() {
        super.init()
        wifi.link = self
    }

    // MARK: Bluetooth

    /// The phone's Bluetooth permission for HolySteps (no prompt): denied or restricted means Settings must change it.
    static var bluetoothDenied: Bool { CBCentralManager.authorization == .denied || CBCentralManager.authorization == .restricted }

    /// Tap of "Scan for treadmills".
    func scan() {
        guard !active else { return }
        problem = nil; scanEmpty = false; found = []; peripherals = [:]
        if Self.bluetoothDenied { phase = .denied; return }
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
            c.scanForPeripherals(withServices: [Self.ftmsService], options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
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

    func connect(_ d: TreadmillDevice) {
        guard let p = peripherals[d.id], let c = central else { return }
        stopScan()
        resetSession(name: d.name, via: .bluetooth)
        phase = .connecting
        peripheral = p
        p.delegate = self
        c.connect(p, options: nil)
        connectTimeout?.cancel()
        connectTimeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard !Task.isCancelled, let self, self.phase == .connecting else { return }
            self.fail("Couldn't connect. Many treadmills allow only one connection at a time: close other apps that use it, wake the treadmill, and try again.")
        }
    }

    // MARK: Session

    func resetSession(name: String, via: Via) {
        session = TreadmillSession(); latest = nil; heartRate = nil; features = nil; problem = nil
        latestAt = .distantPast; hrAt = .distantPast; gotTreadmillData = false
        deviceName = name; self.via = via; startDate = Date()
    }

    /// Both transports end up here with the same bytes.
    func ingest(treadmillData bytes: [UInt8]) {
        guard let s = FTMSParser.parseTreadmillData(bytes) else { return }   // a short or odd packet is skipped
        gotTreadmillData = true
        latest = s; latestAt = Date()
        if phase == .connecting { goLive() }   // (Bluetooth goes live earlier, once notifications are on)
        if let hr = s.heartRate { heartRate = hr; hrAt = Date() }
    }
    func ingest(heartRate bytes: [UInt8]) {
        guard let hr = FTMSParser.parseHeartRate(bytes) else { return }
        heartRate = hr; hrAt = Date()
    }
    func ingest(features bytes: [UInt8]) { features = FTMSParser.parseFeatures(bytes) }

    /// Wi-Fi: the connection is being made (Bluetooth sets this itself in connect).
    func beginConnecting() {
        phase = .connecting
        connectTimeout?.cancel()
        connectTimeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard !Task.isCancelled, let self, self.phase == .connecting else { return }
            self.fail("Couldn't connect. Wake the treadmill, make sure it is on the same Wi-Fi, and try again.")
        }
    }

    func goLive() {
        guard phase == .connecting else { return }
        connectTimeout?.cancel(); connectTimeout = nil
        phase = .live
        startDate = Date()
        UIApplication.shared.isIdleTimerDisabled = true   // the screen stays on while it records
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        guard phase == .live else { return }
        let fresh = Date().timeIntervalSince(latestAt) < 5
        let sample = fresh ? latest : nil
        let hr = Date().timeIntervalSince(hrAt) < 10 ? heartRate : nil
        var kcal = 0.0
        if let kmh = sample?.speedKmh, kmh >= TreadmillMath.movingKmh {
            let met = WalkEnergy.met(kmh: kmh, treadmill: true) + TreadmillMath.inclineMetBonus(kmh: kmh, percent: sample?.inclinePercent ?? 0)
            kcal = WalkEnergy.activeKcal(met: met, kg: WalkBody.current.kg, seconds: 1)
        }
        session.tick(sample: sample, heartRate: hr, kcalThisSecond: kcal)
    }

    /// The connection ended by itself (treadmill off, out of range, another app took it): keep what was recorded.
    func connectionLost() {
        guard phase == .live || phase == .connecting else { return }
        timer?.invalidate(); timer = nil
        UIApplication.shared.isIdleTimerDisabled = false
        if phase == .connecting { fail("Couldn't connect. Many treadmills allow only one connection at a time: close other apps that use it, wake the treadmill, and try again.") }
        else { phase = .lost }
    }

    private func fail(_ text: String) {
        problem = text
        teardown()
        phase = .idle
    }

    /// Ends the link (Stop, Discard, or leaving the screen). The session numbers stay until the next reset.
    func disconnect() {
        teardown()
        phase = .idle
    }

    private func teardown() {
        connectTimeout?.cancel(); connectTimeout = nil
        timer?.invalidate(); timer = nil
        UIApplication.shared.isIdleTimerDisabled = false
        if let p = peripheral, let c = central { c.cancelPeripheralConnection(p) }
        peripheral = nil
        wifi.disconnect()
    }

    /// Back to a clean slate after the session was saved or thrown away.
    func clear() {
        disconnect()
        session = TreadmillSession(); latest = nil; heartRate = nil; found = []; scanEmpty = false; problem = nil
    }

    func noteWifi(failed text: String) { fail(text) }
}

// MARK: - CoreBluetooth callbacks (queue: .main; each hops to the main actor with plain values)

extension TreadmillLink: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            if self.phase == .live { if central.state != .poweredOn { self.connectionLost() }; return }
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
            let shown = name.isEmpty ? tr("Treadmill") : name
            if let i = self.found.firstIndex(where: { $0.id == id }) { self.found[i].signal = rssi; self.found[i].name = shown }
            else { self.found.append(TreadmillDevice(id: id, name: shown, signal: rssi)) }
            self.found.sort { $0.signal > $1.signal }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([CBUUID(string: FTMS.serviceUUID), CBUUID(string: FTMS.heartRateServiceUUID)])
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in self.fail("Couldn't connect. Many treadmills allow only one connection at a time: close other apps that use it, wake the treadmill, and try again.") }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            guard self.peripheral?.identifier == peripheral.identifier else { return }
            self.connectionLost()
        }
    }
}

extension TreadmillLink: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for s in peripheral.services ?? [] {
            if s.uuid == CBUUID(string: FTMS.serviceUUID) {
                peripheral.discoverCharacteristics([CBUUID(string: FTMS.treadmillDataUUID), CBUUID(string: FTMS.featureUUID), CBUUID(string: FTMS.heartRateMeasurementUUID)], for: s)
            } else if s.uuid == CBUUID(string: FTMS.heartRateServiceUUID) {
                peripheral.discoverCharacteristics([CBUUID(string: FTMS.heartRateMeasurementUUID)], for: s)
            }
        }
        if (peripheral.services ?? []).isEmpty {
            Task { @MainActor in self.fail("This device doesn't offer the standard treadmill data. Use Enter it yourself, or From an app.") }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        var hasData = false
        for c in service.characteristics ?? [] {
            switch c.uuid {
            case CBUUID(string: FTMS.treadmillDataUUID): hasData = true; peripheral.setNotifyValue(true, for: c)
            case CBUUID(string: FTMS.featureUUID): if c.properties.contains(.read) { peripheral.readValue(for: c) }
            case CBUUID(string: FTMS.heartRateMeasurementUUID): peripheral.setNotifyValue(true, for: c)
            default: break
            }
        }
        if service.uuid == CBUUID(string: FTMS.serviceUUID), !hasData {
            Task { @MainActor in self.fail("This treadmill doesn't send live data over Bluetooth. Use Enter it yourself, or From an app.") }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        // The treadmill refused notifications (often: another app holds the connection).
        guard characteristic.uuid == CBUUID(string: FTMS.treadmillDataUUID) else { return }
        let ok = error == nil && characteristic.isNotifying
        Task { @MainActor in
            if !ok { self.fail("The treadmill wouldn't share its data. Close other apps that use it and try again.") }
            else if self.phase == .connecting { self.goLive() }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value else { return }
        let bytes = [UInt8](data)
        let id = characteristic.uuid
        Task { @MainActor in
            switch id {
            case CBUUID(string: FTMS.treadmillDataUUID): self.ingest(treadmillData: bytes)
            case CBUUID(string: FTMS.featureUUID): self.ingest(features: bytes)
            case CBUUID(string: FTMS.heartRateMeasurementUUID): self.ingest(heartRate: bytes)
            default: break
            }
        }
    }
}
