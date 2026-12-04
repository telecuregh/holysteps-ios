import XCTest
@testable import HolySteps

/// Faith Declarations (Resources/declarations.json, DeclarationPlanner): the bundled file, who gets which, the daily
/// rotation, the windows and reminders, the Spanish, and that Grace never says a bracketed note.
final class DeclarationsTests: XCTestCase {

    private func session(_ id: String, _ slot: DeclarationPlanner.Slot, _ mode: String, premium: Bool = false) -> AudioPrayerSession {
        AudioPrayerSession(id: id, title: id, durationSeconds: 120, category: slot.category, script: "I am strong today.", premium: premium, mode: mode)
    }

    /// The file decodes whole in the shape the app loads, every item lands in its slot, and none of it joins the
    /// Sanctuary list, a feeling's pool or the Morning/Midday/Evening rhythm.
    @MainActor func testBundledFileDecodes() throws {
        struct Raw: Decodable { let id, slot, mode, title, script: String; let premium: Bool; let durationSeconds: Int }
        let data = try XCTUnwrap(Bundle.main.resourceData("declarations.json"), "declarations.json is missing from the app")
        let raw = try JSONDecoder().decode([Raw].self, from: data)
        XCTAssertFalse(raw.isEmpty)
        XCTAssertEqual(declarationSessions.count, raw.count, "an item was left out when the app loaded the file")
        XCTAssertEqual(Set(raw.map(\.id)).count, raw.count, "an id is used twice")
        let sanctuaryIds = Set(audioPrayerSessions.map(\.id))
        for r in raw {
            XCTAssertNotNil(DeclarationPlanner.Slot(rawValue: r.slot), "\(r.id): slot \(r.slot)")
            XCTAssertTrue(["FAITH", "WELLNESS"].contains(r.mode), "\(r.id): mode \(r.mode)")
            XCTAssertFalse(r.title.isEmpty, r.id)
            XCTAssertGreaterThanOrEqual(r.durationSeconds, 30, r.id)
            XCTAssertFalse(r.script.hasPrefix("["), "\(r.id): the player shows the first line, so it should be a spoken one")
            XCTAssertFalse(sanctuaryIds.contains(r.id), "\(r.id) is also a Sanctuary session id")
        }
        for (r, s) in zip(raw, declarationSessions) {
            XCTAssertEqual(s.id, r.id)
            XCTAssertEqual(s.category, DeclarationPlanner.Slot(rawValue: r.slot)?.category)
            XCTAssertEqual(s.mode, r.mode)
            XCTAssertEqual(s.premium, r.premium)
            XCTAssertEqual(s.durationSeconds, r.durationSeconds)
            XCTAssertTrue(s.isDeclaration, s.id)
            XCTAssertEqual(AudioPrayerSession.find(s.id)?.category, s.category, "the autoplay can't find \(s.id)")
        }
        // Each part of the day has something in Faith mode.
        for slot in DeclarationPlanner.Slot.allCases {
            XCTAssertFalse(DeclarationPlanner.pool(slot, mode: "FAITH", paid: false).isEmpty, slot.label)
        }
        // Kept apart from the Sanctuary sessions.
        XCTAssertFalse(audioPrayerSessions.contains { $0.isDeclaration })
        let feelings: [String] = ListenPlanner.feelings.map { $0.category } + ["After a workout", "Cycle care", "Menopause care"]
        let categories: [String] = feelings + ListenPlanner.Slot.allCases.map { $0.rawValue }
        for c in categories {
            for mode in ["FAITH", "WELLNESS"] {
                XCTAssertFalse(ListenPlanner.pool(c, mode: mode, paid: true).contains { $0.isDeclaration }, c)
            }
        }
    }

    /// Only the person's mode, and without a plan only the free ones (all of them when none is free).
    @MainActor func testPoolKeepsModeAndPlan() {
        let all = [session("a", .morning, "FAITH"), session("b", .morning, "FAITH", premium: true), session("c", .morning, "WELLNESS"),
                   session("d", .bedtime, "FAITH"), session("e", .midday, "WELLNESS", premium: true)]
        XCTAssertEqual(DeclarationPlanner.pool(.morning, mode: "FAITH", paid: false, in: all).map(\.id), ["a"])
        XCTAssertEqual(DeclarationPlanner.pool(.morning, mode: "FAITH", paid: true, in: all).map(\.id), ["a", "b"])
        XCTAssertEqual(DeclarationPlanner.pool(.morning, mode: "WELLNESS", paid: true, in: all).map(\.id), ["c"])
        XCTAssertEqual(DeclarationPlanner.pool(.bedtime, mode: "WELLNESS", paid: true, in: all).map(\.id), [])
        XCTAssertEqual(DeclarationPlanner.pool(.midday, mode: "WELLNESS", paid: false, in: all).map(\.id), ["e"])
        XCTAssertEqual(DeclarationPlanner.pool(.midday, mode: "FAITH", paid: false, in: all).map(\.id), [])
        // The bundled file, the same way.
        for slot in DeclarationPlanner.Slot.allCases {
            for mode in ["FAITH", "WELLNESS"] {
                let mine = declarationSessions.filter { $0.category == slot.category && $0.mode == mode }
                let free = mine.contains { !$0.premium } ? mine.filter { !$0.premium } : mine
                XCTAssertEqual(Set(DeclarationPlanner.pool(slot, mode: mode, paid: true).map(\.id)), Set(mine.map(\.id)), "\(slot) \(mode)")
                XCTAssertEqual(Set(DeclarationPlanner.pool(slot, mode: mode, paid: false).map(\.id)), Set(free.map(\.id)), "\(slot) \(mode)")
            }
        }
    }

    /// A new one each day, never one heard lately while another is left.
    @MainActor func testRotationNeverRepeatsARecentPick() {
        let pool = (1...20).map { session(String(format: "m%02d", $0), .morning, "FAITH") }
        var heard: [String] = []
        var yesterday: String?
        for day in 20_000..<20_120 {
            guard let p = DeclarationPlanner.choose(pool, seed: day, recent: heard) else { return XCTFail("nothing picked on day \(day)") }
            XCTAssertFalse(heard.suffix(12).contains(p.id), "day \(day) repeats \(p.id)")
            XCTAssertNotEqual(p.id, yesterday)
            yesterday = p.id
            heard.removeAll { $0 == p.id }
            heard.append(p.id)
            heard = Array(heard.suffix(40))
        }
        // Not heard at all: it still moves on each day.
        XCTAssertNotEqual(DeclarationPlanner.choose(pool, seed: 20_000, recent: [])?.id, DeclarationPlanner.choose(pool, seed: 20_001, recent: [])?.id)
        // Two: never the one just heard. One: always it. None: nothing.
        let two = Array(pool.prefix(2))
        for seed in 0..<6 { XCTAssertEqual(DeclarationPlanner.choose(two, seed: seed, recent: ["m01"])?.id, "m02") }
        XCTAssertEqual(DeclarationPlanner.choose([pool[0]], seed: 3, recent: ["m01"])?.id, "m01")
        XCTAssertNil(DeclarationPlanner.choose([], seed: 3, recent: []))
    }

    /// Today's pick holds all day, and is never one from another mode.
    @MainActor func testTodaysPickHoldsAllDay() {
        let d = UserDefaults.standard, key = "declare.pick.morning"
        let saved = d.object(forKey: key)
        defer { d.set(saved, forKey: key) }
        d.removeObject(forKey: key)
        let first = DeclarationPlanner.pick(.morning, mode: "FAITH", paid: true)
        XCTAssertNotNil(first)
        XCTAssertEqual(DeclarationPlanner.pick(.morning, mode: "FAITH", paid: true)?.id, first?.id)
        XCTAssertEqual(d.string(forKey: key), "\(AppStore.dayKey())|\(first?.id ?? "")")
        if let wellness = DeclarationPlanner.pick(.morning, mode: "WELLNESS", paid: true) {
            XCTAssertEqual(wellness.mode, "WELLNESS")
        }
    }

    /// Grace says the lines and keeps the pauses; a bracketed note is never read aloud.
    @MainActor func testNoBracketNoteIsEverSpoken() {
        XCTAssertFalse(declarationSessions.isEmpty)
        for s in declarationSessions {
            let items = GraceSessionReader.items(s.script)
            let said = items.compactMap { item -> String? in
                if case .say(let t) = item { return t } else { return nil }
            }
            let pauses = items.filter { item -> Bool in
                if case .pause = item { return true } else { return false }
            }
            XCTAssertFalse(said.isEmpty, s.id)
            XCTAssertFalse(pauses.isEmpty, "\(s.id): the listener needs quiet to say each line back")
            for t in said { XCTAssertFalse(t.contains("[") || t.contains("]"), "\(s.id) would say: \(t)") }
        }
        // The markup: a note on its own line is skipped; pauses and guided breaths are quiet time.
        XCTAssertEqual(Sermon.parse("I am strong today.\n\n[Rests on Isaiah 41:10]\n\n[PAUSE 5 SECONDS]\n\n[BREATHE CALM 2]\n\nAmen."),
                       [.speech("I am strong today."), .pause(5), .pause(20), .speech("Amen.")])
    }

    /// The windows, times and reminder ids (apart from ListenPlanner's, so neither clears the other's).
    @MainActor func testWindowsTimesAndReminders() throws {
        typealias Slot = DeclarationPlanner.Slot
        XCTAssertNil(Slot.at(minute: 4 * 60 + 59))
        XCTAssertEqual(Slot.at(minute: 5 * 60), .morning)
        XCTAssertEqual(Slot.at(minute: 10 * 60 + 59), .morning)
        XCTAssertEqual(Slot.at(minute: 11 * 60), .midday)
        XCTAssertEqual(Slot.at(minute: 16 * 60 + 59), .midday)
        XCTAssertNil(Slot.at(minute: 18 * 60))
        XCTAssertEqual(Slot.at(minute: 19 * 60), .bedtime)
        XCTAssertEqual(Slot.at(minute: 23 * 60 + 59), .bedtime)
        let defaults: [Int] = [420, 750, 1290]   // 7:00, 12:30, 21:30
        XCTAssertEqual(Slot.allCases.map(\.defaultMinute), defaults)
        XCTAssertEqual(DeclarationPlanner.clamp(.bedtime, 120), 1140)    // 2:00 → 19:00
        XCTAssertEqual(DeclarationPlanner.clamp(.morning, 1380), 660)    // 23:00 → 11:00
        XCTAssertNil(Slot(category: "Morning"))
        let day = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 9)))
        XCTAssertEqual(DeclarationPlanner.notificationId(.morning, on: day), "declare.morning.2026-12-04")
        for s in Slot.allCases {
            XCTAssertTrue(s.range.contains(s.defaultMinute), s.label)
            XCTAssertEqual(Slot(category: s.category), s)
            XCTAssertFalse(DeclarationPlanner.notificationId(s, on: day).hasPrefix("listen."))
        }
    }

    /// Every new line on screen and in the reminders has its Spanish in es.json.gz, and so does every title.
    @MainActor func testSpanish() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("es.json.gz"))
        let spanish = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        let table = I18n.Table.parse(spanish)
        var lines = ["Faith Declarations", "Declarations", "Short, bold words for your day. Grace says each line; you say it back."]
        for s in DeclarationPlanner.Slot.allCases { lines += [s.label, s.notifyTitle] }
        for l in lines { XCTAssertNotEqual(table.translate(l, depth: 0), l, "no Spanish for \"\(l)\" in es.json.gz") }
        for s in declarationSessions {
            XCTAssertNotEqual(table.translate(s.title, depth: 0), s.title, "add the Spanish title of \(s.id) to es.json.gz")
        }
        XCTAssertEqual(table.translate("Every day at 7:00 AM · tap to change", depth: 0), "Todos los días a las 7:00 AM · toca para cambiar")
    }
}
