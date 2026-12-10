import SwiftUI
import UIKit

/// HolySteps Link on the phone: Profile → "Link a computer" scans the QR code holysteps.org/app shows (or the code's
/// link opens the app), asks before anything is sent, then sends this phone's data straight to that browser
/// (LinkEngine.swift). Read-only on the web in v1.
@MainActor
final class LinkSession: ObservableObject {
    enum Phase: Equatable { case confirm, connecting, sending(Int), done, failed(String) }

    @Published private(set) var phase: Phase = .confirm
    let pairing: HSLink.Pairing
    /// Whether its screen is showing; a result that comes while it isn't is shown when the screen comes back.
    var visible = false
    private(set) var unseenResult = false
    private var engine: LinkEngine?
    private var task: Task<Void, Never>?
    private var bgTask: UIBackgroundTaskIdentifier = .invalid

    init(pairing: HSLink.Pairing) { self.pairing = pairing }

    var busy: Bool {
        switch phase {
        case .connecting, .sending: return true
        default: return false
        }
    }

    /// The model's name ("iPhone 13 Pro Max"), never the name the person gave their phone (UIDevice.name).
    static var deviceName: String {
        if ProcessInfo.processInfo.isiOSAppOnMac { return "Mac" }
        return HSLink.modelName(machine: machineIdentifier) ?? UIDevice.current.model
    }
    /// The hardware identifier ("iPhone14,3"); the simulator reports the device it imitates.
    static var machineIdentifier: String {
        if let sim = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return sim }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
    static var appVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }

    /// Starts only when the person taps Send: nothing is read, built or sent before this.
    func send() {
        guard !busy else { return }
        phase = .connecting
        holdAwake(true)
        let engine = LinkEngine(pairing: pairing)
        self.engine = engine
        let hello: [String: Any] = ["t": "hello", "device": Self.deviceName, "app": "ios \(Self.appVersion)"]
        task = Task { [weak self] in
            do {
                // The same content Backup & restore saves (before its own encryption), without pairing keys, gzipped.
                let payload = try await Task.detached(priority: .userInitiated) {
                    try HSLink.payload(from: Backup.snapshot(forLink: true))
                }.value
                try Task.checkCancellation()
                try await engine.run(payload: payload, hello: hello) { p in
                    Task { @MainActor [weak self] in self?.progress(p) }
                }
                self?.finish(.done)
            } catch {
                // Cancelled: cancel() already put the screen back.
                guard !Task.isCancelled, !(error is CancellationError) else { self?.holdAwake(false); return }
                let message = (error as? LinkEngine.Failure)?.message ?? "Couldn't get your HolySteps data ready to send. Try again."
                self?.finish(.failed(message))
            }
        }
    }

    /// Stops a link in progress and tells the browser (bye).
    func cancel() {
        guard busy, let engine else { return }
        task?.cancel()
        task = nil
        Task.detached { await engine.sendBye("cancelled"); engine.shutdown() }
        phase = .confirm
        holdAwake(false)
    }

    func markSeen() { unseenResult = false }

    private func progress(_ p: Double) {
        guard busy else { return }
        phase = .sending(Int((p * 100).rounded()))
    }

    private func finish(_ p: Phase) {
        phase = p
        unseenResult = !visible
        engine = nil
        task = nil
        holdAwake(false)
    }

    /// Keeps the screen on and asks iOS for a little time if the app is left mid-send.
    private func holdAwake(_ on: Bool) {
        UIApplication.shared.isIdleTimerDisabled = on
        if on, bgTask == .invalid {
            bgTask = UIApplication.shared.beginBackgroundTask(withName: "HolySteps Link") { [weak self] in
                MainActor.assumeIsolated { self?.holdAwake(false) }
            }
        } else if !on, bgTask != .invalid {
            UIApplication.shared.endBackgroundTask(bgTask)
            bgTask = .invalid
        }
    }
}

/// The link in progress outlives its screen: the Cycle lock can take the screen away when the app comes back from the
/// background, and the transfer must go on (only Cancel stops it). The screen picks the same session up again.
@MainActor
final class LinkSessions {
    static let shared = LinkSessions()
    private(set) var current: LinkSession?

    func session(for pairing: HSLink.Pairing) -> LinkSession {
        if let c = current, c.pairing == pairing { return c }
        current?.cancel()
        let s = LinkSession(pairing: pairing)
        current = s
        return s
    }

    /// The session to bring back on screen: still sending, or finished while its screen was away.
    var toResume: LinkSession? {
        guard let c = current, c.busy || c.unseenResult else { return nil }
        return c
    }

    func appeared(_ s: LinkSession) {
        s.visible = true
        s.markSeen()
    }

    /// Its screen went away: forgotten unless it's still sending or has a result nobody has seen.
    func disappeared(_ s: LinkSession) {
        s.visible = false
        if current === s, !s.busy, !s.unseenResult { current = nil }
    }
}

/// Profile → Link a computer.
struct LinkComputerView: View {
    /// Bumped on appear so the sign-in state is read again after coming back from signing in.
    @State private var tick = 0
    @State private var scanning = false
    @State private var scanned: HSLink.Pairing?
    @State private var pairing: HSLink.Pairing?
    @State private var badScan = false

    var body: some View { TeenGuard(screen: "LinkComputerView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        let _ = tick
        let status = Account.status
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T("Link a computer").font(.hs(24)).foregroundStyle(HS.text)
                    T("See everything HolySteps keeps on this phone on a bigger screen. On your computer, open holysteps.org/app and choose to link your phone, then scan the code it shows. Only the two devices that share the code can read what's sent.")
                        .font(.hs(13)).foregroundStyle(HS.textSecondary)
                    // No account is needed (the relay token comes from the QR code). Signing in only matters while
                    // the server still runs the older, account-checked relay.
                    if status.signedIn || HSLink.relayWithoutAccount {
                        GoldButton(title: "Scan the code") { badScan = false; scanning = true }
                        if badScan {
                            T("That isn't a HolySteps Link code. Scan the code on the HolySteps page on your computer.")
                                .font(.hs(13)).foregroundStyle(HS.readable(0xF43F5E))
                        }
                    } else {
                        LinkSignInCard(status: status)
                    }
                    LinkPrivacyCard()
                }
                .padding(20)
            }
        }
        .onAppear {
            tick += 1
            // Back after the Cycle lock took the screen away mid-send: show the same link again.
            if pairing == nil, let s = LinkSessions.shared.toResume { pairing = s.pairing }
        }
        .sheet(isPresented: $scanning, onDismiss: {
            // Pushed once the camera sheet is gone, so the two don't animate over each other.
            if let s = scanned { scanned = nil; pairing = s }
        }) {
            QRScanSheet(deniedHint: "To scan the code, allow HolySteps to use the camera in Settings. You can also open the code's link with the iPhone's Camera app.", linkCodes: false) { text in
                if let p = HSLink.parse(text) { scanned = p } else { badScan = true }
                scanning = false
            }
        }
        .navigationDestination(item: $pairing) { p in LinkSendView(pairing: p) }
    }
}

/// A HolySteps Link opened from its link (holysteps://link#… or https://holysteps.org/link#…).
struct LinkFromURLView: View {
    let pairing: HSLink.Pairing?
    @Environment(\.dismiss) private var dismiss
    var body: some View { TeenGuard(screen: "LinkFromURLView") { teenGuardedBody } }
    @ViewBuilder private var teenGuardedBody: some View {
        Group {
            if let pairing {
                LinkSendView(pairing: pairing, showsClose: true)
            } else {
                ZStack {
                    HSBackground()
                    VStack(spacing: 12) {
                        T("This link isn't complete").font(.hs(20, .bold)).foregroundStyle(HS.text).multilineTextAlignment(.center)
                        T("Show the code again on your computer and scan it in Profile → Link a computer.")
                            .font(.hs(14)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
                        Button { dismiss() } label: { T("Close").font(.hs(15)).foregroundStyle(HS.peach) }.frame(minHeight: 48)
                    }
                    .padding(24)
                }
            }
        }
    }
}

/// Confirm, then Connecting…, Sending 42%, Sent to the browser, or what went wrong.
struct LinkSendView: View {
    @ObservedObject private var session: LinkSession
    var showsClose = false
    @Environment(\.dismiss) private var dismiss
    @State private var tick = 0

    init(pairing: HSLink.Pairing, showsClose: Bool = false) {
        _session = ObservedObject(wrappedValue: LinkSessions.shared.session(for: pairing))
        self.showsClose = showsClose
    }

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(spacing: 16) { content }
                    .frame(maxWidth: 520)
                    .padding(24)
                    .frame(maxWidth: .infinity)
            }
        }
        .navigationBarBackButtonHidden(session.busy)
        .toolbar {
            if session.busy {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel")) { session.cancel(); dismiss() } }
            } else if showsClose {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Close")) { dismiss() } }
            }
        }
        .interactiveDismissDisabled(session.busy)
        .onAppear { tick += 1; LinkSessions.shared.appeared(session) }
        // Only Cancel stops a link: the screen can go away (the Cycle lock) while it keeps sending.
        .onDisappear { LinkSessions.shared.disappeared(session) }
    }

    @ViewBuilder private var content: some View {
        let _ = tick
        let status = Account.status
        if !status.signedIn && !HSLink.relayWithoutAccount {
            LinkSignInCard(status: status)
        } else {
            switch session.phase {
            case .confirm:
                Image(systemName: "laptopcomputer.and.iphone").font(.scaled(46)).foregroundStyle(HS.gold).padding(.top, 20)
                T("Send your HolySteps data to the computer that's showing this code? It goes straight to that browser, not through HolySteps' server.")
                    .font(.hs(17, .semibold)).foregroundStyle(HS.text).multilineTextAlignment(.center)
                T("Everything in your backup goes, your cycle and health logs too, so only do this on a computer you trust. Freedom, your walk routes and partner and family pairing keys stay on this phone.")
                    .font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
                if let u = status.username {
                    D(tr("From your account") + " @\(u)").font(.hs(13)).foregroundStyle(HS.textSecondary)
                }
                GoldButton(title: "Send") { session.send() }.padding(.top, 8)
                Button { dismiss() } label: { T("Cancel").font(.hs(15)).foregroundStyle(HS.textMuted) }.frame(minHeight: 48)
            case .connecting:
                ProgressView().controlSize(.large).padding(.top, 40)
                T("Connecting…").font(.hs(17, .semibold)).foregroundStyle(HS.text)
                T("Keep HolySteps open on this phone and the code's page open on the computer.")
                    .font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
            case .sending(let pct):
                ProgressView(value: Double(min(max(pct, 0), 100)), total: 100).tint(HS.gold).padding(.top, 40)
                D(tr("Sending \(pct)%")).font(.hs(17, .semibold)).foregroundStyle(HS.text)
                T("Keep HolySteps open on this phone and the code's page open on the computer.")
                    .font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
            case .done:
                Image(systemName: "checkmark.circle.fill").font(.scaled(52)).foregroundStyle(HS.readable(0x56B892)).padding(.top, 30)
                T("Sent to the browser").font(.hs(20, .bold)).foregroundStyle(HS.text)
                T("Your HolySteps data is on the computer now. Nothing was kept on HolySteps' server.")
                    .font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
                GoldButton(title: "Done") { dismiss() }.padding(.top, 8)
            case .failed(let message):
                Image(systemName: "exclamationmark.triangle.fill").font(.scaled(46)).foregroundStyle(HS.readable(0xF59E0B)).padding(.top, 30)
                T("Couldn't send").font(.hs(20, .bold)).foregroundStyle(HS.text)
                D(tr(message)).font(.hs(14)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center)
                T("To try again, show a new code on the computer and scan it.")
                    .font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
                GoldButton(title: "Close") { dismiss() }.padding(.top, 8)
            }
        }
    }
}

/// Signed out (or no username account yet): Link needs the same account as the browser.
struct LinkSignInCard: View {
    let status: Account.Status
    var body: some View {
        GlassCard(glow: HS.readable(0xF59E0B)) {
            VStack(alignment: .leading, spacing: 8) {
                T(status.sessionEnded ? "Sign in again first" : "Sign in first").font(.hs(15, .bold)).foregroundStyle(HS.text)
                T("HolySteps Link only sends to a browser signed in to the same HolySteps account. Sign in with your username and password on this phone, then come back here.")
                    .font(.hs(12)).foregroundStyle(HS.textSecondary)
                NavigationLink { AccountScreen(startWithSignIn: true) } label: {
                    T(status.sessionEnded ? "Sign in again" : "Sign in").font(.hs(15, .semibold)).foregroundStyle(HS.onGold)
                        .frame(maxWidth: .infinity).padding(.vertical, 12).background(GoldSatin(shape: Capsule()))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct LinkPrivacyCard: View {
    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                T("Private by design").font(.hs(14, .bold)).foregroundStyle(HS.text)
                T("Your data goes straight from this phone to that browser, sealed end to end with the code you scan. HolySteps' server only introduces the two and never sees or keeps it. Nothing is sent until you tap Send.")
                    .font(.hs(12)).foregroundStyle(HS.textSecondary)
            }
        }
    }
}
