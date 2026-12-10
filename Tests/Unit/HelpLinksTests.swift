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
        XCTAssertTrue(profile.contains("HelpLinks.email"))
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

    /// A report has no contact on it, so the reply path is said right after sending, in both languages.
    func testSentReportSaysHowToGetAnAnswer() throws {
        let src = try source("Sources/Screens/SupportReport.swift")
        let withRef = "Sent. Your reference is {0}. This report has no name or contact on it, so we can't reply to it. To get an answer, email support@holysteps.org and include {0}."
        XCTAssertTrue(src.contains(withRef))
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_cx.json"))
        let es = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        let spanish = try XCTUnwrap(es[withRef])
        XCTAssertEqual(spanish.components(separatedBy: "{0}").count, 3)
        // Through the app's own table, the reference lands in both places.
        let table = I18n.Table.parse(I18n.spanishEntries())
        let shown = table.translate(withRef, depth: 0).replacingOccurrences(of: "{0}", with: "K7Q2")
        XCTAssertTrue(shown.hasPrefix("Enviado. Tu referencia es K7Q2."), shown)
        XCTAssertTrue(shown.hasSuffix("e incluye K7Q2."), shown)
        for k in ["Get help", "Help center", "Email support", "Talking with HolySteps support?", "A person reads every message",
                  "Answers to common questions", "Give this code to the person helping you:"] {
            XCTAssertNotNil(es[k], k)
        }
    }
}
