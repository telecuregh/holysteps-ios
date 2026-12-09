import XCTest
@testable import HolySteps

/// Faith in Fitness (Android's FitnessFaithTest): Full / Light / Off against Faith and Wellness mode, and the neutral
/// twins it swaps in.
final class FitnessFaithTests: XCTestCase {
    /// Android's FAITH_WORDS (ContentMode.kt): wording that only makes sense inside a faith setting.
    private static let faithWords = try! NSRegularExpression(
        pattern: "\\b(god|gods|lord|jesus|christ|christian|christians|holy|pray|prayer|prayers|praying|prayed|psalm|psalms|proverbs|"
            + "scripture|scriptures|bible|biblical|amen|spirit|gospel|church|churches|sermon|worship|bless|blessed|blessing|blessings|"
            + "heaven|heavenly|faith|faithful|savior|saviour|salvation|sin|sins|sinful|repent|repentance|temple|angel|angels|"
            + "devotional|devotion|verse|verses|hallelujah|praise|grace|lord's|father in|emmaus|sabbath|disciples?|apostle|"
            + "paul|peter|david|moses)\\b", options: [.caseInsensitive])

    private func firstFaithWord(_ text: String) -> String? {
        let ns = text as NSString
        guard let m = Self.faithWords.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: m.range)
    }
    private func looksFaith(_ text: String) -> Bool { firstFaithWord(text) != nil }

    func testResolverMatrix() {
        for level in FitnessFaith.allCases {
            // Faith mode: the setting applies as chosen.
            XCTAssertEqual(FitnessFaith.effective(.faith, level), level)
            // Wellness mode: no faith anywhere, whatever the setting says.
            XCTAssertEqual(FitnessFaith.effective(.wellness, level), .off)
        }
    }

    func testHelpersPerCell() {
        // (mode, level) → (on: faith at the finish and on share cards, full: faith mid-session)
        let expected: [(ContentMode, FitnessFaith, Bool, Bool)] = [
            (.faith, .full, true, true),
            (.faith, .light, true, false),
            (.faith, .off, false, false),
            (.wellness, .full, false, false),
            (.wellness, .light, false, false),
            (.wellness, .off, false, false),
        ]
        for (mode, level, on, full) in expected {
            XCTAssertEqual(FitnessFaith.isOn(mode, level), on, "on for \(mode) \(level)")
            XCTAssertEqual(FitnessFaith.isFull(mode, level), full, "full for \(mode) \(level)")
        }
    }

    func testDefaultsAndStoredNames() {
        XCTAssertEqual(FitnessFaith.fromName(nil), .full)
        XCTAssertEqual(FitnessFaith.fromName("SOMETHING_ELSE"), .full)
        XCTAssertEqual(FitnessFaith.fromName("LIGHT"), .light)
        XCTAssertEqual(FitnessFaith.fromName("OFF"), .off)
        XCTAssertEqual(FitnessFaith.full.rawValue, "FULL")   // Android's stored names
        XCTAssertEqual(FitnessFaith.key, "fitnessFaith")
        // Existing users (nothing stored) keep the app as it was.
        XCTAssertTrue(FitnessFaith.isFull(.faith, FitnessFaith.fromName(nil)))
    }

    func testWordingIsFitnessOnlyNeverSecular() {
        XCTAssertEqual(FitnessFaith.off.label, "Fitness only")
        for f in FitnessFaith.allCases {
            XCTAssertFalse(f.label.lowercased().contains("secular"))
            XCTAssertFalse(f.blurb.lowercased().contains("secular"))
        }
    }

    func testNeutralTwinsNeverGoSilentOrFaith() {
        for seed in -20...20 {
            let off = FitnessWords.finish(.off, seed: seed)
            XCTAssertFalse(off.text.trimmingCharacters(in: .whitespaces).isEmpty)
            XCTAssertTrue(off.reference.isEmpty)
            XCTAssertFalse(looksFaith(off.text), "faith word in '\(off.text)': \(firstFaithWord(off.text) ?? "")")
            let light = FitnessWords.finish(.light, seed: seed)
            XCTAssertFalse(light.reference.isEmpty)
            XCTAssertEqual(light, FitnessWords.finish(.full, seed: seed))
            XCTAssertEqual(light, FitnessWords.finish(.light, seed: seed))    // the same walk always gets the same line
        }
        XCTAssertFalse(looksFaith(FitnessWords.shareLine(.off)))
        XCTAssertTrue(looksFaith(FitnessWords.shareLine(.light)))
        XCTAssertEqual(FitnessWords.live(.light, faith: "faith", neutral: "neutral"), "neutral")
        XCTAssertEqual(FitnessWords.live(.off, faith: "faith", neutral: "neutral"), "neutral")
        XCTAssertEqual(FitnessWords.live(.full, faith: "faith", neutral: "neutral"), "faith")
    }

    func testTheSameWalkAlwaysGetsTheSameLine() {
        // Java's String.hashCode, as Android seeds the line with the walk id (Swift's hashValue changes each launch).
        XCTAssertEqual(FitnessWords.stableSeed(""), 0)
        XCTAssertEqual(FitnessWords.stableSeed("a"), 97)
        XCTAssertEqual(FitnessWords.stableSeed("abc"), 96354)
        let id = "E621E1F8-C36C-495A-93FC-0C247A3E6E5F"
        XCTAssertEqual(FitnessWords.stableSeed(id), FitnessWords.stableSeed(id))
        XCTAssertEqual(FitnessWords.finish(.off, seed: FitnessWords.stableSeed(id)), FitnessWords.finish(.off, seed: FitnessWords.stableSeed(id)))
    }

    // MARK: S2: with Faith in Fitness below Full (and in Wellness mode), no faith word anywhere in Fitness

    /// Spanish wording that only makes sense inside a faith setting (the watch and widgets carry their own Spanish).
    private static let faithWordsEs = try! NSRegularExpression(
        pattern: "\\b(dios|señor|jesús|jesus|cristo|cristiano|cristiana|oración|oraciones|ora|orar|oremos|biblia|bíblico|bíblica|"
            + "escritura|escrituras|versículo|versículos|iglesia|amén|santo|santa|bendición|bendito|gloria|alabanza|cielo|fe|salmo|salmos)\\b",
        options: [.caseInsensitive])
    private func looksFaithEs(_ text: String) -> Bool {
        Self.faithWordsEs.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }
    /// Faith symbols that must not show either.
    private func hasFaithSymbol(_ text: String) -> Bool { ["🙏", "✝", "⛪", "📿", "🕊"].contains { text.contains($0) } }

    func testFitnessTabTwinsCarryNoFaithBelowFull() {
        for level in [FitnessFaith.light, .off] {
            for text in [FitnessWords.header(level), FitnessWords.restDay(level), FitnessWords.walkingMusic(level),
                         FitnessWords.habitCircles(level), FitnessWords.programsTitle(level), FitnessWords.programsLine(level)] {
                XCTAssertFalse(looksFaith(text), "\(level): faith word in '\(text)': \(firstFaithWord(text) ?? "")")
                XCTAssertFalse(hasFaithSymbol(text), text)
            }
        }
        XCTAssertFalse(looksFaith(FitnessWords.cuesSwitchLine(.off)))
        // Full keeps the faith wording it always had.
        XCTAssertEqual(FitnessWords.header(.full), "Every step strengthens body and spirit")
        XCTAssertEqual(FitnessWords.restDay(.full), "Sabbath rest: no step goal today")
        XCTAssertEqual(FitnessWords.restDay(.off), "Rest day: no step goal today")
        XCTAssertEqual(FitnessWords.walkingMusic(.full), "Gospel songs to walk with")
        // The switch on Start a Walk no longer promises prayers the iPhone walk doesn't play.
        XCTAssertFalse(FitnessWords.cuesSwitchLine(.full).lowercased().contains("prayers"))
    }

    func testWorkoutCuesHaveNeutralTwins() {
        XCTAssertEqual(FitnessWords.cueTwins.count, 3)
        for t in FitnessWords.cueTwins {
            XCTAssertTrue(looksFaith(t.faith), t.faith)
            XCTAssertFalse(looksFaith(t.neutral), t.neutral)
            let cue = "In through the nose, long slow exhale. " + t.faith
            XCTAssertEqual(FitnessWords.cue(cue, .full), cue)
            for level in [FitnessFaith.light, .off] {
                let said = FitnessWords.cue(cue, level)
                XCTAssertFalse(looksFaith(said), "\(level): \(said)")
                XCTAssertTrue(said.hasSuffix(t.neutral))
            }
        }
        // A cue with no faith line is never touched.
        XCTAssertEqual(FitnessWords.cue("Squat down slowly.", .off), "Squat down slowly.")
        for (id, twin) in FitnessWords.routineTwins {
            XCTAssertFalse(looksFaith(twin.title), id)
            XCTAssertFalse(looksFaith(twin.summary), id)
        }
        XCTAssertEqual(FitnessWords.routineTwins["brisk_prayer_walk"]?.title, "Brisk Mindful Walk")
    }

    func testLeagueTiersAreNeutralBelowFull() {
        XCTAssertEqual(Set(FitnessWords.leagueNames.keys), Set(1...6))
        XCTAssertEqual(Set(FitnessWords.leagueEmoji.keys), Set(1...6))
        XCTAssertEqual(Set(FitnessWords.leagueFaithNames.keys), Set(1...6))
        for t in -1...8 {
            let name = FitnessWords.leagueTier(t, faith: false)
            XCTAssertFalse(name.isEmpty)
            XCTAssertFalse(looksFaith(name), name)
            XCTAssertFalse(FitnessWords.leagueFaithNames.values.contains(name), name)
        }
        for e in FitnessWords.leagueEmoji.values { XCTAssertFalse(hasFaithSymbol(e)) }
        XCTAssertEqual(FitnessWords.leagueTier(1, faith: true), "Cedar of Lebanon")
        XCTAssertEqual(FitnessWords.leagueTier(5, faith: false), "Bronze")
    }

    func testSeasonWalkOnHomeFollowsFaithInFitness() {
        typealias C = FitnessWords.SeasonCard
        // Wellness mode: never.
        for level in FitnessFaith.allCases {
            for started in [false, true] { XCTAssertEqual(FitnessWords.seasonCard(mode: .wellness, level: level, started: started), C.hidden) }
        }
        // Before it starts: promoted only at Full.
        XCTAssertEqual(FitnessWords.seasonCard(mode: .faith, level: .full, started: false), C.faith)
        XCTAssertEqual(FitnessWords.seasonCard(mode: .faith, level: .light, started: false), C.hidden)
        XCTAssertEqual(FitnessWords.seasonCard(mode: .faith, level: .off, started: false), C.hidden)
        // Once it has started: Light keeps it, Fitness only gets the plain distance card.
        XCTAssertEqual(FitnessWords.seasonCard(mode: .faith, level: .full, started: true), C.faith)
        XCTAssertEqual(FitnessWords.seasonCard(mode: .faith, level: .light, started: true), C.faith)
        XCTAssertEqual(FitnessWords.seasonCard(mode: .faith, level: .off, started: true), C.neutral)
        XCTAssertFalse(looksFaith("Seasonal step journey"))
    }

    func testCoachPromptCarriesNoScriptureBelowFull() {
        for level in [FitnessFaith.light, .off] {
            XCTAssertEqual(FitnessWords.coachScripture(level, reference: "Psalm 23:1"), "")
            XCTAssertFalse(FitnessWords.coachRule(level).isEmpty)
        }
        XCTAssertEqual(FitnessWords.coachScripture(.full, reference: "Psalm 23:1"), ", scripture Psalm 23:1")
        XCTAssertEqual(FitnessWords.coachScripture(.full, reference: ""), "")
        XCTAssertEqual(FitnessWords.coachRule(.full), "")
        XCTAssertTrue(FitnessWords.coachRule(.off).contains("No God, prayer, Bible verses"))
    }

    func testPlainLinesForTheCoachAndBodyEnergy() {
        XCTAssertEqual(FitnessWords.bodyReflections.count, 5)
        for line in FitnessWords.bodyReflections { XCTAssertFalse(looksFaith(line), line) }
        for zone in ["HIGH", "STEADY", "LOW", "RECOVER"] {
            XCTAssertGreaterThanOrEqual(WellnessReflections.byZone[zone]?.count ?? 0, 10, zone)
            XCTAssertEqual(WellnessReflections.pick(zone: zone, daySeed: 7), WellnessReflections.pick(zone: zone, daySeed: 7))
            XCTAssertNotNil(WellnessReflections.pick(zone: zone, daySeed: -3))
        }
        XCTAssertNotNil(WellnessReflections.pick(zone: "UNKNOWN", daySeed: 1))
        XCTAssertEqual(Set(WellnessReflections.all.map(\.id)).count, WellnessReflections.all.count)
        for r in WellnessReflections.all {
            for text in [r.theme, r.thought, r.reflection, r.practice] {
                XCTAssertFalse(text.isEmpty, r.id)
                XCTAssertFalse(looksFaith(text), "\(r.id): faith word in '\(text)': \(firstFaithWord(text) ?? "")")
                // US English.
                for uk in ["programme", "maximise", "favourite", "colour", "practising"] { XCTAssertFalse(text.lowercased().contains(uk), "\(r.id): \(uk)") }
            }
        }
    }

    func testAppleWatchIsNeutralUnlessFull() {
        for level in [nil, "LIGHT", "OFF", "WELLNESS", ""] as [String?] {
            for spanish in [false, true] {
                for text in [WatchWords.walkTitle(level, spanish: spanish), WatchWords.walkHint(level, spanish: spanish),
                             WatchWords.needsPlan(level, spanish: spanish)] {
                    XCTAssertFalse(looksFaith(text) || looksFaithEs(text), "\(level ?? "nil"): \(text)")
                }
            }
            XCTAssertEqual(WatchWords.healthName(level), "HolySteps walk")
            XCTAssertFalse(looksFaith(WatchWords.healthName(level)))
            XCTAssertFalse(WatchWords.showsFaithTools(level))
        }
        XCTAssertEqual(WatchWords.healthName("FULL"), "HolySteps prayer walk")
        XCTAssertEqual(WatchWords.walkTitle("FULL", spanish: false), "Prayer walk")
        XCTAssertTrue(WatchWords.showsFaithTools("FULL"))
        // The iPhone sends the level that applies, under the watch's names.
        XCTAssertEqual(FitnessFaith.effective(.wellness, .full).rawValue, "OFF")
    }

    func testWidgetThoughtsAreNeutral() {
        XCTAssertEqual(DailyThoughts.all.count, 7)
        for t in DailyThoughts.all {
            XCTAssertFalse(looksFaith(t.text), t.text)
            XCTAssertFalse(looksFaithEs(t.es), t.es)
            XCTAssertFalse(t.es.isEmpty)
        }
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(DailyThoughts.forDay(day), DailyThoughts.forDay(day.addingTimeInterval(60)))
    }

    func testNeutralWalkWordingCarriesNoFaithWords() {
        // The neutral twins the Fitness and Walk screens use when Faith in Fitness isn't Full.
        for text in ["Every step counts", "Kindness Walk Map", "A kind thought for each place you pass", "Music to walk with",
                     "Move and grow with friends", "Kind thoughts will appear as you move through your neighborhood", "Year in Steps",
                     "A kind thought for", "Next thought"] {
            XCTAssertFalse(looksFaith(text), "faith word in '\(text)'")
        }
    }
}
