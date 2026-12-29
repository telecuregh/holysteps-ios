import XCTest
@testable import HolySteps

/// "Free forever" says only what is free on iPhone, in the website's own words (holysteps.org "A lot is free for good"
/// and Android's FreeForever), and no plan claims something iPhone gives away (music samples, personal files, Bible listening).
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

    /// The Faith plan unlocks the full catalog. Keep both samples, personal files and free streams playable.
    @MainActor func testMusicAccessIsPerTrack() throws {
        let song = try XCTUnwrap(WorshipMusic.worship.first)
        let hymn = try XCTUnwrap(Hymn.all.first)
        let mine = MyTrack(id: UUID(), title: "Mine", bookmark: Data())
        let stream = try XCTUnwrap(URL(string: "https://example.org/audio"))
        let free = LibraryItem(id: "free", title: "", author: "", premium: false, url: stream)
        let premium = LibraryItem(id: "paid", title: "", author: "", premium: true, url: stream)
        for item in [song.item, hymn.item, mine.item, try XCTUnwrap(free.item)] {
            XCTAssertTrue(item.allowed(full: false), item.id)
        }
        let paid = WorshipMusic.all.dropFirst().map(\.item) + Hymn.all.dropFirst().map(\.item)
        for item in paid + [try XCTUnwrap(premium.item)] {
            XCTAssertFalse(item.allowed(full: false), item.id)
            XCTAssertTrue(item.allowed(full: true), item.id)
        }
        XCTAssertEqual(Feature.hymns.plans, [.faith])

        // No plan gate on navigation, the music picker, or the personal library.
        for f in ["Sources/Screens/FaithView.swift", "Sources/Screens/AppSearch.swift"] {
            let s = try source(f)
            XCTAssertFalse(s.contains("canUse(.hymns)") || s.contains("feature: .hymns") || s.contains("feature:.hymns"), f)
        }
        let music = try source("Sources/Music/MusicView.swift")
        // Only the catalog refresh, individual track rows and their plan sheet need the entitlement.
        for (start, end) in [("struct MusicView: View {", ".sheet(isPresented: $musicPlans)"),
                             ("private var gospel: some View {", "private func playHymns("),
                             ("private var own: some View {", "private var library: some View {")] {
            let from = try XCTUnwrap(music.range(of: start)).upperBound
            let to = try XCTUnwrap(music.range(of: end, range: from..<music.endIndex)).lowerBound
            let section = music[from..<to]
            XCTAssertFalse(section.contains("canUse(") || section.contains(".hymns") || section.contains("PlansView("), start)
        }
        XCTAssertTrue(music.contains("let locked = !item.allowed(full: access.canUse(.hymns))"))
    }

    /// Paid lists must not advertise the entire music category or Bible listening as paid.
    @MainActor func testNoPlanClaimsWhatIsFree() throws {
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
