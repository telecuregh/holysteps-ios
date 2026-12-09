import SwiftUI
import CryptoKit
import UIKit

/// "Share with support" (owner plan, Dec 9 2026; CONTRACT Requests "[ios] Support report"). Only when the person chooses:
/// a short report (app version, device model, iOS, language, which features are on, recent problem codes, and whatever
/// they tick) is end-to-end encrypted to HolySteps support's public key on this phone, then either sent to the server,
/// which can't read it and deletes it within 30 days, or shown as a QR code for support to scan. The admin console
/// opens it in the browser with the support private key, which is never on the server. No health details unless ticked.
///
/// Format (v1): the support key is P-256, `GET /holysteps/api/support/key` → `{kid, pub}` (pub = base64 of the 65-byte
/// uncompressed point). The phone makes an ephemeral P-256 key; key = HMAC-SHA256(key: SHA-256("holysteps-support-v1|"
/// ‖ ECDH shared secret), message: "support|{kid}|{epk}"); box = PairCrypto seal ("HSV" 1 ‖ nonce ‖ ct ‖ tag) of the JSON
/// with AAD "holysteps-support-v1". Sent as `POST /holysteps/api/support/report {v:1, kid, epk, box}` with no sign-in
/// → `{ref}` (a short reference to read out). QR text: `HSSUP1.{kid}.{epk}.{box}`.
enum SupportReport {
    struct Key: Equatable { let kid: String; let pub: P256.KeyAgreement.PublicKey
        static func == (a: Key, b: Key) -> Bool { a.kid == b.kid && a.pub.rawRepresentation == b.pub.rawRepresentation } }
    struct Sealed: Equatable { let kid, epk, box: String
        var qrText: String { "HSSUP1.\(kid).\(epk).\(box)" }
        var body: [String: Any] { ["v": 1, "kid": kid, "epk": epk, "box": box] }
    }
    static let context = "holysteps-support-v1"
    private static let api = AppLinks.site + "/holysteps/api/support"

    nonisolated static func key(shared: Data, kid: String, epk: String) -> SymmetricKey {
        let root = Data(SHA256.hash(data: Data("holysteps-support-v1|".utf8) + shared))
        return SymmetricKey(data: Data(HMAC<SHA256>.authenticationCode(for: Data("support|\(kid)|\(epk)".utf8), using: SymmetricKey(data: root))))
    }

    /// Seals [report] to the support key (a fresh ephemeral key each time).
    nonisolated static func seal(_ report: [String: Any], to k: Key, ephemeral: P256.KeyAgreement.PrivateKey = .init()) -> Sealed? {
        let epk = SGCrypto.publicKeyB64(ephemeral)
        guard let shared = try? ephemeral.sharedSecretFromKeyAgreement(with: k.pub) else { return nil }
        let sk = key(shared: shared.withUnsafeBytes { Data($0) }, kid: k.kid, epk: epk)
        guard let box = PairCrypto.seal(sk, report, context: context) else { return nil }
        return Sealed(kid: k.kid, epk: epk, box: box)
    }

    /// What support needs to help, with nothing personal unless the person ticked it.
    @MainActor static func report(includeFeatures: Bool, includeHealth: Bool, note: String) -> [String: Any] {
        let d = UserDefaults.standard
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

    static func fetchKey() async -> Key? {
        guard let url = URL(string: api + "/key"), let (d, resp) = try? await URLSession.shared.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let kid = j["kid"] as? String, let pub = (j["pub"] as? String).flatMap(SGCrypto.publicKey) else { return nil }
        return Key(kid: kid, pub: pub)
    }

    /// Sends the sealed report with no sign-in. Returns the reference to read out, or nil.
    static func send(_ s: Sealed) async -> String? {
        guard let url = URL(string: api + "/report"), let body = try? JSONSerialization.data(withJSONObject: s.body) else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.httpBody = body
        guard let (d, resp) = try? await URLSession.shared.data(for: r), (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0) else { return nil }
        return ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["ref"] as? String ?? ""
    }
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
                        T("This report is locked on this iPhone so only the HolySteps support team can open it. Our server can't read it and deletes it within 30 days.")
                            .font(.hs(13)).foregroundStyle(HS.textSecondary)
                        T("Always included: app version, iPhone model, iOS version, language and recent problem codes.")
                            .font(.hs(12)).foregroundStyle(HS.textMuted)
                        Toggle(tr("Which features are on (backup, AI, safety circle)"), isOn: $features).font(.hs(14))
                        Toggle(tr("Health details (life stage)"), isOn: $health).font(.hs(14))
                        TextField(tr("What went wrong? (optional)"), text: $note, axis: .vertical).lineLimit(2...6).textFieldStyle(.roundedBorder)
                        GoldButton(title: busy ? "Sending…" : "Send to support") { Task { await go(send: true) } }.disabled(busy)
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
        guard let key = await SupportReport.fetchKey(),
              let sealed = SupportReport.seal(SupportReport.report(includeFeatures: features, includeHealth: health, note: note), to: key) else {
            result = tr("Couldn't reach HolySteps. Check your connection and try again."); return
        }
        if !send { qr = sealed.qrText; return }
        if let ref = await SupportReport.send(sealed) {
            result = ref.isEmpty ? tr("Sent. Thank you.") : tr("Sent. Your reference is {0}.").replacingOccurrences(of: "{0}", with: ref)
        } else { result = tr("Couldn't reach HolySteps. Check your connection and try again.") }
    }
}

/// The row under "Calling HolySteps support?" in Profile.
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
