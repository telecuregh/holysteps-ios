import Foundation
import LiveKitWebRTC

/// HolySteps Link's network side (hs-webapp docs/SYNC_PROTOCOL.md, v1). The phone is the offerer: it makes the
/// "hs-link" data channel, sends hello and its offer through the signaling relay sealed with the QR code's key, trickles
/// ICE, and once the channel is open sends meta, the chunks (waiting for acks) and done, then waits for ok or fail.
/// The WebRTC framework is the one LiveKit's Swift SDK already ships (LiveKitWebRTC, LKRTC-prefixed classes), used
/// directly here so the app doesn't carry a second copy of WebRTC.

/// The signaling relay under /holysteps/api/sync. It only ever sees sealed boxes.
struct LinkSignaling {
    let sid: String
    /// HSLink.relayToken of the QR key: the only credential the relay needs (no account).
    var token: String = ""
    /// An older relay that still wants a sign-in answered 401 to the token: from then on this session also sends the
    /// sign-in (both devices must then be on the same account, as before).
    private let legacy = LegacyFlag()
    private final class LegacyFlag: @unchecked Sendable { var on = false }

    enum Failure: Error {
        /// The session is over or refused (expired, a different account): the message says what to do.
        case gone(String)
        case network
    }

    private static let defaultIce = HSLink.stunServers

    private func request(_ method: String, _ path: String, json: [String: Any]? = nil, timeout: TimeInterval = 20) async throws -> (Int, Data) {
        let (st, d) = try await send(method, path, json: json, timeout: timeout, signedIn: legacy.on || token.isEmpty)
        // An older page's session (Bearer mode) refuses the token with 401 or 403: retry signed in, as Android does.
        if st == 401 || st == 403, !legacy.on, !token.isEmpty {
            legacy.on = true
            return try await send(method, path, json: json, timeout: timeout, signedIn: true)
        }
        return (st, d)
    }

    private func send(_ method: String, _ path: String, json: [String: Any]?, timeout: TimeInterval, signedIn: Bool) async throws -> (Int, Data) {
        guard let url = URL(string: "\(HSLink.api)/\(path)") else { throw Failure.network }
        var r = URLRequest(url: url, timeoutInterval: timeout)
        r.httpMethod = method
        r.cachePolicy = .reloadIgnoringLocalCacheData
        if !token.isEmpty { r.setValue(token, forHTTPHeaderField: "X-HS-Link-Token") }
        if signedIn {
            guard let t = await AccountStore.shared.token() else { throw Failure.network }
            r.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization")
        }
        if let json {
            r.httpBody = try JSONSerialization.data(withJSONObject: json)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        do {
            let (d, resp) = try await CertPinning.session.data(for: r)
            return ((resp as? HTTPURLResponse)?.statusCode ?? 0, d)
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw Failure.network
        }
    }

    private func check(_ status: Int, _ d: Data) throws {
        if (200..<300).contains(status) { return }
        let msg = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["error"] as? String
        switch status {
        case 401, 403: throw Failure.gone(msg ?? LinkEngine.wrongAccount)
        case 404, 410: throw Failure.gone(LinkEngine.expired)
        default: throw Failure.network
        }
    }

    func post(box: String) async throws {
        let (st, d) = try await request("POST", "signal/\(sid)", json: ["from": HSLink.Side.phone.rawValue, "box": box])
        try check(st, d)
    }

    /// The web's messages with n > after (a long poll of up to 25 s on the server).
    func poll(after: Int) async throws -> [(n: Int, box: String)] {
        let (st, d) = try await request("GET", "signal/\(sid)?as=phone&after=\(after)", timeout: 40)
        if st == 204 { return [] }
        try check(st, d)
        guard let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              let list = j["messages"] as? [[String: Any]] else { return [] }
        return list.compactMap { (m: [String: Any]) -> (n: Int, box: String)? in
            guard let n = (m["n"] as? NSNumber)?.intValue, let box = m["box"] as? String else { return nil }
            return (n, box)
        }
    }

    /// TURN when the server offers it (short-lived credentials), otherwise the STUN list.
    func iceServers() async -> [LKRTCIceServer] {
        let fallback = [LKRTCIceServer(urlStrings: Self.defaultIce)]
        guard let (st, d) = try? await request("GET", "ice", timeout: 8), st == 200,
              let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              let list = j["iceServers"] as? [[String: Any]] else { return fallback }
        let servers: [LKRTCIceServer] = list.compactMap { (s: [String: Any]) -> LKRTCIceServer? in
            var urls: [String] = []
            if let many = s["urls"] as? [String] { urls = many } else if let one = s["urls"] as? String { urls = [one] }
            guard !urls.isEmpty else { return nil }
            if let u = s["username"] as? String, let c = s["credential"] as? String {
                return LKRTCIceServer(urlStrings: urls, username: u, credential: c)
            }
            return LKRTCIceServer(urlStrings: urls)
        }
        return servers.isEmpty ? fallback : servers
    }
}

final class LinkEngine: NSObject, LKRTCPeerConnectionDelegate, LKRTCDataChannelDelegate, @unchecked Sendable {
    /// A user-facing reason (English; the screen translates it).
    struct Failure: Error { let message: String }

    static let noDirect = "Couldn't connect directly. Try both on the same Wi-Fi."
    static let noAnswer = "The computer didn't answer. Keep the HolySteps page with the code open, then scan it again."
    static let stalled = "The browser stopped answering. Try again."
    static let closed = "The computer ended the link."
    static let rejected = "The browser couldn't read what was sent. Try again."
    static let network = "Couldn't reach HolySteps. Check your connection and try again."
    static let expired = "This code has expired. Show a new code on the computer and scan it again."
    static let wrongAccount = "Sign in to the same HolySteps account on your phone."
    static let notStarted = "Couldn't start the connection. Try again."

    private enum Event {
        case answered, channelOpen, channelClosed, connectionFailed
        case ack(Int), ok, fail(String), bye(String), gone(String)
        case timeout(Int)
    }

    /// One factory for the app's lifetime (it owns WebRTC's threads); LiveKit keeps its own for live rooms.
    private static let factory: LKRTCPeerConnectionFactory = {
        _ = LKRTCInitializeSSL()
        return LKRTCPeerConnectionFactory()
    }()

    private let pairing: HSLink.Pairing
    private let signaling: LinkSignaling
    private let events: AsyncStream<Event>
    private let eventSink: AsyncStream<Event>.Continuation
    private let outbox: AsyncStream<String>
    private let outSink: AsyncStream<String>.Continuation

    private var pc: LKRTCPeerConnection?
    private var channel: LKRTCDataChannel?
    private let lock = NSLock()
    private var stopped = false
    private var tasks: [Task<Void, Never>] = []
    /// Set as soon as the other side ends things, so the sending loop stops without waiting for its turn to read.
    private var abortReason: String?
    // Used only by the polling task, one message at a time.
    private var remoteSet = false
    private var pendingRemote: [LKRTCIceCandidate] = []
    private var waitToken = 0
    /// The relay keeps at most 60 messages per session for both sides together: this phone posts at most 40 candidates
    /// (hello, offer and bye always go).
    private var icePosted = 0
    static let maxIcePosts = 40

    init(pairing: HSLink.Pairing) {
        self.pairing = pairing
        self.signaling = LinkSignaling(sid: pairing.sid, token: HSLink.relayToken(key: pairing.key))
        var sink: AsyncStream<Event>.Continuation!
        events = AsyncStream<Event> { sink = $0 }
        eventSink = sink
        var out: AsyncStream<String>.Continuation!
        outbox = AsyncStream<String> { out = $0 }
        outSink = out
        super.init()
    }

    // MARK: Run

    /// Connects and sends [payload] (already gzipped). [hello] is the first message (device and app). [progress] gets
    /// 0...1 as chunks go out. Throws Failure with a reason to show, or CancellationError when cancelled.
    func run(payload: Data, hello: [String: Any], progress: @escaping (Double) -> Void) async throws {
        defer { shutdown() }
        let chunks = HSLink.chunks(payload)
        var it = events.makeAsyncIterator()

        let config = LKRTCConfiguration()
        config.iceServers = await signaling.iceServers()
        config.bundlePolicy = .maxBundle
        config.continualGatheringPolicy = .gatherOnce
        try Task.checkCancellation()
        let constraints = LKRTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let pc = Self.factory.peerConnection(with: config, constraints: constraints, delegate: self) else { throw Failure(message: Self.notStarted) }
        self.pc = pc
        let dcConfig = LKRTCDataChannelConfiguration()
        dcConfig.isOrdered = true
        guard let dc = pc.dataChannel(forLabel: HSLink.channelLabel, configuration: dcConfig) else { throw Failure(message: Self.notStarted) }
        dc.delegate = self
        channel = dc

        startOutbox()
        startPolling()
        enqueue(hello)
        let offer = try await createOffer(pc)
        // Queued before setLocalDescription starts ICE gathering, so the web always gets the offer before candidates.
        enqueue(["t": "offer", "sdp": offer.sdp])
        try await setLocal(pc, offer)

        // Connect: 60 seconds for the data channel to open.
        let deadline = Date().addingTimeInterval(60)
        var answered = false
        connect: while true {
            let left = deadline.timeIntervalSinceNow
            guard left > 0, let e = try await next(&it, within: left) else {
                throw Failure(message: answered ? Self.noDirect : Self.noAnswer)
            }
            switch e {
            case .channelOpen: break connect
            case .answered: answered = true
            case .connectionFailed, .channelClosed: throw Failure(message: Self.noDirect)
            case .bye: throw Failure(message: Self.closed)
            case .fail: throw Failure(message: Self.rejected)
            case .gone(let m): throw Failure(message: m)
            case .ack, .ok, .timeout: continue
            }
        }

        // Send.
        var shown = -1
        func report(_ sent: Int) {
            let pct = chunks.isEmpty ? 100 : sent * 100 / chunks.count
            if pct != shown { shown = pct; progress(Double(pct) / 100) }
        }
        report(0)
        try send(HSLink.metaFrame(payload: payload, chunkCount: chunks.count))
        var lastAck = -1
        for (i, c) in chunks.enumerated() {
            while HSLink.unacked(sent: i, lastAck: lastAck) >= HSLink.maxUnacked {
                guard let e = try await next(&it, within: 30) else { throw Failure(message: Self.stalled) }
                lastAck = try transferEvent(e, lastAck: lastAck)
            }
            try await waitForBuffer()
            try send(HSLink.chunkFrame(i, c))
            report(i + 1)
        }
        try send(HSLink.doneFrame)

        // The browser checks the size and SHA-256, then answers ok or fail.
        while true {
            guard let e = try await next(&it, within: 90) else { throw Failure(message: Self.stalled) }
            if case .ok = e { return }
            lastAck = try transferEvent(e, lastAck: lastAck)
        }
    }

    /// Tells the browser this phone stopped (best effort, straight to the relay).
    func sendBye(_ reason: String) async {
        guard let box = try? HSLink.seal(["t": "bye", "reason": reason], key: pairing.key, sid: pairing.sid, from: .phone) else { return }
        try? await signaling.post(box: box)
    }

    /// Ends everything: tasks, data channel and peer connection. Safe to call more than once.
    func shutdown() {
        lock.lock()
        if stopped { lock.unlock(); return }
        stopped = true
        let running = tasks
        tasks = []
        lock.unlock()
        running.forEach { $0.cancel() }
        outSink.finish()
        eventSink.finish()
        channel?.delegate = nil
        channel?.close()
        pc?.delegate = nil
        pc?.close()
    }

    // MARK: Events

    private func post(_ e: Event) {
        switch e {
        case .fail: setAbort(Self.rejected)
        case .bye: setAbort(Self.closed)
        case .channelClosed, .connectionFailed: setAbort(Self.noDirect)
        default: break
        }
        eventSink.yield(e)
    }

    private func setAbort(_ reason: String) {
        lock.lock(); if abortReason == nil { abortReason = reason }; lock.unlock()
    }
    private var aborted: String? { lock.lock(); defer { lock.unlock() }; return abortReason }

    /// The next event, or nil after [seconds] without one.
    private func next(_ it: inout AsyncStream<Event>.AsyncIterator, within seconds: TimeInterval) async throws -> Event? {
        waitToken += 1
        let token = waitToken, sink = eventSink
        let timer = Task {
            do { try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000)) } catch { return }
            sink.yield(.timeout(token))
        }
        defer { timer.cancel() }
        while true {
            guard let e = await it.next() else {
                if Task.isCancelled { throw CancellationError() }
                throw Failure(message: aborted ?? Self.closed)
            }
            if case .timeout(let t) = e {
                if t == token { return nil }
                continue
            }
            return e
        }
    }

    /// What an event means once the channel is open; returns the newest acked chunk.
    private func transferEvent(_ e: Event, lastAck: Int) throws -> Int {
        switch e {
        case .ack(let i): return max(lastAck, i)
        case .fail: throw Failure(message: Self.rejected)
        case .bye: throw Failure(message: Self.closed)
        case .channelClosed, .connectionFailed: throw Failure(message: Self.noDirect)
        // The relay session may expire while the data channel keeps working: that's fine now.
        case .gone, .answered, .channelOpen, .ok, .timeout: return lastAck
        }
    }

    private func send(_ frame: String) throws {
        if let reason = aborted { throw Failure(message: reason) }
        try Task.checkCancellation()
        guard let channel, channel.readyState == .open,
              channel.sendData(LKRTCDataBuffer(data: Data(frame.utf8), isBinary: false)) else { throw Failure(message: Self.noDirect) }
    }

    /// Keeps WebRTC's send buffer small (it closes a channel whose buffer overflows).
    private func waitForBuffer() async throws {
        while let channel, channel.bufferedAmount > 1_000_000 {
            if let reason = aborted { throw Failure(message: reason) }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    // MARK: Signaling

    private func enqueue(_ message: [String: Any]) {
        guard let box = try? HSLink.seal(message, key: pairing.key, sid: pairing.sid, from: .phone) else { return }
        outSink.yield(box)
    }

    private func track(_ t: Task<Void, Never>) {
        lock.lock()
        if stopped { lock.unlock(); t.cancel(); return }
        tasks.append(t)
        lock.unlock()
    }

    /// Posts boxes one at a time, in order (hello, offer, then candidates).
    private func startOutbox() {
        let stream = outbox, signaling = signaling
        track(Task { [weak self] in
            for await box in stream {
                var tries = 0
                while !Task.isCancelled {
                    do { try await signaling.post(box: box); break } catch LinkSignaling.Failure.gone(let m) {
                        self?.post(.gone(m)); return
                    } catch {
                        tries += 1
                        if tries >= 4 { self?.post(.gone(LinkEngine.network)); return }
                        try? await Task.sleep(nanoseconds: UInt64(tries) * 1_000_000_000)
                    }
                }
            }
        })
    }

    /// Long-polls the web's messages and applies them in order.
    private func startPolling() {
        let signaling = signaling
        track(Task { [weak self] in
            var after = 0, failures = 0
            while !Task.isCancelled {
                do {
                    let messages = try await signaling.poll(after: after)
                    failures = 0
                    for m in messages.sorted(by: { $0.n < $1.n }) where m.n > after {
                        after = m.n
                        guard let self else { return }
                        // A box that doesn't open with this code's key isn't from the browser: ignored.
                        guard let msg = HSLink.open(m.box, key: self.pairing.key, sid: self.pairing.sid, from: .web) else { continue }
                        await self.handle(msg)
                    }
                } catch LinkSignaling.Failure.gone(let m) {
                    self?.post(.gone(m)); return
                } catch {
                    if Task.isCancelled { return }
                    failures += 1
                    if failures >= 6 { self?.post(.gone(LinkEngine.network)); failures = 0 }
                    try? await Task.sleep(nanoseconds: UInt64(min(failures + 1, 5)) * 1_000_000_000)
                }
            }
        })
    }

    private func handle(_ m: [String: Any]) async {
        guard let pc else { return }
        switch m["t"] as? String {
        case "answer":
            guard !remoteSet, let sdp = m["sdp"] as? String else { return }
            do { try await setRemote(pc, LKRTCSessionDescription(type: .answer, sdp: sdp)) } catch { post(.connectionFailed); return }
            remoteSet = true
            let waiting = pendingRemote
            pendingRemote = []
            for c in waiting { try? await add(pc, c) }
            post(.answered)
        case "ice":
            guard let line = m["candidate"] as? String, !line.isEmpty else { return }
            let c = LKRTCIceCandidate(sdp: line, sdpMLineIndex: (m["sdpMLineIndex"] as? NSNumber)?.int32Value ?? 0,
                                      sdpMid: m["sdpMid"] as? String)
            if remoteSet { try? await add(pc, c) } else { pendingRemote.append(c) }
        case "bye":
            post(.bye(m["reason"] as? String ?? ""))
        default:
            break
        }
    }

    // MARK: WebRTC calls as async

    private func createOffer(_ pc: LKRTCPeerConnection) async throws -> LKRTCSessionDescription {
        let constraints = LKRTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<LKRTCSessionDescription, Error>) in
            pc.offer(for: constraints) { sd, error in
                if let sd { cont.resume(returning: sd) } else { cont.resume(throwing: error ?? Failure(message: Self.notStarted)) }
            }
        }
    }

    private func setLocal(_ pc: LKRTCPeerConnection, _ sd: LKRTCSessionDescription) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            pc.setLocalDescription(sd) { error in
                if let error { cont.resume(throwing: error) } else { cont.resume() }
            }
        }
    }

    private func setRemote(_ pc: LKRTCPeerConnection, _ sd: LKRTCSessionDescription) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            pc.setRemoteDescription(sd) { error in
                if let error { cont.resume(throwing: error) } else { cont.resume() }
            }
        }
    }

    private func add(_ pc: LKRTCPeerConnection, _ c: LKRTCIceCandidate) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            pc.add(c) { error in
                if let error { cont.resume(throwing: error) } else { cont.resume() }
            }
        }
    }

    // MARK: LKRTCPeerConnectionDelegate (WebRTC's signaling thread)

    func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange stateChanged: LKRTCSignalingState) {}
    func peerConnection(_ peerConnection: LKRTCPeerConnection, didAdd stream: LKRTCMediaStream) {}
    func peerConnection(_ peerConnection: LKRTCPeerConnection, didRemove stream: LKRTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peerConnection: LKRTCPeerConnection) {}
    func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange newState: LKRTCIceConnectionState) {
        if newState == .failed { post(.connectionFailed) }
    }
    func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange newState: LKRTCIceGatheringState) {}
    func peerConnection(_ peerConnection: LKRTCPeerConnection, didGenerate candidate: LKRTCIceCandidate) {
        guard !candidate.sdp.isEmpty else { return }
        lock.lock()
        let allowed = icePosted < Self.maxIcePosts
        if allowed { icePosted += 1 }
        lock.unlock()
        guard allowed else { return }
        enqueue(["t": "ice", "candidate": candidate.sdp, "sdpMid": candidate.sdpMid ?? "0", "sdpMLineIndex": Int(candidate.sdpMLineIndex)])
    }
    func peerConnection(_ peerConnection: LKRTCPeerConnection, didRemove candidates: [LKRTCIceCandidate]) {}
    func peerConnection(_ peerConnection: LKRTCPeerConnection, didOpen dataChannel: LKRTCDataChannel) {}
    func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange newState: LKRTCPeerConnectionState) {
        if newState == .failed { post(.connectionFailed) }
    }

    // MARK: LKRTCDataChannelDelegate

    func dataChannelDidChangeState(_ dataChannel: LKRTCDataChannel) {
        switch dataChannel.readyState {
        case .open: post(.channelOpen)
        case .closed: post(.channelClosed)
        default: break
        }
    }

    func dataChannel(_ dataChannel: LKRTCDataChannel, didReceiveMessageWith buffer: LKRTCDataBuffer) {
        guard let o = (try? JSONSerialization.jsonObject(with: buffer.data)) as? [String: Any], let t = o["t"] as? String else { return }
        switch t {
        case "ack": if let i = (o["i"] as? NSNumber)?.intValue { post(.ack(i)) }
        case "ok": post(.ok)
        case "fail": post(.fail(o["reason"] as? String ?? ""))
        default: break
        }
    }
}
