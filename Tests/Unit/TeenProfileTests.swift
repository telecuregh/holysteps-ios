import XCTest
@testable import HolySteps

/// Teen Mode's content profile (teen-13plus.md §4A): every screen it hides is unreachable for a teen, by every path:
/// the screen itself (TeenGuard), search, links, Siri shortcuts and tapped reminders. Adults keep everything.
final class TeenProfileTests: XCTestCase {
    private let keys = [AgeGate.bandKey, AgeGate.checkedKey, AgeGate.sourceKey, AgeGate.blockedUntilKey, TeenServer.sentKey,
                        "lifeStage", "cycleGoal", "aiBirthYear", "aiAgeConfirmed", "signsSex"]
    private var saved: [String: Any] = [:]

    override func setUp() {
        super.setUp()
        for k in keys { if let v = UserDefaults.hs.object(forKey: k) { saved[k] = v } }
    }
    override func tearDown() {
        for k in keys { UserDefaults.hs.removeObject(forKey: k) }
        for (k, v) in saved { UserDefaults.hs.set(v, forKey: k) }
        super.tearDown()
    }

    private static func sourcesRoot() -> URL? {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while root.path != "/", !FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources").path) {
            root.deleteLastPathComponent()
        }
        return root.path == "/" ? nil : root
    }

    private static func allSources() throws -> String {
        let root = try XCTUnwrap(sourcesRoot())
        let dir = root.appendingPathComponent("Sources")
        var all = ""
        for path in try FileManager.default.subpathsOfDirectory(atPath: dir.path) where path.hasSuffix(".swift") {
            all += try String(contentsOf: dir.appendingPathComponent(path), encoding: .utf8) + "\n"
        }
        return all
    }

    /// Every hidden screen exists and carries the guard at the top of its body, so no card, link or shortcut can draw it.
    func testEveryHiddenScreenCarriesTheGuard() throws {
        let src = try Self.allSources()
        XCTAssertGreaterThan(TeenProfile.hiddenScreens.count, 40)
        for name in TeenProfile.hiddenScreens.keys.sorted() {
            let guarded = "TeenGuard(screen: \"\(name)\") { teenGuardedBody }"
            // The age question must finish its teen welcome after recording the band.
            // Only that view can precede the guard. No account form or consent is exempt.
            let body = name == "AccountScreen"
                ? "if let pending, checkingAge { AgeGateView { advance(pending) } } else { \(guarded) }"
                : guarded
            let declaration = try XCTUnwrap(src.range(of: "struct \(name): View {"), name)
            let end = try XCTUnwrap(src.range(of: "\n}", range: declaration.upperBound..<src.endIndex), name)
            let view = src[declaration.upperBound..<end.lowerBound].split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            let start = try XCTUnwrap(view.range(of: "var body: some View { "), name)
            XCTAssertTrue(view[start.upperBound...].hasPrefix("\(body) }"), "\(name) has no TeenGuard")
            if name == "AccountScreen" {
                // Recheck the band before a pending sign-in or signup can resume.
                XCTAssertTrue(view.contains("private func advance(_ action: Mode) { checkingAge = false guard !TeenProfile.isTeen, !AgeGate.blocked else {"))
                XCTAssertTrue(view.contains("onEntryDone?(false) return }"))
            }
        }
        // Every guard in the sources names a screen on the list (no stray, unlisted guard).
        let re = try NSRegularExpression(pattern: #"TeenGuard\(screen: "([A-Za-z]+)"\)"#)
        let ns = src as NSString
        for m in re.matches(in: src, range: NSRange(location: 0, length: ns.length)) {
            XCTAssertNotNil(TeenProfile.hiddenScreens[ns.substring(with: m.range(at: 1))])
        }
    }

    /// The guard's decision: hidden for a teen, shown for an adult.
    func testHiddenScreensAreUnreachableForTeensOnly() {
        for name in TeenProfile.hiddenScreens.keys {
            XCTAssertTrue(TeenProfile.hides(screen: name, teen: true), name)
            XCTAssertFalse(TeenProfile.hides(screen: name, teen: false), name)
        }
        for name in ["BibleReaderView", "PrayerWalkView", "TeenCycleView", "SleepView"] {
            XCTAssertFalse(TeenProfile.hides(screen: name, teen: true), name)
        }
        // §4A's must-haves are all on the list.
        for name in ["PrayerWallView", "LeaguesView", "DuelsView", "LiveRoomsView", "CycleCirclesView", "FaithCoachView", "AdaptiveCoachView",
                     "SafetyCircleView", "PartnerCoachingView", "SupportHerCycleView", "VitalityView", "PregnancyToolsView", "PostpartumView",
                     "BabyView", "KidsProfilesView", "TemperatureView", "MoodCheckView", "FastingView", "ReferralView", "AccountScreen",
                     "BirthControlCard", "FertilitySignsCard", "WomensCycleView", "MensWellnessView", "JoinInviteView", "CommunityView"] {
            XCTAssertNotNil(TeenProfile.hiddenScreens[name], name)
        }
    }

    /// Search: none of the hidden titles is listed for a teen, the teen screens are, and adults keep the full list.
    func testSearchListsNoHiddenScreenForTeens() {
        for gender in ["female", "male", ""] {
            let teen = AppFeature.all(gender: gender, teen: true).map(\.title)
            for hidden in TeenProfile.hiddenFeatures { XCTAssertFalse(teen.contains(hidden), "\(hidden) is searchable in Teen Mode") }
            for t in ["Grace for Teens", "Walk & Pray", "Phone Fast", "Youth group code", "Teen Body & Mind", "Share with a parent"] {
                XCTAssertTrue(teen.contains(t), t)
            }
            XCTAssertEqual(teen.contains("My Cycle"), gender == "female")
            XCTAssertEqual(Set(teen).count, teen.count, "duplicate titles")
            let adult = AppFeature.all(gender: gender, teen: false).map(\.title)
            XCTAssertTrue(adult.contains("Prayer Wall"))
            XCTAssertFalse(adult.contains("Grace for Teens"))
        }
    }

    /// Every search title is decided for Teen Mode: either hidden, or on this list of screens a teen may open. A new
    /// screen has to be added to one or the other.
    func testEverySearchTitleIsClassified() {
        // The unconfigured adult profile points to the same fourth tab as Men and Cycle.
        XCTAssertTrue(AppFeature.all(gender: "", teen: false).contains { $0.title == "Wellness" })
        XCTAssertFalse(AppFeature.all(gender: "", teen: true).contains { $0.title == "Wellness" })
        XCTAssertFalse(TeenProfile.allows(feature: "Wellness", teen: true))
        let allowed: Set<String> = [
            "Read the Bible", "Bible studies", "Bible stories for hard days", "Other ancient writings", "Highlights and notes",
            "Bible Reading Plan", "Devotional Plans", "Bible Quiz", "Prayer List", "Faith Journal", "Prayer Log", "This week's sermon",
            "True stories", "Pray about…", "Sermon notes", "Your practice", "Form Coach", "Strength log", "Mind tracks", "Journeys",
            "Morning light", "My reminders", "Wellness helper", "Life & Wellness Trends", "About you", "Hymns", "Gospel songs",
            "Bedtime stories", "Bedtime reminder", "Your week", "Steps", "Profile and settings", "Crisis help", "Walk through the Bible",
            "How HolySteps works", "Headache diary", "Prayer Walk", "Verse Memory", "Prayer garden", "Audio Sanctuary",
            "Spatial Sanctuary", "Breath prayer", "Wake-up alarm", "Breathing Pace", "Rewards", "Rings & watches",
            "Freedom", "Workout programs", "Workouts", "Activity statistics", "Body & energy", "Trust and privacy", "Skin journal",
            "Bring your data", "Symptom severity", "Weekly report",
        ]
        for gender in ["female", "male", ""] {
            for f in AppFeature.all(gender: gender, teen: false) {
                XCTAssertTrue(allowed.contains(f.title) || TeenProfile.hiddenFeatures.contains(f.title), "decide \"\(f.title)\" for Teen Mode")
            }
        }
    }

    /// Lists on the tabs and in Profile leave out what Teen Mode hides (not a tap that leads nowhere).
    func testAdultTilesAreLeftOutOfLists() {
        for t in ["Prayer Wall", "Faith Leagues", "Scripture Duels", "My church", "Faith Chat", "Kids Profiles", "Fasting", "Account",
                  "Backup & restore", "Invite a friend", "Safety circle", "Mood check-in"] {
            XCTAssertFalse(TeenProfile.showsTool(t, teen: true), t)
            XCTAssertTrue(TeenProfile.showsTool(t, teen: false), t)
        }
        for t in ["Read the Bible", "Prayer Walk", "Freedom", "Verse Memory", "Hymns"] { XCTAssertTrue(TeenProfile.showsTool(t, teen: true), t) }
        XCTAssertEqual(TeenContent.paragraphs("One.\n\n[PAUSE 5]\n\nTwo."), ["One.", "Two."])
    }

    /// Links, Siri shortcuts and reminders: a hidden screen can't be opened that way.
    func testRoutesToHiddenScreensAreRefusedForTeens() {
        for r: QuickRoute in [.faithCoach, .invite(nil), .link(nil), .feature("Prayer Wall"), .feature("Faith Chat"), .feature("Pregnancy tools"),
                              .feature("Weekly league"), .feature("Live rooms"), .feature("Safety circle"), .feature("Kids profiles")] {
            XCTAssertFalse(TeenProfile.allows(r, teen: true), "\(r)")
            XCTAssertTrue(TeenProfile.allows(r, teen: false), "\(r)")
        }
        for r: QuickRoute in [.prayerWalk, .breathPrayer, .sanctuary, .feature("Read the Bible"), .feature("Grace for Teens"), .youthCode("YG-ABCD-EFGH")] {
            XCTAssertTrue(TeenProfile.allows(r, teen: true), "\(r)")
        }
        // Every hidden search title is refused as a reminder route too.
        for t in TeenProfile.hiddenFeatures { XCTAssertFalse(TeenProfile.allows(.feature(t), teen: true), t) }
    }

    @MainActor func testTabRouterNeverOpensAHiddenScreenInTeenMode() {
        let router = TabRouter.shared
        AgeGate.record(.teen, source: .typed)
        router.quick = .faithCoach
        XCTAssertNil(router.quick)
        router.quick = .feature("Prayer Wall")
        XCTAssertNil(router.quick)
        router.open(route: "feature:Live rooms")
        XCTAssertNil(router.quick)
        router.quick = .feature("Read the Bible")
        XCTAssertNotNil(router.quick)
        router.quick = nil
        // Links: an invite opens nothing for a teen; a youth-group code does.
        XCTAssertTrue(DeepLinks.open(URL(string: "https://holysteps.org/join#c=ABCDEF")!))
        XCTAssertNil(router.quick)
        AgeGate.clear()
        router.quick = .faithCoach
        XCTAssertNotNil(router.quick)
        router.quick = nil
    }

    func testYouthCodeLinksAndCodes() {
        XCTAssertEqual(TeenServer.normalizeYouthCode("yg-ab12 cd34"), "YG-AB12-CD34")
        XCTAssertEqual(TeenServer.normalizeYouthCode("YG-AB12-CD34"), "YG-AB12-CD34")
        XCTAssertEqual(TeenServer.normalizeYouthCode("ABCD-1234"), "")
        XCTAssertEqual(TeenServer.normalizeYouthCode("YG-AB12-CD3"), "")
        if case .youthCode(let c)? = DeepLinks.route(URL(string: "https://holysteps.org/join#y=YG-AB12-CD34")!) {
            XCTAssertEqual(c, "YG-AB12-CD34")
        } else { XCTFail("a youth code link opens the code screen") }
        XCTAssertEqual(TeenYouthCodeView.pack(for: "grace_for_teens"), TeenContent.gracePack)
        XCTAssertEqual(TeenYouthCodeView.pack(for: "something_new"), TeenContent.gracePack)
    }

    /// Adult sermons (marriage, divorce, singleness and waiting, sexuality) stay out of Teen Mode.
    func testAdultSermonsAreFilteredForTeens() {
        for t in ["When Your Marriage Ends", "When Your Marriage Is Hard", "Singleness", "When You're Single and Waiting", "Divorce"] {
            XCTAssertFalse(TeenProfile.allowsSermon(title: t), t)
        }
        for t in ["When Worry Won't Stop", "When You Compare Yourself", "Fearfully and Wonderfully Made"] {
            XCTAssertTrue(TeenProfile.allowsSermon(title: t), t)
        }
        let all = SermonLibrary.all.filter { $0.group == .weekly }
        let teen = SermonLibrary.forAge(all, teen: true)
        XCTAssertLessThanOrEqual(teen.count, all.count)
        XCTAssertFalse(teen.contains { $0.title.lowercased().contains("marriage") || $0.title.lowercased().contains("divorce") })
        XCTAssertEqual(SermonLibrary.forAge(all, teen: false).count, all.count)
    }

    /// Teens see only the App Store's own prices, never the website's list.
    @MainActor func testNoWebsitePricesForTeens() {
        if StoreKitManager.shared.product(for: "faith_yearly") == nil {
            XCTAssertNil(StorePrices.shared.shown("faith_yearly", teen: true))
            XCTAssertNotNil(StorePrices.shared.shown("faith_yearly", teen: false))
        }
    }

    /// The teen's cycle and own state never go in HolySteps' backup.
    func testTeenCycleStaysOutOfBackup() {
        AgeGate.record(.teen, source: .typed)
        for k in ["periodStarts", "periodDays", "cycleSymptoms", "cycleFlow", "teen.doneDays"] { XCTAssertTrue(Backup.isDeviceKey(k), k) }
        AgeGate.record(.adult, source: .raised)
        XCTAssertFalse(Backup.isDeviceKey("periodStarts"))
    }

    /// Faith Chat keeps no memory between chats (legal must-fix): an older saved chat is deleted.
    func testFaithChatKeepsNoMemory() {
        UserDefaults.hs.set(Data([1, 2, 3]), forKey: FaithChatMemory.key)
        FaithChatMemory.forgetSaved()
        XCTAssertNil(UserDefaults.hs.object(forKey: FaithChatMemory.key))
    }

    /// Kids profiles: while a child's space is open, nothing is counted or sent.
    @MainActor func testKidsModeSendsNothing() {
        let store = KidsStore.shared
        store.active = Kids.Profile(id: "t", name: "Test", age: 6, emoji: "🦁")
        XCTAssertTrue(KidsMode.active)
        store.active = nil
        XCTAssertFalse(KidsMode.active)
    }
}
