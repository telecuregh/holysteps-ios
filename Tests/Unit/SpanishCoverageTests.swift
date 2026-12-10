import XCTest
@testable import HolySteps

/// Every line a person can see has Spanish (QA-ES-1). It reads the Swift sources the way tools/es_missing.py does:
/// tr("…"), T("…") and the components that pass a title/label/text straight to T() or tr(). Each interpolation is
/// probed as "7", and a line counts as translated exactly when the app's own table (I18n.Table) changes it, or has an
/// entry for it (some words read the same in Spanish). To fix a failure, add the line to Resources/ios_es_qa.json, or,
/// for a name that stays the same in Spanish, to `allowed` here and ALLOW in tools/es_missing.py.
final class SpanishCoverageTests: XCTestCase {

    /// Components whose title/label/text goes straight into T() or tr() (keep in step with COMPONENTS in the script).
    static let components = ["GoldButton", "HSSheet", "SectionHeader", "GhostButton", "ToolSection", "FreedomCard",
                             "ItalicAccent", "NightStat", "Scaffold", "PartnerCard", "NpButtonLabel", "ChoiceSheet",
                             "AppleHealthBadge", "ScanQRButton", "FreedomSmallAction", "TeenSectionTitle", "RingItem",
                             "NewParentsEntryCard", "InsightBubble", "PartnerBullet", "SmallChip", "NumberSheet"]

    /// Proper nouns and codes that read the same in Spanish.
    static let allowed: Set<String> = ["HolySteps", "Apple Health", "Health Connect", "iCloud", "Google", "Apple",
                                       "Face ID", "Touch ID", "Wi-Fi", "OK", "PIN", "A1c", "HbA1c", "PSA", "BMI", "HRV",
                                       "VO2 max", "Bluetooth", "GPS", "PDF", "Instagram", "TikTok", "WhatsApp", "Gmail",
                                       "QR", "YG-XXXX-XXXX"]

    private static func sourcesRoot() -> URL? {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while root.path != "/", !FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources").path) {
            root.deleteLastPathComponent()
        }
        return root.path == "/" ? nil : root
    }

    /// The literal that starts at `i` (just after its opening quote), with each interpolation as {X}; nil for a
    /// literal that runs past the line. Interpolations may hold their own strings and parentheses.
    static func literal(_ u: [UInt16], from start: Int) -> String? {
        let quote: UInt16 = 34, slash: UInt16 = 92, open: UInt16 = 40, close: UInt16 = 41, newline: UInt16 = 10
        var out: [UInt16] = [], i = start
        while i < u.count {
            let c = u[i]
            if c == quote { return String(decoding: out, as: UTF16.self) }
            if c == newline { return nil }
            if c == slash, i + 1 < u.count, u[i + 1] == open {
                var depth = 1
                i += 2
                while depth > 0, i < u.count {
                    if u[i] == quote {
                        i += 1
                        while i < u.count, u[i] != quote { i += u[i] == slash ? 2 : 1 }
                    } else if u[i] == open { depth += 1 } else if u[i] == close { depth -= 1 }
                    i += 1
                }
                out += Array("{X}".utf16)
                continue
            }
            if c == slash, i + 1 < u.count {
                switch u[i + 1] {
                case 110: out.append(newline)   // \n
                case 116: out.append(9)         // \t
                default: out.append(u[i + 1])
                }
                i += 2
                continue
            }
            out.append(c)
            i += 1
        }
        return nil
    }

    /// "{X} of {X}" as the table writes it: "{0} of {1}".
    static func keyed(_ s: String) -> String {
        var n = 0, out = "", rest = Substring(s)
        while let r = rest.range(of: "{X}") {
            out += String(rest[..<r.lowerBound]) + "{\(n)}"
            n += 1
            rest = rest[r.upperBound...]
        }
        return out + rest
    }

    func testEveryVisibleLineHasSpanish() throws {
        let root = try XCTUnwrap(Self.sourcesRoot(), "Could not locate the repo from \(#filePath)")
        let entries = I18n.spanishEntries()
        XCTAssertGreaterThan(entries.count, 20_000, "the Spanish table didn't load")
        let table = I18n.Table.parse(entries)
        let opener = try NSRegularExpression(pattern: #"(?<![A-Za-z_.])(?:tr|T)\(\s*"|\b(?:"#
            + Self.components.joined(separator: "|") + #")\((?:title|label|text):\s*""#)
        let threeLetters = try NSRegularExpression(pattern: "[A-Za-z]{3}")
        let dir = root.appendingPathComponent("Sources")
        var missing: [String] = []
        for path in try FileManager.default.subpathsOfDirectory(atPath: dir.path) where path.hasSuffix(".swift") {
            let src = try String(contentsOf: dir.appendingPathComponent(path), encoding: .utf8)
            let u = Array(src.utf16)
            for m in opener.matches(in: src, range: NSRange(location: 0, length: u.count)) {
                let end = m.range.location + m.range.length
                if end + 1 < u.count, u[end] == 34, u[end + 1] == 34 { continue }  // a multi-line literal
                guard let s = Self.literal(u, from: end) else { continue }
                let letters = s.replacingOccurrences(of: "{X}", with: "")
                if threeLetters.firstMatch(in: letters, range: NSRange(location: 0, length: (letters as NSString).length)) == nil { continue }
                if Self.allowed.contains(s.trimmingCharacters(in: .whitespaces)) { continue }
                let probe = s.replacingOccurrences(of: "{X}", with: "7")
                if table.translate(probe, depth: 0) != probe || entries[probe] != nil || entries[Self.keyed(s)] != nil { continue }
                let line = u[..<m.range.location].filter { $0 == 10 }.count + 1
                missing.append("Sources/\(path):\(line) \(s)")
            }
        }
        XCTAssertTrue(missing.isEmpty, "\(missing.count) line(s) show in English in Spanish mode:\n" + missing.sorted().joined(separator: "\n"))
    }

    func testTheScannerReadsInterpolationsWithStringsInside() {
        let src = #"tr("\(who.isEmpty ? tr("Someone") : who) entered your code.") + "x""#
        let u = Array(src.utf16)
        XCTAssertEqual(Self.literal(u, from: 4), "{X} entered your code.")
        XCTAssertEqual(Self.keyed("{X} of {X} km"), "{0} of {1} km")
    }

    func testSpanishFollowsTheGlossary() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_qa.json"))
        let table = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        for (en, es) in table {
            XCTAssertNil(es.range(of: "prueba gratuita", options: .caseInsensitive), en)
            XCTAssertNil(es.range(of: "trial", options: .caseInsensitive), en)
        }
        // Wording shared with Android stays word for word.
        XCTAssertEqual(table["Kick counter"], "Contador de patadas")
        XCTAssertEqual(table["Pregnancy mode"], "Modo embarazo")
    }

    /// Lines rebuilt as one template so Spanish can order the words; the English is unchanged.
    func testTemplatesKeepTheEnglish() throws {
        if I18n.shared.spanish { throw XCTSkip("checks the English lines") }
        XCTAssertEqual(NewParentCare.askLabel("Sam", "Bring a meal"), "Ask Sam to bring a meal ›")
        XCTAssertEqual(Feature.mensHealth.lockLabel, "🔒 Wellness plan")
    }

    func testTemplatesHaveSpanish() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_qa.json"))
        let table = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        XCTAssertEqual(table["Ask {0} to {1} ›"], "Pídele a {0} que te ayude a {1} ›")
        XCTAssertEqual(table["🔒 {0} plan"], "🔒 Plan {0}")
        XCTAssertEqual(table["Tell {0} you prayed"], "Dile a {0} que oraste")
    }
}
