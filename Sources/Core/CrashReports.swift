import Foundation
import MetricKit

/// Crash and hang reports without any third-party SDK: iOS hands the app its own MetricKit diagnostics (at most once a
/// day, and on the next launch after a crash), and they're sent to holysteps.org so problems can be fixed.
///
/// What is sent is only technical: app version and build, iOS version, device model, CPU type, whether it's a
/// TestFlight build, the report's time window, and per crash or hang its exception type, code and signal, the
/// termination reason, the hang length and the call stack tree (code addresses and binary names). No account id,
/// name, email, health data, location or region setting is included.
///
///   POST https://holysteps.org/api/monitoring/diagnostics   (Content-Type: application/json, no sign-in)
///   { "v": 1, "platform": "ios", "app": "1.4.12", "build": "12", "os": "iPhone OS 17.5.1 (21F90)",
///     "device": "iPhone15,2", "arch": "arm64e", "testflight": false,
///     "from": "2026-12-04T10:00:00Z", "to": "2026-12-05T10:00:00Z",
///     "diagnostics": [
///       { "kind": "crash", "exceptionType": 1, "exceptionCode": 0, "signal": 11,
///         "terminationReason": "Namespace SIGNAL, Code 11", "callStackTree": { …MXCallStackTree JSON… } },
///       { "kind": "hang", "hangSeconds": 3.4, "callStackTree": { … } } ] }
///
/// Reports wait in Caches until the server answers 2xx (at most 20 are kept), so a crash at launch is still sent later.
///
/// Local-only (owner decision 6): nothing is sent unless the person turned on "Send crash reports" (Profile → Privacy,
/// off by default), and never while a Kids Profile is open. Reports carry no id of any kind, and days, not times.
final class CrashReports: NSObject, MXMetricManagerSubscriber {
    static let shared = CrashReports()
    private static let endpoint = URL(string: "https://holysteps.org/api/monitoring/diagnostics")!
    private static let maxQueued = 20
    /// A call stack tree bigger than this is left out (the rest of the report still goes).
    private static let maxTreeBytes = 200_000
    private let queue = DispatchQueue(label: "holysteps.crash-reports")

    private var dir: URL {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("diagnostics", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static let optInKey = "crashReports.optIn"
    /// The person's choice; off until they turn it on.
    static var optedIn: Bool {
        get { UserDefaults.hs.bool(forKey: optInKey) }
        set { UserDefaults.hs.set(newValue, forKey: optInKey); if newValue { shared.queue.async { shared.sendQueued() } } }
    }
    /// Reports waiting on this phone (shown in Privacy, with Send and Delete).
    static var waiting: Int { shared.queued().count }
    static func deleteWaiting() { shared.queue.async { for f in shared.queued() { try? FileManager.default.removeItem(at: f) } } }
    static func sendNow() { shared.queue.async { shared.sendQueued(force: true) } }

    /// Subscribes to MetricKit and sends anything still waiting from before (only when allowed).
    static func start() {
        MXMetricManager.shared.add(shared)
        shared.queue.async { shared.sendQueued() }
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        // Usage counts: a crash on that local day is one yes/no for the day (no detail), separate from the crash reports below.
        for p in payloads where !(p.crashDiagnostics ?? []).isEmpty { UsageEvents.crashed(windowEnd: p.timeStampEnd) }
        let reports = payloads.compactMap(Self.report(from:))
        queue.async {
            for r in reports { self.save(r) }
            self.sendQueued()
        }
    }

    // MARK: Building a report

    private static func report(from p: MXDiagnosticPayload) -> Data? {
        var items: [[String: Any]] = []
        var meta: MXMetaData?
        for c in p.crashDiagnostics ?? [] {
            meta = meta ?? c.metaData
            var d: [String: Any] = ["kind": "crash"]
            if let v = c.exceptionType { d["exceptionType"] = v.intValue }
            if let v = c.exceptionCode { d["exceptionCode"] = v.intValue }
            if let v = c.signal { d["signal"] = v.intValue }
            if let v = c.terminationReason { d["terminationReason"] = String(v.prefix(300)) }
            if let t = tree(c.callStackTree) { d["callStackTree"] = t }
            items.append(d)
        }
        for h in p.hangDiagnostics ?? [] {
            meta = meta ?? h.metaData
            var d: [String: Any] = ["kind": "hang", "hangSeconds": h.hangDuration.converted(to: .seconds).value]
            if let t = tree(h.callStackTree) { d["callStackTree"] = t }
            items.append(d)
        }
        guard !items.isEmpty else { return nil }
        // Days only, never times (nothing finer than the day leaves the phone).
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withFullDate]
        var body: [String: Any] = [
            "v": 1, "platform": "ios",
            "app": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
            "build": Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "",
            "from": iso.string(from: p.timeStampBegin), "to": iso.string(from: p.timeStampEnd),
            "diagnostics": items,
        ]
        if let m = meta {
            body["os"] = m.osVersion
            body["device"] = m.deviceType
            body["arch"] = m.platformArchitecture
            if #available(iOS 17, *) { body["testflight"] = m.isTestFlightApp }
        }
        return try? JSONSerialization.data(withJSONObject: body)
    }

    private static func tree(_ t: MXCallStackTree) -> Any? {
        let data = t.jsonRepresentation()
        guard data.count <= maxTreeBytes else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    // MARK: Queue and upload (on `queue`)

    private func save(_ report: Data) {
        let f = dir.appendingPathComponent("\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(8)).json")
        try? report.write(to: f, options: .atomic)
        // Keep only the newest few.
        let files = queued()
        if files.count > Self.maxQueued { for old in files.prefix(files.count - Self.maxQueued) { try? FileManager.default.removeItem(at: old) } }
    }

    private func queued() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func sendQueued(force: Bool = false) {
        guard force || CrashReports.optedIn, !KidsMode.active else { return }
        for f in queued() {
            guard let body = try? Data(contentsOf: f) else { try? FileManager.default.removeItem(at: f); continue }
            var req = URLRequest(url: Self.endpoint, timeoutInterval: 20)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
            let done = DispatchSemaphore(value: 0)
            let sent = SentFlag()
            URLSession.shared.dataTask(with: req) { _, resp, _ in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                // 2xx: received. 4xx other than 429: the server will never take it, so it isn't kept either.
                sent.set((200..<300).contains(code) || ((400..<500).contains(code) && code != 429))
                done.signal()
            }.resume()
            done.wait()
            if sent.value { try? FileManager.default.removeItem(at: f) } else { break }   // offline: try again next launch
        }
    }
}

/// The upload's answer, handed from URLSession's queue back to the waiting report queue.
private final class SentFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var v = false
    var value: Bool { lock.lock(); defer { lock.unlock() }; return v }
    func set(_ x: Bool) { lock.lock(); v = x; lock.unlock() }
}
