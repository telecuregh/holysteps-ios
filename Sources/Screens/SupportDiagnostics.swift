import SwiftUI
import UIKit
import MessageUI

/// The last 20 problem codes this app ran into, with their times, kept sealed on this phone (owner, Dec 15: support
/// fixes problems without any data on HolySteps' servers). Codes only ("sermon_audio", "sub_http_503"): never text,
/// names, places or anything a person wrote. Nothing is sent; they appear only in the diagnostic summary.
enum ErrorCodes {
    static let key = "diag.errorCodes"
    static let limit = 20

    /// Pure (tested): a code as kept, lowercase letters, digits and underscores, at most 40.
    static func clean(_ code: String) -> String { FeatureUse.key(code) }

    /// Pure (tested): the ring after one more code (oldest dropped past the limit).
    static func appending(_ ring: [[String: Any]], code: String, at ms: Int64) -> [[String: Any]] {
        let c = clean(code)
        guard !c.isEmpty else { return ring }
        return Array((ring + [["c": c, "t": NSNumber(value: ms)]]).suffix(limit))
    }

    static func record(_ code: String) {
        guard !KidsMode.active else { return }
        let ring = UserDefaults.hs.array(forKey: key) as? [[String: Any]] ?? []
        UserDefaults.hs.set(appending(ring, code: code, at: Int64(Date().timeIntervalSince1970 * 1000)), forKey: key)
    }

    static var recent: [(code: String, at: Int64)] {
        (UserDefaults.hs.array(forKey: key) as? [[String: Any]] ?? []).compactMap { e in
            guard let c = e["c"] as? String else { return nil }
            return (c, (e["t"] as? NSNumber)?.int64Value ?? 0)
        }
    }
}

/// "Email support" and "Copy diagnostic summary" (Profile → Help → Get help). The summary is plain text the person sees
/// and can edit in their own Mail before sending; HolySteps sends nothing itself. It has no personal content: no
/// journal, cycle, prayers, names or places.
enum SupportDiagnostics {
    struct Fields {
        var appVersion = "", build = "", ios = "", model = "", language = ""
        var plans: [(name: String, endMs: Int64)] = []
        var storeVerified = false
        var serverCheck = ""             // "entitled", "not entitled", "no answer"
        var originalIds: [UInt64] = []
        var teen = false, kids = false
        var backupOn = false
        var lastBackupMs: Int64 = 0
        var encryption = ""
        var attest = ""
        var errors: [(code: String, at: Int64)] = []
        var server = ""
        var updateLocked = false
    }

    static func time(_ ms: Int64) -> String {
        guard ms > 0 else { return "-" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd HH:mm 'UTC'"
        return f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
    }

    /// Pure (tested): the summary's text, labels in English or Spanish, values as they are.
    static func format(_ f: Fields, spanish es: Bool) -> String {
        let yes = es ? "sí" : "yes", no = "no"
        func yn(_ b: Bool) -> String { b ? yes : no }
        var l: [String] = []
        l.append(es ? "--- Resumen de diagnóstico de HolySteps (puedes editarlo) ---" : "--- HolySteps diagnostic summary (you can edit it) ---")
        l.append((es ? "Versión de la app: " : "App version: ") + "\(f.appVersion) (\(f.build))")
        l.append("iOS: " + f.ios)
        l.append((es ? "Dispositivo: " : "Device: ") + f.model)
        l.append((es ? "Idioma: " : "Language: ") + f.language)
        let plans = f.plans.isEmpty ? (es ? "ninguno" : "none")
            : f.plans.map { "\($0.name) " + (es ? "hasta " : "until ") + time($0.endMs) }.joined(separator: ", ")
        l.append((es ? "Plan: " : "Plan: ") + plans)
        l.append((es ? "Verificado por el App Store: " : "Store verified: ") + yn(f.storeVerified))
        if !f.serverCheck.isEmpty { l.append((es ? "Comprobación del servidor: " : "Server check: ") + f.serverCheck) }
        if !f.originalIds.isEmpty {
            l.append((es ? "ID de transacción original del App Store: " : "App Store original transaction ID: ")
                     + f.originalIds.map(String.init).joined(separator: ", "))
        }
        if f.updateLocked { l.append(es ? "Esta versión debe actualizarse." : "This version must be updated.") }
        l.append((es ? "Modo Adolescente: " : "Teen Mode: ") + yn(f.teen))
        l.append((es ? "Perfil infantil: " : "Kids Profile: ") + yn(f.kids))
        l.append((es ? "Copia de seguridad: " : "Backup: ") + (f.backupOn ? (es ? "activada" : "on") : (es ? "desactivada" : "off"))
                 + (f.lastBackupMs > 0 ? ((es ? ", última " : ", last ") + time(f.lastBackupMs)) : ""))
        l.append((es ? "Cifrado: " : "Encryption: ") + f.encryption)
        l.append("App Attest: " + f.attest)
        l.append((es ? "Servidor: " : "Server: ") + f.server)
        l.append(es ? "Últimos códigos de error:" : "Recent error codes:")
        if f.errors.isEmpty { l.append(es ? "  ninguno" : "  none") }
        for e in f.errors.suffix(ErrorCodes.limit) { l.append("  \(time(e.at))  \(e.code)") }
        return l.joined(separator: "\n")
    }

    /// Reaches the remote config (no ids, no body) to say whether HolySteps' server answers from here.
    static func reachability() async -> String {
        var r = URLRequest(url: ConfigGate.url, timeoutInterval: 6)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        let start = Date()
        guard let (_, resp) = try? await URLSession(configuration: .ephemeral).data(for: r),
              let code = (resp as? HTTPURLResponse)?.statusCode else { return I18n.shared.spanish ? "sin conexión" : "not reachable" }
        PlanClock.observe(resp)
        return (I18n.shared.spanish ? "responde" : "reachable") + " (HTTP \(code), \(Int(Date().timeIntervalSince(start) * 1000)) ms)"
    }

    /// What this phone knows now.
    @MainActor static func fields() async -> Fields {
        let es = I18n.shared.spanish
        let account = AccountStore.shared, sk = StoreKitManager.shared
        var f = Fields()
        f.appVersion = ConfigGate.appVersion
        f.build = ConfigGate.buildNumber
        f.ios = AppTelemetry.osVersion
        f.model = HelpLinks.phoneType(machine: AppTelemetry.machine)
        f.language = I18n.shared.spanish ? "es" : "en"
        let i = account.gateInputs
        f.plans = Plan.allCases.filter { account.runningPlans.contains($0) }.map { ($0.rawValue, EntitlementGate.openUntil($0, i)) }
        f.storeVerified = !sk.entitlements.isEmpty
        f.originalIds = Array(Set(sk.entitlements.map(\.originalId).filter { $0 != 0 })).sorted()
        if !sk.entitlements.isEmpty {
            let denied = EntitlementGate.deniedProducts
            f.serverCheck = sk.entitlements.contains { denied.contains($0.productId) }
                ? (es ? "no pagado" : "not entitled") : (EntPass.current != nil ? (es ? "pagado" : "entitled") : (es ? "sin respuesta" : "no answer"))
        }
        f.updateLocked = ConfigGate.locked
        f.teen = TeenProfile.isTeen
        f.kids = KidsMode.active
        f.backupOn = Backup.code != nil
        f.lastBackupMs = Int64(UserDefaults.hs.double(forKey: "lastBackupAt") * 1000)
        f.encryption = SealedKeys.secureEnclaveWrapped
            ? (es ? "activado, Secure Enclave" : "on, Secure Enclave")
            : (es ? "activado, llavero solo de este dispositivo" : "on, Keychain (this device only)")
        if let a = Integrity.lastResult { f.attest = "\(a.result) (\(time(a.at)))" } else { f.attest = es ? "aún no usado" : "not used yet" }
        f.errors = ErrorCodes.recent
        f.server = await reachability()
        return f
    }

    @MainActor static func summary() async -> String { format(await fields(), spanish: I18n.shared.spanish) }
}

extension HelpLinks {
    /// mailto: fallback when Mail isn't set up: the same subject, room to write, then the summary.
    static func emailWithDiagnostics(_ summary: String, spanish: Bool) -> URL {
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = supportEmail
        c.queryItems = [URLQueryItem(name: "subject", value: spanish ? "Ayuda con HolySteps" : "HolySteps help"),
                        URLQueryItem(name: "body", value: "\n\n\n" + summary)]
        return c.url ?? URL(string: "mailto:" + supportEmail)!
    }
}

/// The person's own Mail, with the summary in the body (visible and editable).
struct SupportMailComposer: UIViewControllerRepresentable {
    let body: String
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: { dismiss() }) }
    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let vc = MFMailComposeViewController()
        vc.mailComposeDelegate = context.coordinator
        vc.setToRecipients([HelpLinks.supportEmail])
        vc.setSubject(I18n.shared.spanish ? "Ayuda con HolySteps" : "HolySteps help")
        vc.setMessageBody("\n\n\n" + body, isHTML: false)
        return vc
    }
    func updateUIViewController(_ vc: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let dismiss: () -> Void
        init(dismiss: @escaping () -> Void) { self.dismiss = dismiss }
        func mailComposeController(_ c: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            c.dismiss(animated: true); dismiss()
        }
    }
}

/// Profile → Help → Get help: "Email support" and "Copy diagnostic summary".
struct SupportMailRows: View {
    @State private var mailBody: String?
    @State private var busy = false
    @State private var copied = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 8) {
            Button { Task { await email() } } label: {
                SettingsRow(symbol: "envelope", title: "Email support",
                            value: HelpLinks.supportEmail + " · " + tr("A person reads every message"), hex: HS.goldEdgeHex)
            }
            .buttonStyle(.plain).disabled(busy)
            Button { Task { await copy() } } label: {
                SettingsRow(symbol: "doc.on.doc", title: "Copy diagnostic summary",
                            value: copied ? tr("Copied. Paste it into your email to support.") : tr("No personal content: no journal, cycle, prayers, names or places"),
                            hex: HS.goldEdgeHex)
            }
            .buttonStyle(.plain).disabled(busy)
        }
        .sheet(isPresented: Binding(get: { mailBody != nil }, set: { if !$0 { mailBody = nil } })) {
            if let b = mailBody { SupportMailComposer(body: b).ignoresSafeArea() }
        }
    }

    private func email() async {
        busy = true; defer { busy = false }
        let s = await SupportDiagnostics.summary()
        if MFMailComposeViewController.canSendMail() { mailBody = s }
        else { openURL(HelpLinks.emailWithDiagnostics(s, spanish: I18n.shared.spanish)) }
    }

    private func copy() async {
        busy = true; defer { busy = false }
        let s = await SupportDiagnostics.summary()
        // This phone only (no Universal Clipboard), gone after 10 minutes.
        UIPasteboard.general.setItems([["public.utf8-plain-text": s]],
                                      options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
        copied = true
    }
}
