import XCTest
@testable import HolySteps

/// Profile › Help › Get help: the help center and an email to support (the address the website uses), no phone wording
/// anywhere, and a sent report says how to get a reply.
final class HelpLinksTests: XCTestCase {
    private static let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    private static var repoRoot: URL { testsDir.deletingLastPathComponent().deletingLastPathComponent() }
    private func source(_ relative: String) throws -> String {
        try String(contentsOf: Self.repoRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    func testHelpCenterAndSupportAddress() {
        XCTAssertEqual(HelpLinks.helpCenter.absoluteString, "https://holysteps.org/support")
        XCTAssertEqual(HelpLinks.supportEmail, "support@holysteps.org")
    }

    func testEmailCarriesOnlyTheAppVersionAndPhoneType() throws {
        let url: URL = HelpLinks.emailURL(appVersion: "1.4 (52)", phone: "iPhone 15 Pro", spanish: false)
        XCTAssertEqual(url.scheme, "mailto")
        let c = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(c.path, "support@holysteps.org")
        let items: [String: String] = Dictionary(uniqueKeysWithValues: (c.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(Set(items.keys), ["subject", "body"])
        XCTAssertEqual(items["subject"], "HolySteps help")
        let body = try XCTUnwrap(items["body"])
        XCTAssertTrue(body.hasPrefix("\n\n\n"), "room to write first")
        XCTAssertTrue(body.contains("App version: 1.4 (52)"))
        XCTAssertTrue(body.contains("Phone: iPhone 15 Pro"))
        XCTAssertEqual(body.components(separatedBy: "\n").filter { !$0.isEmpty }.count, 2, "version and phone, nothing else")
    }

    func testEmailInSpanish() throws {
        let url: URL = HelpLinks.emailURL(appVersion: "1.4 (52)", phone: "iPhone16,1", spanish: true)
        let c = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let items: [String: String] = Dictionary(uniqueKeysWithValues: (c.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(items["subject"], "Ayuda con HolySteps")
        XCTAssertTrue(items["body"]?.contains("Versión de la app: 1.4 (52)") == true)
        XCTAssertTrue(items["body"]?.contains("Teléfono: iPhone16,1") == true)
    }

    func testPhoneTypeInWords() {
        XCTAssertEqual(HelpLinks.phoneType(machine: "iPhone17,1"), "iPhone 16 Pro")
        XCTAssertEqual(HelpLinks.phoneType(machine: "iPhone99,9"), "iPhone99,9")
    }

    /// No call wording or numbers: HolySteps has no phone line.
    func testNoPhoneSupportWording() throws {
        let profile = try source("Sources/Screens/ProfileView.swift")
        let code = try source("Sources/Screens/SupportCode.swift")
        for s in [profile, code] {
            XCTAssertFalse(s.contains("\"Calling HolySteps support?\""))
            XCTAssertFalse(s.contains("On a call with HolySteps"))
            XCTAssertFalse(s.contains("tel:"))
        }
        XCTAssertTrue(profile.contains("group(\"Get help\")"))
        XCTAssertTrue(profile.contains("HelpLinks.helpCenter"))
        XCTAssertTrue(profile.contains("SupportMailRows()"), "Email support, with the diagnostic summary")
        // Get help comes first on the Help tab.
        let help = try XCTUnwrap(profile.range(of: "if profileTab == 3 {"))
        let rest = profile[help.upperBound...]
        let get = try XCTUnwrap(rest.range(of: "group(\"Get help\")"))
        let about = try XCTUnwrap(rest.range(of: "group(\"About\")"))
        XCTAssertLessThan(get.lowerBound, about.lowerBound)
        let lines = [HelpLinks.emailURL(appVersion: "1.0", phone: "iPhone", spanish: false).absoluteString,
                     "Writing to HolySteps support? Get a one-time code to include, so we know it's really you."]
        for l in lines {
            let ns = l as NSString
            XCTAssertNil(NoHotlineTests.hotline.firstMatch(in: l, range: NSRange(location: 0, length: ns.length)), l)
        }
    }

    /// Local-only: a report goes from the person's own mail app (HolySteps' server no longer takes reports), and the
    /// screen says so right after, in both languages.
    func testSentReportSaysHowToGetAnAnswer() throws {
        let src = try source("Sources/Screens/SupportReport.swift")
        let opened = "Your mail app opened with the sealed report. Send it to get an answer from support."
        XCTAssertTrue(src.contains(opened))
        XCTAssertTrue(src.contains("c.scheme = \"mailto\"; c.path = \"support@holysteps.org\""))
        XCTAssertFalse(src.contains("await SupportReport.send(sealed)"), "no report goes through HolySteps' server")
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_cx.json"))
        let es = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        let table = I18n.Table.parse(I18n.spanishEntries())
        XCTAssertTrue(table.translate(opened, depth: 0).hasPrefix("Tu app de correo"), table.translate(opened, depth: 0))
        for k in ["Get help", "Help center", "Email support", "Talking with HolySteps support?", "A person reads every message",
                  "Answers to common questions", "Give this code to the person helping you:"] {
            XCTAssertNotNil(es[k], k)
        }
    }
}

/// Owner, Dec 15: support helps without stored data. The summary is visible and editable in the person's own Mail and
/// carries no personal content; error codes are kept sealed, 20 at most, codes only.
final class SupportDiagnosticsTests: XCTestCase {
    func testErrorCodesKeepTheLast20CodesOnly() {
        var ring: [[String: Any]] = []
        for i in 0..<25 { ring = ErrorCodes.appending(ring, code: "Relay put \(i): Ama's group", at: Int64(i)) }
        XCTAssertEqual(ring.count, 20)
        XCTAssertEqual(ring.first?["c"] as? String, "relay_put_5_ama_s_group")
        XCTAssertEqual(ErrorCodes.clean("sub_http_503"), "sub_http_503")
        XCTAssertTrue(ErrorCodes.appending([], code: "  ", at: 1).isEmpty)
        let d = UserDefaults.hs, before = d.object(forKey: ErrorCodes.key)
        defer { d.set(before, forKey: ErrorCodes.key) }
        ErrorCodes.record("test_code")
        XCTAssertEqual(ErrorCodes.recent.last?.code, "test_code")
        XCTAssertNil(UserDefaults.standard.object(forKey: ErrorCodes.key), "sealed, not plain")
    }

    func testSummaryHasTheDiagnosticsAndNothingPersonal() {
        var f = SupportDiagnostics.Fields()
        f.appVersion = "1.4.12"; f.build = "412"; f.ios = "18.2"; f.model = "iPhone 16 Pro"; f.language = "en"
        f.plans = [("faith", 1_800_000_000_000)]; f.storeVerified = true; f.serverCheck = "entitled"
        f.originalIds = [2000000123456789]; f.backupOn = true; f.lastBackupMs = 1_700_000_000_000
        f.encryption = "on, Secure Enclave"; f.attest = "ok"; f.server = "reachable (HTTP 200, 120 ms)"
        f.errors = [("sermon_audio", 1_700_000_000_000)]
        let s = SupportDiagnostics.format(f, spanish: false)
        for line in ["App version: 1.4.12 (412)", "iOS: 18.2", "Device: iPhone 16 Pro", "Language: en",
                     "Plan: faith until 2027-01-15", "Store verified: yes", "App Store original transaction ID: 2000000123456789",
                     "Teen Mode: no", "Kids Profile: no", "Backup: on, last 2023-11-14", "Encryption: on, Secure Enclave",
                     "App Attest: ok", "Server: reachable", "sermon_audio"] {
            XCTAssertTrue(s.contains(line), line)
        }
        let es = SupportDiagnostics.format(f, spanish: true)
        XCTAssertTrue(es.contains("Versión de la app: 1.4.12 (412)"))
        XCTAssertTrue(es.contains("Verificado por el App Store: sí"))
        // What the summary is built from never reads personal content.
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        root.deleteLastPathComponent(); root.deleteLastPathComponent()
        let src = (try? String(contentsOf: root.appendingPathComponent("Sources/Screens/SupportDiagnostics.swift"), encoding: .utf8)) ?? ""
        let fields = src.components(separatedBy: "static func fields()").last ?? ""
        for bad in ["journal", "prayers", "cycleLog", "\"name\"", "location", "Profile.lifeStage", "gender"] {
            XCTAssertFalse(fields.components(separatedBy: "static func summary()").first!.contains(bad), bad)
        }
        XCTAssertFalse(src.contains("URLSession.shared.upload"), "HolySteps sends nothing itself")
        XCTAssertTrue(src.contains("MFMailComposeViewController.canSendMail()"))
        XCTAssertTrue(src.contains("HelpLinks.emailWithDiagnostics"))
    }

    func testMailtoFallbackCarriesTheSummary() throws {
        let url = HelpLinks.emailWithDiagnostics("App version: 1.4.12 (412)", spanish: false)
        let c = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(c.path, "support@holysteps.org")
        XCTAssertTrue(c.queryItems?.first { $0.name == "body" }?.value?.contains("App version: 1.4.12 (412)") == true)
        let table = I18n.Table.parse(I18n.spanishEntries())
        XCTAssertEqual(table.translate("Copy diagnostic summary", depth: 0), "Copiar resumen de diagnóstico")
    }
}
