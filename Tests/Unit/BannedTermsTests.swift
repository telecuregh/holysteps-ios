import XCTest
@testable import HolySteps

/// Owner rules and the Dec 8 decisions (DECISIONS.md, S8, S9, S11) that must not come back: no rival's trademark as
/// a name, "partner" (never husband or wife) outside Bible and sermon text, 18+ with health data kept apart from
/// "I agree", and Couple not sold in the iPhone app until two-seat delivery works.
final class BannedTermsTests: XCTestCase {
    /// Other companies' marks or terms the decisions retired, as names in the app's own text. A dictionary key
    /// ("Sleep stories": …) is an old name kept only so saved reminders and history still open the renamed screen.
    private static let banned: [(term: String, caseSensitive: Bool)] = [
        ("Sleep Stories", true), ("Bible sleep stories", false), ("Faith Companion", false), ("Celebrate Recovery", false),
        ("celebraterecovery", false), ("Fitness & Freshness", false), ("Fitness and Freshness", false), ("Best efforts", false),
        ("Friend streak", false), ("Heatmap", false), ("Segments", true), ("Kudos", false), ("Local Legend", false),
        ("Body Battery", false), ("Relative Effort", false), ("Year in Sport", false), ("Walk to Emmaus", false),
        ("Women's Health", true), ("Men's Health", true), ("WOMEN'S HEALTH", true), ("MEN'S HEALTH", true),
        ("Calm Sessions", false), ("Faith & Calm", false),
    ]

    private static func sourcesRoot() -> URL? {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while root.path != "/", !FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources").path) {
            root.deleteLastPathComponent()
        }
        return root.path == "/" ? nil : root
    }

    /// Every string literal in the shipped Swift (app, watch, widgets), with where it is; comment lines are skipped,
    /// and so are dictionary keys.
    private static func literals() throws -> [(file: String, line: Int, text: String)] {
        let root = try XCTUnwrap(sourcesRoot(), "Could not locate the repo from \(#filePath)")
        let literal = try NSRegularExpression(pattern: #""(?:[^"\\\n]|\\.)*""#)
        var out: [(String, Int, String)] = []
        for folder in ["Sources", "Watch", "Widget"] {
            let dir = root.appendingPathComponent(folder)
            for path in try FileManager.default.subpathsOfDirectory(atPath: dir.path) where path.hasSuffix(".swift") {
                let text = try String(contentsOf: dir.appendingPathComponent(path), encoding: .utf8)
                for (n, line) in text.components(separatedBy: "\n").enumerated() {
                    if line.trimmingCharacters(in: .whitespaces).hasPrefix("//") { continue }
                    let ns = line as NSString
                    for m in literal.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
                        let end = m.range.location + m.range.length
                        let after = end < ns.length ? ns.substring(with: NSRange(location: end, length: 1)) : ""
                        if after == ":" { continue }
                        out.append(("\(folder)/\(path)", n + 1, ns.substring(with: m.range)))
                    }
                }
            }
        }
        return out
    }

    func testNoRivalTrademarksAsNames() throws {
        let all = try Self.literals()
        XCTAssertGreaterThan(all.count, 1000)
        // A source's own name is fine (a US government office cited for a health fact).
        for (file, line, text) in all where !text.contains("Office on Women's Health") {
            for b in Self.banned {
                let hit = b.caseSensitive ? text.contains(b.term) : text.range(of: b.term, options: .caseInsensitive) != nil
                if hit { XCTFail("\(file):\(line) uses \"\(b.term)\": \(text.prefix(120))") }
            }
        }
        // The renamed screens, as people see them.
        for gender in ["female", "male", ""] {
            let titles = AppFeature.all(gender: gender).map(\.title)
            XCTAssertTrue(titles.contains("Bedtime stories"))
            XCTAssertFalse(titles.contains("Sleep stories"))
        }
        XCTAssertEqual(AppFeature.renamed("Sleep stories"), "Bedtime stories")
        XCTAssertEqual(HabitTemplate.friendStreak.title, "Two by Two")
        XCTAssertTrue(Explainers.all.contains { $0.title == "Faith Chat" })
        for kind in FreedomKind.allCases {
            for h in Freedom.profile(kind).helplines {
                XCTAssertFalse((h.name + h.detail + (h.web ?? "")).lowercased().contains("celebrate"), h.name)
            }
        }
    }

    /// "Partner", never husband or wife, outside Bible and sermon text (the KJV season walks and the saints' lives keep
    /// their own words; search keywords aren't shown).
    func testPartnerNotHusbandOrWife() throws {
        // TeenMode.swift: Teen Mode's filter words (adult sermons and searches it hides), never shown.
        let allowed = ["Sources/Screens/SeasonWalks.swift", "Sources/Screens/TraditionPractice.swift", "Sources/Screens/AppSearch.swift",
                       "Sources/Core/TeenMode.swift"]
        let word = try NSRegularExpression(pattern: #"\b(husband|husbands|wife|wives|esposo|esposa)\b"#, options: [.caseInsensitive])
        for (file, line, text) in try Self.literals() where !allowed.contains(file) {
            if word.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil {
                XCTFail("\(file):\(line) says husband or wife: \(text.prefix(120))")
            }
        }
    }

    /// 18+, and health data apart from accepting the Terms (S9; MHMDA: agreeing to general terms isn't consent).
    func testLegalIsAdultsOnlyAndHealthConsentIsSeparate() {
        XCTAssertTrue(Legal.agreeLine.contains("at least 18"))
        XCTAssertFalse(Legal.agreeLine.contains("13"))
        XCTAssertFalse(Legal.agreeLine.lowercased().contains("health"))
        XCTAssertTrue(Legal.healthDataNote.contains("separately"))
        XCTAssertNotEqual(Legal.version, "2026-12-04.1")   // everyone accepts the new text again
        XCTAssertEqual(Legal.termsURL.absoluteString, "https://holysteps.org/terms")
        XCTAssertEqual(Legal.privacyURL.absoluteString, "https://holysteps.org/privacy")
    }

    /// Couple (Faith, Cycle and Wellness for two) isn't sold in the iPhone app until two-seat delivery is tested, but
    /// a Couple someone already has is still recognized and restored.
    @MainActor func testCoupleIsNotSoldOnIPhone() async {
        XCTAssertFalse(StoreKitManager.coupleForSale)
        XCTAssertFalse(StoreKitManager.forSaleInApp("couple_yearly"))
        for id in ["complete_yearly", "family_yearly", "faith_monthly"] { XCTAssertTrue(StoreKitManager.forSaleInApp(id), id) }
        XCTAssertEqual(StoreKitManager.itemId(forProductId: "com.holysteps.app.unified.couple.yearly"), "couple_yearly")
        XCTAssertEqual(StoreKitManager.itemId(forProductId: "com.holysteps.app.couple.yearly"), "couple_yearly")
        if case .failed = await StoreKitManager.shared.purchase("couple_yearly", present: { _ in XCTFail("Unexpected payment sheet"); return .userCancelled }) {} else { XCTFail("Couple was offered for purchase") }
        XCTAssertEqual(Set(StorePrices.defaults.first { $0.id == "couple_yearly" }?.plans ?? []), ["faith", "cycle", "wellness"])
    }
}
