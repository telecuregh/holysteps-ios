import XCTest
@testable import HolySteps

/// Faith in Fitness below Full, and Wellness mode (S2): every workout, cue, program, circle, challenge and coach line
/// the Fitness tab offers carries no faith word, no verse and no praying hands, and each neutral line has Spanish.
/// FitnessFaithTests checks the pure word lists; this checks the real content bundled with the app.
final class FaithInFitnessOffTests: XCTestCase {
    /// The same faith words as FitnessFaithTests (Android's FAITH_WORDS).
    private static let faithWords = try! NSRegularExpression(
        pattern: "\\b(god|gods|lord|jesus|christ|christian|christians|holy|pray|prayer|prayers|praying|prayed|psalm|psalms|proverbs|"
            + "scripture|scriptures|bible|biblical|amen|spirit|gospel|church|churches|sermon|worship|bless|blessed|blessing|blessings|"
            + "heaven|heavenly|faith|faithful|savior|saviour|salvation|sin|sins|sinful|repent|repentance|temple|angel|angels|"
            + "devotional|devotion|verse|verses|hallelujah|praise|grace|lord's|father in|emmaus|sabbath|disciples?|apostle|"
            + "paul|peter|david|moses|sanctuary)\\b", options: [.caseInsensitive])
    private static let faithSymbols = ["🙏", "✝", "⛪", "📿", "🕊"]

    private func leak(_ text: String) -> String? {
        if let s = Self.faithSymbols.first(where: { text.contains($0) }) { return s }
        let ns = text as NSString
        guard let m = Self.faithWords.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: m.range)
    }
    private func assertNeutral(_ text: String, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        if let w = leak(text) { XCTFail("\(what): faith word \"\(w)\" in \"\(text)\"", file: file, line: line) }
    }

    /// Every bundled workout, as it's shown and spoken below Full: name, summary, gear, caution, every step and every
    /// coach announcement.
    func testEveryWorkoutIsNeutralBelowFull() {
        let neutral = Coach.routines(faith: false)
        let full = Coach.routines(faith: true)
        XCTAssertGreaterThan(neutral.count, 10)
        XCTAssertEqual(neutral.map(\.id), full.map(\.id))
        for r in neutral {
            for text in [r.title, r.summary, r.equipment, r.caution, r.getReady] { assertNeutral(text, r.id) }
            for (i, s) in r.steps.enumerated() {
                assertNeutral(s.name, "\(r.id) step \(i)")
                assertNeutral(s.cue, "\(r.id) step \(i)")
                assertNeutral(r.announcement(i), "\(r.id) spoken \(i)")
            }
        }
        XCTAssertEqual(neutral.first { $0.id == "brisk_prayer_walk" }?.title, "Brisk Mindful Walk")
        // Full keeps the faith lines as they always were.
        XCTAssertTrue(full.contains { $0.steps.contains { $0.cue.contains("Thank God for this body.") } })
        XCTAssertEqual(full.first { $0.id == "brisk_prayer_walk" }?.title, "Brisk Prayer Walk")
    }

    func testProgramsAreNeutralBelowFull() {
        XCTAssertFalse(Programs.all.isEmpty)
        for p in Programs.all {
            assertNeutral(p.title(faith: false), p.id)
            assertNeutral(p.blurb(faith: false), p.id)
            assertNeutral(p.emoji(faith: false), p.id)
            for w in p.weeks { assertNeutral(w.wellnessTheme, p.id) }
        }
        for day in 1...28 { assertNeutral(Programs.wellnessLine(day), "day \(day)") }
        XCTAssertEqual(Programs.byId("walk_pray_21")?.emoji(faith: true), "🙏")
    }

    func testCirclesAndChallengesOfferedBelowFull() {
        let neutral = HabitTemplate.offered(faith: false)
        XCTAssertFalse(neutral.isEmpty)
        for t in neutral {
            for text in [t.title, t.emoji, t.habit, t.blurb, t.proof.needs, t.proof.didIt, t.proof.thing] { assertNeutral(text, t.id) }
        }
        XCTAssertFalse(neutral.contains { $0.id == "friend_streak" || $0.id == "daily_prayer" || $0.id == "daily_word" })
        // With faith on, everything is offered, Two by Two first.
        let all = HabitTemplate.offered(faith: true)
        XCTAssertEqual(all.first?.id, "friend_streak")
        XCTAssertEqual(all.first?.title, "Two by Two")
        XCTAssertEqual(all.count, HabitTemplate.all.count + 1)

        let kinds = ChallengeKind.offered(faith: false)
        XCTAssertTrue(kinds.contains(.steps) && kinds.contains(.walks))
        for k in kinds { assertNeutral(k.title, k.rawValue); assertNeutral(k.description, k.rawValue) }
        XCTAssertEqual(ChallengeKind.offered(faith: true), ChallengeKind.allCases)
    }

    /// The coach's "Listen" below Full: plain guided sessions that exist in the bundle.
    @MainActor func testCoachListenIsNeutralBelowFull() {
        for id in ["w_cooldown", "w_post_workout_thanks", "w_post_workout_keep_going"] {
            guard let s = audioPrayerSessions.first(where: { $0.id == id }) else { XCTFail("no session \(id)"); continue }
            assertNeutral(s.title, id)
            assertNeutral(s.script, id)
            assertNeutral(s.category, id)
        }
        let j = CoachToday.journey(.steady, faith: false)
        XCTAssertNotNil(j.session)
        assertNeutral(j.title, "listen")
        assertNeutral(j.sub, "listen")
    }

    /// Every neutral line the Fitness tab can show has Spanish (ios_es.json, or the table shared with Android).
    func testNeutralLinesAreTranslated() throws {
        var table: [String: String] = [:]
        for name in ["es.json.gz", "ios_es.json"] {
            let data = try XCTUnwrap(Bundle.main.resourceData(name), name)
            let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String], name)
            table.merge(obj) { _, new in new }
        }
        var lines: [String] = []
        for level in [FitnessFaith.light, .off] {
            lines += [FitnessWords.header(level), FitnessWords.restDay(level), FitnessWords.walkingMusic(level), FitnessWords.habitCircles(level),
                      FitnessWords.programsTitle(level), FitnessWords.programsLine(level), FitnessWords.cuesSwitchLine(level)]
        }
        lines += FitnessWords.cueTwins.map(\.neutral) + FitnessWords.routineTwins.values.flatMap { [$0.title, $0.summary] }
        lines += (1...6).map { FitnessWords.leagueTier($0, faith: false) } + FitnessWords.bodyReflections
        lines += WellnessReflections.all.flatMap { [$0.theme, $0.thought, $0.reflection, $0.practice] }
        lines += Coach.routines(faith: false).flatMap { $0.steps.map(\.cue) }
            .filter { cue in !cue.isEmpty && FitnessWords.cueTwins.contains { cue.contains($0.neutral) } }
        lines += ["Seasonal step journey", "Guided audio", "Try this:", "Music for your walk", "Talk and walk together in one of your circles",
                  "Commit to a streak, earn points", "Any guided workout or walk counts."]
        for line in Set(lines) { XCTAssertNotNil(table[line], "No Spanish for: \(line)") }
    }
}
