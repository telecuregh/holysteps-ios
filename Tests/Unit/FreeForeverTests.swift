import XCTest
@testable import HolySteps

/// "Free forever" says only what is free on iPhone, in the website's own words (holysteps.org "A lot is free for good"
/// and Android's FreeForever), and no plan claims something iPhone gives away (worship songs, Bible listening).
final class FreeForeverTests: XCTestCase {
    private static let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    private static var repoRoot: URL { testsDir.deletingLastPathComponent().deletingLastPathComponent() }
    private func source(_ relative: String) throws -> String {
        try String(contentsOf: Self.repoRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    /// holysteps.org's list, item by item (public-site holysteps.html, id="freeForever").
    private static let website = ["Steps and walks with stats by week, month and year", "Map sharing that hides your home",
                                  "The Faith in Fitness setting", "The whole Bible to read and listen to with highlights and notes",
                                  "A recorded sermon every week", "The daily verse and the daily devotional's Scripture and prayer",
                                  "Reading the prayer wall", "Scripture Duels", "Period tracking", "Baby safety guidance",
                                  "Freedom support", "The safety circle with SOS", "Your data export"]

    func testSameItemsAsTheWebsite() {
        let shown: [String] = FreeForever.items(faith: true).map { (s: String) -> String in String(s.prefix(1)).uppercased() + String(s.dropFirst()) }
        XCTAssertEqual(shown, Self.website)
    }

    func testTheSentenceInEachMode() {
        XCTAssertEqual(FreeForever.sentence(faith: true),
                       "Free forever: steps and walks with stats by week, month and year; map sharing that hides your home; the Faith in Fitness setting; the whole Bible to read and listen to with highlights and notes; a recorded sermon every week; the daily verse and the daily devotional's Scripture and prayer; reading the prayer wall; Scripture Duels; period tracking; baby safety guidance; Freedom support; the safety circle with SOS; and your data export.")
        XCTAssertEqual(FreeForever.sentence(faith: false),
                       "Free forever: steps and walks with stats by week, month and year; map sharing that hides your home; period tracking; baby safety guidance; Freedom support; the safety circle with SOS; and your data export.")
        let wellness = FreeForever.sentence(faith: false).lowercased()
        for w in ["bible", "sermon", "faith", "prayer", "scripture", "devotional", "verse"] { XCTAssertFalse(wellness.contains(w), w) }
    }

    func testEachSentenceHasSpanish() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_cx.json"))
        let es = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        for faith in [true, false] {
            let s = try XCTUnwrap(es[FreeForever.sentence(faith: faith)], "faith: \(faith)")
            XCTAssertTrue(s.hasPrefix("Gratis para siempre: pasos y caminatas"))
            XCTAssertTrue(s.hasSuffix("y la exportación de tus datos."))
        }
        XCTAssertNotNil(es["Groups and circles come with any plan; your church with Complete."])
    }

    /// Each item is free in the iPhone's own rules.
    func testEveryItemIsFreeOnIPhone() throws {
        XCTAssertTrue(Feature.bibleAudio.freeLikeBibleApps, "listening to the Bible")
        XCTAssertTrue(Feature.bibleNotes.freeLikeBibleApps, "highlights and notes")
        XCTAssertTrue(try source("Sources/Screens/WalkStats.swift").contains("let sel = p == period, locked = false"), "week, month and year stats")
        for f in ["Sources/Screens/WalkShare.swift", "Sources/Screens/SafetyCircle.swift", "Sources/Screens/Duels.swift",
                  "Sources/Screens/CommunityWall.swift", "Sources/Screens/FreedomView.swift"] {
            XCTAssertFalse(try source(f).contains("canUse("), "\(f) has a plan gate")
        }
        XCTAssertTrue(try source("Sources/Screens/BabyGuide.swift").contains("free for everyone"))
    }

    /// Worship songs, hymns and your own music aren't locked on iPhone, so no plan or "the paid plans add" list claims them,
    /// and listening to the Bible (free) isn't listed as paid either.
    @MainActor func testNoPlanClaimsWhatIsFree() throws {
        for f in ["Sources/Music/MusicView.swift", "Sources/Screens/FaithView.swift", "Sources/Screens/AppSearch.swift"] {
            let s = try source(f)
            XCTAssertFalse(s.contains("canUse(.hymns)") || s.contains("feature: .hymns"), f)
        }
        let paid = Plan.allCases.flatMap(\.features) + Plan.everyPlanPerks + FreeWeekPanel.adds
        for line in paid {
            let l = line.lowercased()
            XCTAssertFalse(l.contains("hymn") || l.contains("worship song") || l.contains("your own music"), line)
            XCTAssertFalse(l.contains("listen to any bible chapter"), line)
        }
        let plans = try source("Sources/Account/PlansView.swift")
        XCTAssertTrue(plans.contains("T(FreeForever.sentence(faith: ContentMode.isFaith))"))
        XCTAssertFalse(plans.contains("worship songs, Scripture duels"))
    }
}
