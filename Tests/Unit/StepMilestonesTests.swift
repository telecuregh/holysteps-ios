import XCTest
@testable import HolySteps

/// Step milestones (STEP-MILESTONES-CONTRACT.md): which milestone each person gets, one a day, every line carries its
/// citation, no forbidden wording, every number is one the contract checked, and every line has Spanish.
final class StepMilestonesTests: XCTestCase {
    private typealias SM = StepMilestones
    private let adult = SM.Person(teen: false, age: nil, female: nil)
    private let teen = SM.Person(teen: true, age: 15, female: true)

    private func ids(_ p: SM.Person) -> [String] { SM.ladder(for: p).map(\.id) }

    // MARK: Choice per steps, age, sex and Teen Mode

    func testLadderPerPerson() {
        XCTAssertEqual(ids(adult), ["m2500", "m4000", "m5000", "m7000", "m9800"], "unknown age: no age row, no 4,400")
        XCTAssertEqual(ids(.init(teen: false, age: 40, female: true)), ["m2500", "m4000", "m5000", "m7000", "mAge", "m9800"])
        XCTAssertEqual(SM.ladder(for: .init(teen: false, age: 40, female: nil)).first { $0.id == "mAge" }?.steps, 8_000)
        XCTAssertEqual(ids(.init(teen: false, age: 62, female: false)), ["m2500", "m4000", "m5000", "mAge", "m7000", "m9800"])
        XCTAssertEqual(SM.ladder(for: .init(teen: false, age: 62, female: false)).first { $0.id == "mAge" }?.steps, 6_000)
        XCTAssertEqual(ids(.init(teen: false, age: 70, female: true)), ["m2500", "m4000", "m4400", "m5000", "mAge", "m7000", "m9800"])
        // 4,400 needs both: a woman, and 65 or older.
        XCTAssertFalse(ids(.init(teen: false, age: 70, female: false)).contains("m4400"))
        XCTAssertFalse(ids(.init(teen: false, age: 64, female: true)).contains("m4400"))
        XCTAssertFalse(ids(.init(teen: false, age: nil, female: true)).contains("m4400"))
        XCTAssertFalse(ids(.init(teen: false, age: 70, female: nil)).contains("m4400"))
        // Teen Mode: its own four, no 4,400, no study figures.
        XCTAssertEqual(SM.ladder(for: teen).map(\.steps), [3_000, 6_000, 9_000, 12_000])
        XCTAssertFalse(ids(.init(teen: true, age: 17, female: true)).contains("m4400"))
    }

    func testHighestReachedWins() {
        XCTAssertNil(SM.highest(steps: 2_499, person: adult))
        XCTAssertEqual(SM.highest(steps: 2_500, person: adult)?.id, "m2500")
        XCTAssertEqual(SM.highest(steps: 4_100, person: adult)?.id, "m4000")
        XCTAssertEqual(SM.highest(steps: 8_500, person: adult)?.id, "m7000", "unknown age: no 8,000 milestone")
        XCTAssertEqual(SM.highest(steps: 12_000, person: adult)?.id, "m9800")
        let young = SM.Person(teen: false, age: 35, female: false)
        XCTAssertEqual(SM.highest(steps: 8_200, person: young)?.id, "mAge")
        XCTAssertEqual(SM.highest(steps: 9_900, person: young)?.id, "m9800", "the age milestone never beats a higher one")
        let older = SM.Person(teen: false, age: 66, female: true)
        XCTAssertEqual(SM.highest(steps: 4_500, person: older)?.id, "m4400")
        XCTAssertEqual(SM.highest(steps: 6_100, person: older)?.id, "mAge")
        XCTAssertEqual(SM.highest(steps: 7_100, person: older)?.id, "m7000")
        XCTAssertEqual(SM.highest(steps: 6_000, person: teen)?.id, "t6000")
        XCTAssertNil(SM.highest(steps: 2_999, person: teen))
    }

    // MARK: One a day

    func testOnePerDay() {
        let now = Date(timeIntervalSince1970: 1_765_540_800)
        var (s, m) = SM.observe(SM.State(), steps: 2_600, person: adult, now: now, today: "2026-12-12", canNotify: true)
        XCTAssertEqual(m?.milestone.id, "m2500")
        XCTAssertTrue(s.notified)
        (s, m) = SM.observe(s, steps: 7_400, person: adult, now: now.addingTimeInterval(3600), today: "2026-12-12", canNotify: true)
        XCTAssertNil(m, "one notification a day at most")
        XCTAssertNotNil(s.reached["m7000"], "the ladder still records it")
        XCTAssertEqual(s.reached["m2500"], now.timeIntervalSince1970, "first time reached is kept")
        // A new day starts over: the highest reached is the one sent.
        (s, m) = SM.observe(s, steps: 7_400, person: adult, now: now.addingTimeInterval(86_400), today: "2026-12-13", canNotify: true)
        XCTAssertEqual(m?.milestone.id, "m7000")
        XCTAssertNotEqual(m?.message.kind, .mortality, "the day after a mortality message: mood or body instead")
        XCTAssertEqual(s.day, "2026-12-13")
        XCTAssertEqual(s.rotation.lastMortalityDay, SM.dayNumber("2026-12-12"), "the rotation outlives the day")
        XCTAssertNil(s.reached["m9800"])
    }

    func testOffOrQuietSendsNothingAndKeepsTheDayOpen() {
        let now = Date()
        let (s, m) = SM.observe(SM.State(), steps: 5_000, person: adult, now: now, today: "2026-12-12", canNotify: false)
        XCTAssertNil(m)
        XCTAssertFalse(s.notified)
        XCTAssertNotNil(s.reached["m4000"])
        XCTAssertEqual(s.rotation, SM.Rotation(), "nothing sent, nothing used up")
        let (_, later) = SM.observe(s, steps: 5_000, person: adult, now: now, today: "2026-12-12", canNotify: true)
        XCTAssertEqual(later?.milestone.id, "m5000")
        XCTAssertTrue(SM.quiet(Calendar.current.date(bySettingHour: 23, minute: 0, second: 0, of: now)!))
        XCTAssertFalse(SM.quiet(Calendar.current.date(bySettingHour: 14, minute: 0, second: 0, of: now)!))
    }

    // MARK: Rotation (ADDENDUM 1)

    func testRotationRules() {
        let mort = SM.m2500.messages[0], mood = SM.m4000.alts[0]
        XCTAssertEqual(mort.kind, .mortality); XCTAssertEqual(mood.kind, .mood)
        let r = SM.after(SM.Rotation(), sent: mort, day: 100)
        XCTAssertFalse(SM.allowed(mort, r, day: 101), "same message two days running")
        XCTAssertFalse(SM.allowed(SM.m4000.messages[0], r, day: 102), "mortality again within 3 days")
        XCTAssertTrue(SM.allowed(SM.m4000.messages[0], r, day: 103))
        XCTAssertTrue(SM.allowed(mood, r, day: 101))
        let r2 = SM.after(r, sent: mood, day: 101)
        XCTAssertEqual(r2.lastMortalityDay, 100)
        XCTAssertFalse(SM.allowed(mood, r2, day: 102))
        XCTAssertTrue(SM.allowed(mood, r2, day: 103), "two days later it may come back")
        // Only 2,500 reached the day after a mortality message: nothing is sent.
        XCTAssertNil(SM.toNotify(steps: 3_000, person: adult, notifiedToday: false, rotation: r, day: 101))
    }

    func testThirtyDaysOfRotation() {
        for person in [adult, SM.Person(teen: false, age: 70, female: true), SM.Person(teen: false, age: 30, female: false)] {
            for steps in [4_200, 7_500, 12_000] {
                var r = SM.Rotation()
                var sent: [(Int, SM.Message)] = []
                for day in 1000..<1030 {
                    guard let p = SM.toNotify(steps: steps, person: person, notifiedToday: false, rotation: r, day: day) else { continue }
                    if let last = sent.last, last.0 == day - 1 { XCTAssertNotEqual(last.1.key, p.message.key, "day \(day)") }
                    if p.message.kind == .mortality, let lastMort = sent.last(where: { $0.1.kind == .mortality }) {
                        XCTAssertGreaterThanOrEqual(day - lastMort.0, 3, "day \(day)")
                    }
                    sent.append((day, p.message)); r = SM.after(r, sent: p.message, day: day)
                }
                XCTAssertGreaterThan(sent.count, 15, "\(steps)")
                XCTAssertGreaterThan(Set(sent.map { $0.1.kind }).count, 1, "not only death: \(steps)")
            }
        }
    }

    func testDayNumbers() {
        XCTAssertEqual(SM.dayNumber("2026-12-13")! - SM.dayNumber("2026-12-12")!, 1)
        XCTAssertEqual(SM.dayNumber("2027-01-01")! - SM.dayNumber("2026-12-31")!, 1)
        XCTAssertEqual(SM.dayNumber("2026-03-09")! - SM.dayNumber("2026-03-08")!, 1)
    }

    func testWeeklyAverageOncePerWeek() {
        let day = 2000
        XCTAssertTrue(SM.weeklyDue(average: 8_300, teen: false, weekday: 1, hour: 18, day: day, lastWeeklyDay: nil))
        XCTAssertFalse(SM.weeklyDue(average: 8_200, teen: false, weekday: 1, hour: 18, day: day, lastWeeklyDay: nil), "over 8,200")
        XCTAssertFalse(SM.weeklyDue(average: 9_000, teen: false, weekday: 2, hour: 18, day: day, lastWeeklyDay: nil), "Sunday only")
        XCTAssertFalse(SM.weeklyDue(average: 9_000, teen: false, weekday: 1, hour: 12, day: day, lastWeeklyDay: nil), "evening only")
        XCTAssertFalse(SM.weeklyDue(average: 9_000, teen: false, weekday: 1, hour: 18, day: day, lastWeeklyDay: day), "once a week")
        XCTAssertFalse(SM.weeklyDue(average: 9_000, teen: false, weekday: 1, hour: 18, day: day, lastWeeklyDay: day - 6))
        XCTAssertTrue(SM.weeklyDue(average: 9_000, teen: false, weekday: 1, hour: 18, day: day, lastWeeklyDay: day - 7))
        XCTAssertFalse(SM.weeklyDue(average: 9_000, teen: true, weekday: 1, hour: 18, day: day, lastWeeklyDay: nil), "no health figures for teens")
        let n = SM.notification(SM.m8200avg, age: nil)
        XCTAssertEqual(n.title, "You averaged over 8,200 steps a day this week")
        XCTAssertEqual(n.body.components(separatedBy: "\n").last, "Master et al., Nat Med, 2022")
        XCTAssertTrue(SM.m8200avg.citation?.contains("10.1038/s41591-022-02012-w") == true)
    }

    func testCreativityOncePerWeekAndNeverPushedToTeens() {
        XCTAssertTrue(SM.creativityDue(walkSteps: 1_000, teen: false, day: 50, lastCreativityDay: nil))
        XCTAssertFalse(SM.creativityDue(walkSteps: 999, teen: false, day: 50, lastCreativityDay: nil))
        XCTAssertFalse(SM.creativityDue(walkSteps: 4_000, teen: false, day: 50, lastCreativityDay: 45))
        XCTAssertTrue(SM.creativityDue(walkSteps: 4_000, teen: false, day: 52, lastCreativityDay: 45))
        // Teen Mode: no app-initiated notifications (Android parity), so no creativity push either.
        XCTAssertFalse(SM.creativityDue(walkSteps: 4_000, teen: true, day: 52, lastCreativityDay: nil))
        // The wording itself has no health figures.
        for line in [SM.creativity, SM.natureTip] {
            for w in ["death", "dementia", "disease", "depression"] { XCTAssertFalse(line.lowercased().contains(w), w) }
        }
        XCTAssertTrue(SM.creativityCitation.contains("10.1037/a0036577"))
        XCTAssertTrue(SM.natureCitation.contains("10.1016/j.landurbplan.2015.02.005"))
        // Teen milestones have no mood, brain or body messages.
        for m in SM.teen { XCTAssertEqual(m.messages.map(\.kind), [.cheer]) }
    }

    func testMoodCardsCarryTheXuLineAndCardsParse() {
        let moods = [SM.m4000.alts[0], SM.m5000.messages[0], SM.m7000.alts[0]]
        XCTAssertTrue(moods.allSatisfy { $0.kind == .mood })
        XCTAssertFalse(SM.m7000.alts[0].finding.contains("%"), "no percentage on the 7,000 mood message")
        XCTAssertFalse(SM.xuLine.contains("%"))
        XCTAssertTrue(SM.xuCitation.contains("10.2196/48355"))
        XCTAssertEqual(SM.card("m4000.mood", person: adult)?.message.kind, .mood)
        XCTAssertEqual(SM.card("m4000", person: adult)?.message.key, "m4000.main")
        XCTAssertEqual(SM.card("m8200avg.main", person: adult)?.milestone.id, "m8200avg")
        XCTAssertNil(SM.card("mAge.main", person: adult))
        XCTAssertNil(SM.card("nope", person: adult))
    }

    // MARK: Copy

    private var adultMilestones: [SM.Milestone] { [SM.m2500, SM.m4000, SM.m4400, SM.m5000, SM.m7000, SM.mAge(olderThan60: true), SM.mAge(olderThan60: false), SM.m9800] }

    func testEveryAdultNotificationEndsWithItsReferenceAndHasACitation() {
        for m in adultMilestones {
            for msg in m.messages {
                let n = SM.notification(m, msg, age: 50)
                XCTAssertEqual(n.body.components(separatedBy: "\n").last, msg.ref, msg.key)
                XCTAssertNotNil(msg.citation, msg.key)
                XCTAssertLessThanOrEqual((n.title + ". " + SM.findingText(msg, age: 50)).count, 180, msg.key)
            }
            let n = SM.notification(m, age: 50)
            XCTAssertEqual(n.title, "\(m.steps.formatted(.number.locale(Locale(identifier: "en_US")))) steps today")
            let ref = try? XCTUnwrap(m.ref)
            XCTAssertEqual(n.body.components(separatedBy: "\n").last, ref, m.id)
            XCTAssertNotNil(m.citation, m.id)
            XCTAssertTrue(m.link?.hasPrefix("https://doi.org/") == true || m.link == "https://pubmed.ncbi.nlm.nih.gov/40713949", m.id)
            // The contract's ≤ 180: the "<n> steps today." line and its finding.
            XCTAssertLessThanOrEqual((n.title + ". " + SM.findingText(m, age: 50)).count, 180, m.id)
        }
        XCTAssertEqual(SM.m7000.ref, "Ding et al., Lancet Public Health, 2025")
        XCTAssertTrue(SM.m7000.citation?.contains("40713949") == true)
        XCTAssertTrue(SM.m2500.citation?.contains("10.1093/eurjpc/zwad229") == true)
        XCTAssertTrue(SM.m4400.citation?.contains("10.1001/jamainternmed.2019.0899") == true)
        XCTAssertTrue(SM.m9800.citation?.contains("10.1001/jamaneurol.2022.2672") == true)
        XCTAssertTrue(SM.mAge(olderThan60: true).citation?.contains("10.1016/S2468-2667(21)00302-9") == true)
        XCTAssertTrue(SM.bizzozeroCitation.contains("10.1001/jamanetworkopen.2024.51208"))
        XCTAssertTrue(MealWalk.citation.contains("Sports Med. 2022;52(8):1765-1787"))
    }

    func testAgeRange() {
        XCTAssertTrue(SM.findingText(SM.mAge(olderThan60: true), age: 61).contains("6,000–8,000"))
        XCTAssertTrue(SM.findingText(SM.mAge(olderThan60: false), age: 30).contains("8,000–10,000"))
        XCTAssertEqual(SM.range(age: nil), "6,000–8,000 if 60 or older, 8,000–10,000 if younger")
        XCTAssertNil(SM.milestone(id: "mAge", person: adult), "no age card without an age")
    }

    /// Teen Mode: milestones on the ladder only, never a notification (Android's Teen Mode rule).
    func testTeensGetNoMilestoneNotifications() {
        XCTAssertFalse(SM.pushes(teen)); XCTAssertTrue(SM.pushes(adult))
        let (s, m) = SM.observe(SM.State(), steps: 13_000, person: teen, now: Date(), today: "2026-12-12", canNotify: true)
        XCTAssertNil(m)
        XCTAssertFalse(s.notified)
        XCTAssertEqual(Set(s.reached.keys), ["t3000", "t6000", "t9000", "t12000"], "the ladder still checks them")
        XCTAssertEqual(s.rotation, SM.Rotation())
    }

    func testTeenLinesHaveNoFiguresAndNoCard() {
        for m in SM.teen {
            XCTAssertNil(m.ref); XCTAssertNil(m.citation); XCTAssertTrue(m.extras.isEmpty)
            XCTAssertFalse(m.finding.contains("%"))
            for w in ["death", "dementia", "disease", "depression", "risk", "study"] {
                XCTAssertFalse(m.finding.lowercased().contains(w), "\(m.id): \(w)")
            }
            XCTAssertEqual(SM.notification(m, age: 15).body, m.finding)
        }
        XCTAssertEqual(SM.notification(SM.teen[1], age: 15).title, "6,000 steps today")
        XCTAssertFalse(TeenProfile.allows(.stepMilestone("m7000"), teen: true))
        XCTAssertTrue(TeenProfile.allows(.stepMilestone("m7000"), teen: false))
    }

    func testNoForbiddenWords() {
        let es = spanish()
        for line in SM.allCopy + SM.allCopy.compactMap({ es[$0] }) {
            let l = line.lowercased()
            for bad in ["you reduced", "you cut", "cancer risk", "cancer incidence", "your risk", "free trial", "hotline", "suicid", "988",
                        "redujiste", "reduces tu", "riesgo de cáncer", "tu riesgo", "prueba gratis"] {
                XCTAssertFalse(l.contains(bad), "\"\(bad)\" in: \(line)")
            }
        }
        XCTAssertTrue(SM.m7000List.contains("37% lower risk of cancer death"))
    }

    /// Every number in the copy is one the contract lists.
    func testEveryNumberIsFromTheContract() throws {
        let allowed: Set<String> = ["2,500", "2,300", "226,000", "500", "7", "4,000", "1,000", "15", "4,400", "72", "41", "2,700",
                                    "7,000", "57", "47", "2,000", "2023", "2025", "8,000", "60", "6,000", "10,000", "9,800",
                                    "78,000", "38", "28", "25", "22", "37", "30", "112", "62", "9", "3,000", "9,000", "12,000",
                                    "2", "5", "2019", "2022", "2024", "65", "0", "{0}",
                                    // ADDENDUM 1
                                    "100,000", "3,800", "33", "5,000", "8,200", "4", "60", "2014", "2015"]
        let re = try NSRegularExpression(pattern: #"\d[\d,]*\d|\d"#)
        let es = spanish()
        for line in SM.allCopy + SM.allCopy.compactMap({ es[$0] }) {
            let ns = line as NSString
            for m in re.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
                let n = ns.substring(with: m.range)
                if ns.substring(with: NSRange(location: max(0, m.range.location - 1), length: 1)) == "{" { continue }
                XCTAssertTrue(allowed.contains(n), "\(n) in: \(line)")
            }
        }
    }

    // MARK: Spanish

    private func spanish() -> [String: String] {
        guard let data = Bundle.main.resourceData("ios_es_milestones.json"),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return [:] }
        return obj
    }

    func testEveryLineHasSpanish() throws {
        let es = spanish()
        XCTAssertFalse(es.isEmpty, "Resources/ios_es_milestones.json is in the app")
        let table = I18n.Table.parse(I18n.spanishEntries())
        for line in SM.allCopy + ["Reached today"] {
            XCTAssertNotNil(es[line], "no Spanish for: \(line)")
            if !line.contains(" et al.") { XCTAssertNotEqual(table.translate(line, depth: 0), line, line) }
        }
        XCTAssertEqual(table.translate("{0} steps today", depth: 0), "{0} pasos hoy")
        XCTAssertEqual(es["What the research found"], "Lo que encontró la investigación")
    }

    // MARK: Nothing leaves the phone

    func testSettingsAndStateStayOnThePhone() {
        for k in [SM.onKey, SM.stateKey, MealWalk.onKey, MealWalk.timesKey] { XCTAssertTrue(Backup.isDeviceKey(k), k) }
    }

    func testWalkAfterMealsIsOffByDefault() {
        let d = UserDefaults.standard
        let saved = d.object(forKey: MealWalk.onKey)
        d.removeObject(forKey: MealWalk.onKey)
        XCTAssertFalse(MealWalk.on)
        if let saved { d.set(saved, forKey: MealWalk.onKey) }
        XCTAssertFalse(MealWalk.tip.contains("%"))
    }
}
