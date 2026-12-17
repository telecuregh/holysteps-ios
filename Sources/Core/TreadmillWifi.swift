import Foundation
@preconcurrency import Network

/// Wi-Fi path: Wahoo Direct Connect ("DirCon", see DirCon in TreadmillSession.swift). Only treadmills and trainers that
/// advertise _wahoo-fitness-tnp._tcp on the home network can be found this way; the treadmills whose Wi-Fi talks only to the
/// maker's cloud have no local address to reach, so this finds nothing for them and the screen says so (use From an app).
/// Account-free, read-only, on the local network only, and it needs iPhone's Local Network permission (asked when the person
/// taps Look on my Wi-Fi). Unverified against a real treadmill (the protocol comes from the public wahoo-fitness-tnp notes).
@MainActor
final class TreadmillWifi: ObservableObject {
    weak var link: TreadmillLink?
    @Published private(set) var searching = false
    @Published private(set) var found: [TreadmillDevice] = []
    /// A search ended with nothing found.
    @Published private(set) var searchEmpty = false
    /// iPhone's Local Network permission is off for HolySteps.
    @Published private(set) var blocked = false

    private var browser: NWBrowser?
    private var endpoints: [String: NWEndpoint] = [:]
    private var conn: NWConnection?
    private var buffer: [UInt8] = []
    private var seq: UInt8 = 0
    private var searchTimeout: Task<Void, Never>?

    func search() {
        stopSearch()
        found = []; endpoints = [:]; searchEmpty = false; blocked = false; searching = true
        let b = NWBrowser(for: .bonjour(type: DirCon.bonjourType, domain: nil), using: .tcp)
        b.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                switch state {
                case .waiting, .failed: self?.blocked = true; self?.searching = false
                default: break
                }
            }
        }
        b.browseResultsChangedHandler = { [weak self] results, _ in
            var items: [(String, NWEndpoint)] = []
            for r in results { if case let .service(name, _, _, _) = r.endpoint { items.append((name, r.endpoint)) } }
            Task { @MainActor in self?.update(items) }
        }
        browser = b
        b.start(queue: .main)
        searchTimeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.stopSearch()
            self.searchEmpty = self.found.isEmpty && !self.blocked
        }
    }

    func stopSearch() {
        searchTimeout?.cancel(); searchTimeout = nil
        browser?.cancel(); browser = nil
        searching = false
    }

    private func update(_ items: [(String, NWEndpoint)]) {
        endpoints = Dictionary(items, uniquingKeysWith: { a, _ in a })
        found = items.map { TreadmillDevice(id: $0.0, name: $0.0, signal: 0) }.sorted { $0.name < $1.name }
    }

    // MARK: Connection

    func connect(_ d: TreadmillDevice) {
        guard let ep = endpoints[d.id], let link else { return }
        stopSearch()
        link.resetSession(name: d.name, via: .wifi)
        link.beginConnecting()
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true; tcp.enableKeepalive = true
        let c = NWConnection(to: ep, using: NWParameters(tls: nil, tcp: tcp))
        conn = c; buffer = []; seq = 0
        c.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in self?.state(state, c) }
        }
        c.start(queue: .main)
    }

    func disconnect() {
        conn?.cancel(); conn = nil; buffer = []
    }

    private func state(_ s: NWConnection.State, _ c: NWConnection) {
        guard conn === c else { return }
        switch s {
        case .ready:
            send(DirCon.discoverServices(seq: nextSeq()))
            receive(c)
        case .failed, .cancelled:
            conn = nil
            link?.connectionLost()
        case .waiting:
            break   // the link's own 15 s timeout reports it
        default: break
        }
    }

    private func nextSeq() -> UInt8 { seq = seq &+ 1; return seq }
    private func send(_ bytes: [UInt8]?) {
        guard let bytes, let c = conn else { return }
        c.send(content: Data(bytes), completion: .contentProcessed { _ in })
    }

    private func receive(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, done, error in
            let bytes = data.map { [UInt8]($0) } ?? []
            Task { @MainActor in
                guard let self, self.conn === c else { return }
                self.got(bytes)
                if done || error != nil { self.conn = nil; c.cancel(); self.link?.connectionLost() }
                else { self.receive(c) }
            }
        }
    }

    private func got(_ bytes: [UInt8]) {
        buffer += bytes
        guard let msgs = DirCon.take(from: &buffer) else {
            disconnect(); link?.noteWifi(failed: "This device isn't speaking the treadmill protocol. Use Bluetooth, From an app, or Enter it yourself.")
            return
        }
        let ftms = DirCon.uuidBytes(FTMS.serviceUUID)!, hrs = DirCon.uuidBytes(FTMS.heartRateServiceUUID)!
        let data = DirCon.uuidBytes(FTMS.treadmillDataUUID)!
        for m in msgs {
            switch m.type {
            case DirCon.MsgType.discoverServices.rawValue:
                let services = DirCon.serviceUUIDs(m.data)
                guard m.code == 0, services.contains(ftms) else {
                    disconnect(); link?.noteWifi(failed: "This device doesn't offer the standard treadmill data. Use Bluetooth, From an app, or Enter it yourself.")
                    return
                }
                send(DirCon.enableNotifications(seq: nextSeq(), characteristic: FTMS.treadmillDataUUID))
                if services.contains(hrs) { send(DirCon.enableNotifications(seq: nextSeq(), characteristic: FTMS.heartRateMeasurementUUID)) }
            case DirCon.MsgType.enableNotifications.rawValue:
                if Array(m.data.prefix(16)) == data {
                    if m.code == 0 { link?.goLive() }
                    else { disconnect(); link?.noteWifi(failed: "The treadmill wouldn't share its data. Close other apps that use it and try again.") }
                }
            case DirCon.MsgType.notification.rawValue:
                guard let n = DirCon.notification(m) else { continue }
                switch n.short {
                case 0x2ACD: link?.ingest(treadmillData: n.value)
                case 0x2A37: link?.ingest(heartRate: n.value)
                default: break
                }
            default: break
            }
        }
    }
}
