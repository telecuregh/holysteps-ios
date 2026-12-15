import SwiftUI
import CryptoKit
import UIKit

/// "Share with support" (owner plan, Dec 9 2026; CONTRACT Requests "[ios] Support report"). Only when the person chooses:
/// a short report (app version, device model, iOS, language, which features are on, recent problem codes, and whatever
/// they tick) is end-to-end encrypted to HolySteps support's public key on this phone, then either sent to the server,
/// which can't read it and deletes it within 30 days, or shown as a QR code for support to scan. The admin console
/// opens it in the browser with the support private key, which is never on the server. No health details unless ticked.
///
/// Format: the server's (server-fix src/supportReports.ts, CONTRACT.md "Support reports"; Android matches):
///   `GET /holysteps/api/support-report/key` → `{v:1, alg, kid, pub}`, pub = the 32-byte X25519 key, base64url;
///   kid = first 16 hex of SHA-256(pub raw). Envelope `{v:1, kid, epk, iv, ct}`: epk = a one-time X25519 public key;
///   key = HKDF-SHA256(ikm = X25519 shared secret, salt = epk ‖ pub, info = "holysteps-support-report-v1", 32 bytes);
///   ct = AES-256-GCM ciphertext ‖ tag with AAD "holysteps-support-report-v1|" + kid; iv = 12 random bytes; all
///   base64url without padding. Sent as `POST /holysteps/api/support-report` (the envelope, no sign-in) → `{id, ref}`.
///   QR: the same envelope JSON, which the admin console pastes or scans.
enum SupportReport {
    struct Key: Equatable { let kid: String; let pub: Curve25519.KeyAgreement.PublicKey
        static func == (a: Key, b: Key) -> Bool { a.kid == b.kid && a.pub.rawRepresentation == b.pub.rawRepresentation } }
    struct Sealed: Equatable { let kid, epk, iv, ct: String
        var body: [String: Any] { ["v": 1, "kid": kid, "epk": epk, "iv": iv, "ct": ct] }
        /// The QR alternative: the envelope JSON itself.
        var qrText: String {
            (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        }
    }
    static let info = "holysteps-support-report-v1"
    private static let api = AppLinks.site + "/holysteps/api/support-report"

    nonisolated static func kid(of pubRaw: Data) -> String { String(SHA256.hash(data: pubRaw).map { String(format: "%02x", $0) }.joined().prefix(16)) }

    nonisolated static func key(shared: SharedSecret, epkRaw: Data, pubRaw: Data) -> SymmetricKey {
        shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: epkRaw + pubRaw, sharedInfo: Data(info.utf8), outputByteCount: 32)
    }

    /// Seals [report] to the support key (a fresh one-time key and iv each time).
    nonisolated static func seal(_ report: [String: Any], to k: Key) -> Sealed? {
        guard let plain = try? JSONSerialization.data(withJSONObject: report) else { return nil }
        return seal(plain, to: k, ephemeral: Curve25519.KeyAgreement.PrivateKey(), iv: AES.GCM.Nonce())
    }

    /// The seal with a given one-time key and iv (the tests check it against the server's shared vector).
    nonisolated static func seal(_ plain: Data, to k: Key, ephemeral: Curve25519.KeyAgreement.PrivateKey, iv: AES.GCM.Nonce) -> Sealed? {
        let pubRaw = k.pub.rawRepresentation, epkRaw = ephemeral.publicKey.rawRepresentation
        guard kid(of: pubRaw) == k.kid, let shared = try? ephemeral.sharedSecretFromKeyAgreement(with: k.pub),
              let box = try? AES.GCM.seal(plain, using: key(shared: shared, epkRaw: epkRaw, pubRaw: pubRaw), nonce: iv,
                                          authenticating: Data("\(info)|\(k.kid)".utf8)) else { return nil }
        return Sealed(kid: k.kid, epk: HSLink.base64url(epkRaw), iv: HSLink.base64url(iv.withUnsafeBytes { Data($0) }), ct: HSLink.base64url(box.ciphertext + box.tag))
    }

    /// What support needs to help, with nothing personal unless the person ticked it.
    @MainActor static func report(includeFeatures: Bool, includeHealth: Bool, note: String) -> [String: Any] {
        let d = UserDefaults.hs
        var r: [String: Any] = [
            "app": AppTelemetry.versionMark, "model": AppTelemetry.machine, "os": "iOS " + AppTelemetry.osVersion,
            "language": I18n.shared.spanish ? "es" : "en", "at": Firestore.nowMs,
            "problems": (d.array(forKey: "featureUse.problems") as? [[String: String]]) ?? [],
        ]
        if includeFeatures {
            r["features"] = [
                "backupOn": Backup.code != nil, "lastBackupError": d.string(forKey: "lastBackupError") ?? "",
                "aiOn": AIConsent.smartFeaturesOn, "safetyCircle": SafetyModel.shared.inCircle,
                "contentMode": d.string(forKey: "contentMode") ?? "", "signedIn": AccountStore.shared.uid != nil,
            ] as [String: Any]
        }
        if includeHealth { r["health"] = ["lifeStage": Profile.lifeStage, "gender": d.string(forKey: "gender") ?? ""] }
        let n = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty { r["note"] = String(n.prefix(1000)) }
        return r
    }

    /// The support key this build trusts (REVIEW 3.2, S1): the SHA-256 (64 hex) of its 32 raw bytes, or its 16-hex kid.
    /// The server's answer is used only when it matches, so a key swapped on the server can't read anyone's report.
    /// Empty would mean no key is pinned: then nothing is sealed or sent (fails closed), and the sheet says
    /// so. This is the production key's full fingerprint (CONTRACT.md, server agent's review-fix answers; its kid is
    /// 81850204404eec87, Android's SUPPORT_KEY_KID). A new support key needs a new app release.
    static let pinnedKey = "81850204404eec8767e1655118cd3d776b05224f5426ad92a8d572582b57d4dd"

    nonisolated static func sha256Hex(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

    /// Whether [pubRaw] is the key this build trusts ([pin] = pinnedKey).
    nonisolated static func isPinned(_ pubRaw: Data, pin: String = pinnedKey) -> Bool {
        let p = pin.lowercased()
        switch p.count {
        case 64: return sha256Hex(pubRaw) == p
        case 16: return kid(of: pubRaw) == p
        default: return false
        }
    }

    enum KeyFetch: Equatable { case ok(Key), unpinned, offline }

    static func fetchKey() async -> KeyFetch {
        guard !pinnedKey.isEmpty else { return .unpinned }
        guard let url = URL(string: api + "/key"), let (d, resp) = try? await URLSession.shared.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let raw = (j["pub"] as? String).flatMap(HSLink.fromBase64url), raw.count == 32,
              let pub = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: raw),
              let kid = j["kid"] as? String, kid == Self.kid(of: raw) else { return .offline }   // a key must match its id
        guard isPinned(raw) else { return .unpinned }
        return .ok(Key(kid: kid, pub: pub))
    }

    enum SendResult: Equatable { case sent(String), keyChanged, failed }

    /// Sends the sealed report with no sign-in. A 409 `key_changed` means the server has a key this build doesn't trust:
    /// the person is asked to update the app (the report is never re-sealed to an unpinned key).
    static func send(_ s: Sealed) async -> SendResult {
        guard let url = URL(string: api), let body = try? JSONSerialization.data(withJSONObject: s.body) else { return .failed }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.httpBody = body
        guard let (d, resp) = try? await URLSession.shared.data(for: r) else { return .failed }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 409 { return .keyChanged }
        guard (200..<300).contains(code) else { return .failed }
        return .sent(((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["ref"] as? String ?? "")
    }

    /// The person's own mail app with the sealed report (local-only: nothing goes through HolySteps' server).
    nonisolated static func mailURL(_ sealedText: String) -> URL? {
        var c = URLComponents()
        c.scheme = "mailto"; c.path = "support@holysteps.org"
        c.queryItems = [URLQueryItem(name: "subject", value: "HolySteps support report"), URLQueryItem(name: "body", value: sealedText)]
        return c.url
    }

    /// REVIEW 1.2 row 9: the support team can open a report, so it is not among the things HolySteps can't hand over.
    static let legalNote = "Because our support team can open it, a report you send could be produced in response to legal process during those 30 days."
    static let updateNeeded = "Share with support needs the latest HolySteps. Please update the app, then try again."
}

struct SupportReportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var features = true
    @State private var health = false
    @State private var note = ""
    @State private var busy = false
    @State private var result: String?
    @State private var qr: String?

    var body: some View {
        NavigationStack {
            ZStack {
                HSBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        T("Share with support").font(.hs(22, .bold)).foregroundStyle(HS.text)
                        T("This report is locked on this iPhone so only the HolySteps support team can open it. It goes from your own mail app; HolySteps' server never gets it.")
                            .font(.hs(13)).foregroundStyle(HS.textSecondary)
                        T(SupportReport.legalNote).font(.hs(12)).foregroundStyle(HS.textMuted)
                        T("Always included: app version, iPhone model, iOS version, language and recent problem codes.")
                            .font(.hs(12)).foregroundStyle(HS.textMuted)
                        Toggle(tr("Which features are on (backup, AI, safety circle)"), isOn: $features).font(.hs(14))
                        Toggle(tr("Health details (life stage)"), isOn: $health).font(.hs(14))
                        TextField(tr("What went wrong? (optional)"), text: $note, axis: .vertical).lineLimit(2...6).textFieldStyle(.roundedBorder)
                        GoldButton(title: busy ? "Sending…" : "Email it to support") { Task { await go(send: true) } }.disabled(busy)
                        Button(tr("Show as a QR code instead")) { Task { await go(send: false) } }.buttonStyle(.bordered).disabled(busy)
                        if let result { D(result).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                        if let qr { QRImage(text: qr, size: 260).frame(maxWidth: .infinity) }
                    }.padding(20)
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Close")) { dismiss() } } }
        }
    }

    private func go(send: Bool) async {
        busy = true; defer { busy = false }
        result = nil; qr = nil
        let key: SupportReport.Key
        switch await SupportReport.fetchKey() {
        case .ok(let k): key = k
        case .unpinned: result = tr(SupportReport.updateNeeded); return
        case .offline: result = tr("Couldn't reach HolySteps. Check your connection and try again."); return
        }
        guard let sealed = SupportReport.seal(SupportReport.report(includeFeatures: features, includeHealth: health, note: note), to: key) else {
            result = tr("Couldn't reach HolySteps. Check your connection and try again."); return
        }
        if !send { qr = sealed.qrText; return }
        // Local-only (the server no longer takes reports): the person's own mail app opens with the report, still sealed
        // so only the support team can open it. They see what is sent and choose to send it.
        if let url = SupportReport.mailURL(sealed.qrText) {
            await UIApplication.shared.open(url)
            result = tr("Your mail app opened with the sealed report. Send it to get an answer from support.")
        } else {
            result = tr("Email support@holysteps.org and paste the report shown as a QR code.")
            qr = sealed.qrText
        }
    }
}

/// The row under "Get help" in Profile.
struct SupportReportRow: View {
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            T("Share with support").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(RoundedRectangle(cornerRadius: 12).fill(HS.faith.opacity(0.16)))
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $open) { SupportReportSheet() }
    }
}
