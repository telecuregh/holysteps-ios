import XCTest
@testable import HolySteps

/// Daily motivation: the bundled library (shared with Android), the topic filters, the picker the widget uses, the
/// saved choice, and the new words in every certified language.
final class MotivationTests: XCTestCase {

    // MARK: The bundled library

    private func bundled() throws -> MotivationLibrary {
        try XCTUnwrap(MotivationLibrary.bundled(), "Resources/motivation_v1.json is missing or doesn't decode")
    }

    func testLibraryIsBundledAndWellFormed() throws {
        let lib = try bundled()
        XCTAssertEqual(lib.version, 1)
        XCTAssertFalse(lib.topics.isEmpty)
        XCTAssertFalse(lib.messages.isEmpty)
        let topicIds = lib.topics.map(\.id)
        XCTAssertEqual(Set(topicIds).count, topicIds.count, "duplicate topic ids")
        let messageIds = lib.messages.map(\.id)
        XCTAssertEqual(Set(messageIds).count, messageIds.count, "duplicate message ids")
        for id in topicIds {
            XCTAssertFalse(id.trimmingCharacters(in: .whitespaces).isEmpty)
            XCTAssertNotNil(id.range(of: #"^[a-z0-9_]+$"#, options: .regularExpression), "topic id \(id) should be lower_snake_case")
        }
        let known = Set(topicIds)
        for m in lib.messages { XCTAssertTrue(known.contains(m.topic), "message \(m.id) has unknown topic \(m.topic)") }
        for t in lib.topics {
            XCTAssertGreaterThanOrEqual(lib.messages.filter { $0.topic == t.id }.count, 7,
                                        "topic \(t.id) needs at least a week of messages")
        }
    }

    func testEveryLanguageIsPresent() throws {
        let lib = try bundled()
        for lang in MotivationLibrary.languages {
            for t in lib.topics {
                XCTAssertFalse((t.label[lang] ?? "").trimmingCharacters(in: .whitespaces).isEmpty, "topic \(t.id) has no \(lang) label")
                XCTAssertFalse((t.blurb[lang] ?? "").trimmingCharacters(in: .whitespaces).isEmpty, "topic \(t.id) has no \(lang) blurb")
            }
            for m in lib.messages {
                let s = (m.text[lang] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                XCTAssertFalse(s.isEmpty, "message \(m.id) has no \(lang) text")
                XCTAssertLessThanOrEqual(s.count, 220, "message \(m.id) (\(lang)) is too long for the widget")
                XCTAssertNil(s.range(of: #"\{\d+\}"#, options: .regularExpression), "message \(m.id) (\(lang)) has a placeholder")
            }
        }
        // A translation isn't the English left in place (short ones like "Amen." may legitimately match).
        for lang in MotivationLibrary.languages where lang != "en" {
            let same = lib.messages.filter { ($0.text[lang] ?? "") == ($0.text["en"] ?? "") && ($0.text["en"] ?? "").count > 25 }
            XCTAssertTrue(same.isEmpty, "\(lang) left in English: \(same.map(\.id))")
        }
    }

    func testFlagsLeaveSomethingForEveryMode() throws {
        let lib = try bundled()
        XCTAssertFalse(lib.offered(faith: true, teen: false).isEmpty)
        XCTAssertFalse(lib.offered(faith: false, teen: false).isEmpty, "Wellness mode needs at least one topic")
        XCTAssertFalse(lib.offered(faith: true, teen: true).isEmpty, "Teen Mode needs at least one topic")
        XCTAssertFalse(lib.offered(faith: false, teen: true).isEmpty, "Teen Mode in Wellness needs at least one topic")
        XCTAssertTrue(lib.topics.contains { $0.faith }, "Faith mode should have faith topics")
    }

    /// Wellness mode promises no Bible, prayer or Christian content anywhere.
    func testWellnessTopicsHaveNoFaithWords() throws {
        let lib = try bundled()
        let words = ["god", "jesus", "christ", "lord", "bible", "scripture", "pray", "prayer", "holy spirit", "psalm", "amen"]
        let wellness = Set(lib.topics.filter { !$0.faith }.map(\.id))
        for m in lib.messages where wellness.contains(m.topic) {
            let en = (m.text["en"] ?? "").lowercased()
            for w in words {
                XCTAssertNil(en.range(of: "\\b\(w)\\b", options: .regularExpression), "wellness message \(m.id) says \"\(w)\"")
            }
            XCTAssertTrue(m.ref == nil || m.ref?.isEmpty == true || !(m.ref ?? "").contains(":"),
                          "wellness message \(m.id) cites Scripture")
        }
        for t in lib.topics where !t.faith {
            let s = ((t.label["en"] ?? "") + " " + (t.blurb["en"] ?? "")).lowercased()
            for w in words { XCTAssertNil(s.range(of: "\\b\(w)\\b", options: .regularExpression), "wellness topic \(t.id) says \"\(w)\"") }
        }
    }

    // MARK: Filters

    private let sample = MotivationLibrary.decode(Data("""
    {"version":1,
     "topics":[
       {"id":"faith_a","faith":true,"teen":true,"label":{"en":"Faith A"},"blurb":{"en":"a"}},
       {"id":"faith_adult","faith":true,"teen":false,"label":{"en":"Faith adult"},"blurb":{"en":"b"}},
       {"id":"well_a","faith":false,"teen":true,"label":{"en":"Well A","de":"Gut A"},"blurb":{"en":"c"}},
       {"id":"well_adult","faith":false,"teen":false,"label":{"en":"Well adult"},"blurb":{"en":"d"}}],
     "messages":[
       {"id":"f1","topic":"faith_a","text":{"en":"F1"},"ref":"Psalm 1:1"},
       {"id":"f2","topic":"faith_a","text":{"en":"F2"}},
       {"id":"f3","topic":"faith_a","text":{"en":"F3"}},
       {"id":"f4","topic":"faith_a","text":{"en":"F4"}},
       {"id":"w1","topic":"well_a","text":{"en":"W1","de":"G1"}},
       {"id":"w2","topic":"well_a","text":{"en":"W2"}},
       {"id":"w3","topic":"well_a","text":{"en":"W3"}},
       {"id":"x1","topic":"well_adult","text":{"en":"X1"}}]}
    """.utf8))!

    func testFiltersHideFaithInWellnessAndAdultTopicsInTeenMode() {
        XCTAssertEqual(sample.offered(faith: true, teen: false).map(\.id), ["faith_a", "faith_adult", "well_a", "well_adult"])
        XCTAssertEqual(sample.offered(faith: false, teen: false).map(\.id), ["well_a", "well_adult"])
        XCTAssertEqual(sample.offered(faith: true, teen: true).map(\.id), ["faith_a", "well_a"])
        XCTAssertEqual(sample.offered(faith: false, teen: true).map(\.id), ["well_a"])
        XCTAssertEqual(sample.effectiveTopics(chosen: ["well_adult", "faith_a", "nope"], faith: false, teen: false), ["well_adult"])
        XCTAssertEqual(sample.effectiveTopics(chosen: ["faith_adult"], faith: true, teen: true), [])
    }

    func testLanguageKeysAndFallback() {
        XCTAssertEqual(MotivationLibrary.key(forAppLanguage: "en"), "en")
        XCTAssertEqual(MotivationLibrary.key(forAppLanguage: "es"), "es-419")
        XCTAssertEqual(MotivationLibrary.key(forAppLanguage: "es-ES"), "es-ES")
        XCTAssertEqual(MotivationLibrary.key(forAppLanguage: "es-MX"), "es-419")
        XCTAssertEqual(MotivationLibrary.key(forAppLanguage: "de"), "de")
        XCTAssertEqual(MotivationLibrary.key(forAppLanguage: "it"), "it")
        XCTAssertEqual(MotivationLibrary.key(forAppLanguage: "fr"), "en")
        XCTAssertEqual(MotivationLibrary.text(["en": "Hi", "de": "Hallo"], "de"), "Hallo")
        XCTAssertEqual(MotivationLibrary.text(["en": "Hi", "de": ""], "de"), "Hi")
        XCTAssertEqual(MotivationLibrary.text(["en": "Hi"], "it"), "Hi")
    }

    // MARK: Picker

    func testCivilDays() {
        XCTAssertEqual(MotivationPicker.daysFromCivil(year: 1970, month: 1, day: 1), 0)
        XCTAssertEqual(MotivationPicker.daysFromCivil(year: 2000, month: 3, day: 1), 11_017)
        XCTAssertEqual(MotivationPicker.daysFromCivil(year: 2026, month: 12, day: 16), 20_803)
        XCTAssertEqual(MotivationPicker.daysFromCivil(year: 2024, month: 3, day: 1) - MotivationPicker.daysFromCivil(year: 2024, month: 2, day: 28), 2)
    }

    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 16) -> (Date, Calendar) {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/New_York")!
        return (cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!, cal)
    }

    /// The same three parts of the day as Android's widget: from 5, 12 and 17 o'clock; before 5 is the evening before.
    func testPartsOfTheDayMatchAndroid() {
        let (early, c1) = at(4, 59)
        XCTAssertEqual(MotivationPicker.slotNow(early, calendar: c1).slot, .evening)
        XCTAssertEqual(MotivationPicker.slotNow(early, calendar: c1).day, 20_802)
        let (morning, c2) = at(5)
        XCTAssertEqual(MotivationPicker.slotNow(morning, calendar: c2).slot, .morning)
        XCTAssertEqual(MotivationPicker.slotNow(morning, calendar: c2).day, 20_803)
        let (noon, c3) = at(12)
        XCTAssertEqual(MotivationPicker.slotNow(noon, calendar: c3).slot, .afternoon)
        let (five, c4) = at(17)
        XCTAssertEqual(MotivationPicker.slotNow(five, calendar: c4).slot, .evening)
        let (late, c5) = at(23, 59)
        XCTAssertEqual(MotivationPicker.slotNow(late, calendar: c5).day, 20_803)
        XCTAssertEqual(MotivationPicker.slotIndex(.afternoon, day: 20_803), 62_410)
    }

    /// The smaller sizes: the message every other part of the day, numbered 0, 1, 2… across turns.
    func testTurnsAlternate() {
        var turns: [Int] = []
        for day in 100..<104 {
            for slot in MotivationPicker.DaySlot.allCases where MotivationPicker.motivationTurn(slot, day: day) {
                turns.append(MotivationPicker.counter(slot, day: day))
            }
        }
        XCTAssertEqual(turns.count, 6)
        XCTAssertEqual(turns, Array(turns.first!..<(turns.first! + 6)), "each turn gets the next message")
        XCTAssertTrue(MotivationPicker.motivationTurn(.afternoon, day: 0))
        XCTAssertFalse(MotivationPicker.motivationTurn(.morning, day: 0))
    }

    func testStrideSharesNoFactor() {
        XCTAssertEqual([1, 2, 3, 4, 6, 40, 41].map(MotivationPicker.stride), [1, 1, 2, 3, 5, 21, 21])
        for n in 3...300 {
            let s = MotivationPicker.stride(n)
            XCTAssertTrue(s > n / 2 && s < n)
            var a = s, b = n
            while b != 0 { (a, b) = (b, a % b) }
            XCTAssertEqual(a, 1, "stride \(s) for \(n)")
        }
    }

    /// The exact picks Android's MotivationContent.pick makes for the same library (worked out with its steps).
    func testSamePicksAsAndroid() {
        let lib = sample
        XCTAssertEqual((0..<12).map { MotivationPicker.pick(lib, topics: ["faith_a"], counter: $0)!.id },
                       ["f1", "f4", "f3", "f2", "f2", "f1", "f4", "f3", "f3", "f2", "f1", "f4"])
        XCTAssertEqual((0..<12).map { MotivationPicker.pick(lib, topics: ["faith_a", "well_a"], counter: $0)!.id },
                       ["f1", "w3", "f4", "w2", "f3", "w1", "f2", "w1", "f2", "w3", "f1", "w2"])
        XCTAssertEqual((0..<9).map { MotivationPicker.pick(lib, topics: ["well_a"], counter: $0)!.id },
                       ["w3", "w2", "w1", "w1", "w3", "w2", "w2", "w1", "w3"])
    }

    func testSameMomentGivesTheSameMessage() {
        for counter in 60_000..<60_100 {
            let a = MotivationPicker.pick(sample, topics: ["faith_a", "well_a"], counter: counter)
            XCTAssertNotNil(a)
            XCTAssertEqual(a, MotivationPicker.pick(sample, topics: ["faith_a", "well_a"], counter: counter))
        }
    }

    func testNoRepeatUntilATopicIsUsedUp() throws {
        let lib = try bundled()
        for t in lib.topics {
            let n = lib.messages.filter { $0.topic == t.id }.count
            for round in [0, 1, 7, 500] {
                let ids = (0..<n).map { MotivationPicker.pick(lib, topics: [t.id], counter: round * n + $0)!.id }
                XCTAssertEqual(Set(ids).count, n, "\(t.id) repeated a message in round \(round)")
            }
        }
        // With several topics, each topic still walks all of its messages before any repeat.
        let topics = lib.offered(faith: true, teen: false).map(\.id)
        var byTopic: [String: [String]] = [:]
        for c in 0..<(topics.count * 40) {
            let m = MotivationPicker.pick(lib, topics: topics, counter: c)!
            XCTAssertEqual(m.topic, topics[c % topics.count], "topics take turns")
            byTopic[m.topic, default: []].append(m.id)
        }
        for (t, ids) in byTopic { XCTAssertEqual(Set(ids).count, ids.count, "\(t) repeated before it was used up") }
    }

    func testNothingToShow() {
        XCTAssertNil(MotivationPicker.pick(sample, topics: [], counter: 1))
        XCTAssertNil(MotivationPicker.pick(sample, topics: ["faith_adult"], counter: 1), "a topic without messages")
        XCTAssertEqual(MotivationPicker.pick(sample, topics: ["faith_adult", "well_adult"], counter: 9)?.id, "x1")
    }

    func testVerseReferencesReadInTheAppLanguage() {
        XCTAssertEqual(MotivationRef.shown("Psalm 46:1 (KJV)", lang: "en"), "Psalm 46:1")
        XCTAssertEqual(MotivationRef.shown("Psalm 46:1 (KJV)", lang: "es-419"), "Salmo 46:1")
        XCTAssertEqual(MotivationRef.shown("Numbers 6:24–26 (KJV)", lang: "de"), "4. Mose 6:24–26")
        XCTAssertEqual(MotivationRef.shown("1 Peter 5:7 (KJV)", lang: "it"), "1 Pietro 5:7")
        XCTAssertEqual(MotivationRef.shown("James 1:5 (KJV)", lang: "es-ES"), "Santiago 1:5")
        XCTAssertEqual(MotivationRef.shown("Unknown Book 1:1", lang: "de"), "Unknown Book 1:1")
    }

    func testEveryBundledReferenceHasItsBookTranslated() throws {
        let lib = try bundled()
        for m in lib.messages {
            guard let ref = m.ref, !ref.isEmpty else { continue }
            let en = MotivationRef.shown(ref, lang: "en")
            XCTAssertFalse(en.contains("KJV"))
            for lang in ["de", "es-419", "es-ES", "it"] where !en.hasPrefix("Psalm ") || lang != "de" {
                XCTAssertNotEqual(MotivationRef.shown(ref, lang: lang), en, "no \(lang) book name for \(ref)")
            }
        }
        XCTAssertEqual(MotivationRef.english.count, MotivationRef.books["de"]!.count)
        XCTAssertEqual(MotivationRef.english.count, MotivationRef.books["es-419"]!.count)
        XCTAssertEqual(MotivationRef.english.count, MotivationRef.books["it"]!.count)
    }

    func testBundledLibraryPicksInEveryMode() throws {
        let lib = try bundled()
        for (faith, teen) in [(true, false), (false, false), (true, true), (false, true)] {
            let topics = lib.offered(faith: faith, teen: teen).map(\.id)
            for day in 20_800..<20_830 {
                for slot in MotivationPicker.DaySlot.allCases {
                    let m = try XCTUnwrap(MotivationPicker.pick(lib, topics: topics, counter: MotivationPicker.slotIndex(slot, day: day)))
                    let t = try XCTUnwrap(lib.topic(m.topic))
                    XCTAssertTrue(faith || !t.faith, "a faith message in Wellness mode")
                    XCTAssertTrue(!teen || t.teen, "an adult topic in Teen Mode")
                }
            }
        }
    }

    // MARK: Wellness reflections (no Bible text on the widget when Faith content is off)

    func testWellnessWordsFollowAndroid() {
        XCTAssertEqual(WellnessWords.morning.count, 12)
        XCTAssertEqual(WellnessWords.afternoon.count, 12)
        XCTAssertEqual(WellnessWords.evening.count, 12)
        // Android's wordFor: list[floorMod(slotDay + ordinal * 5, size)].
        XCTAssertEqual(WellnessWords.word(.morning, day: 20_803).text, WellnessWords.morning[20_803 % 12].text)
        XCTAssertEqual(WellnessWords.word(.afternoon, day: 20_803).text, WellnessWords.afternoon[(20_803 + 5) % 12].text)
        XCTAssertEqual(WellnessWords.word(.evening, day: 20_803).text, WellnessWords.evening[(20_803 + 10) % 12].text)
        XCTAssertEqual(WellnessWords.word(.morning, day: 0).text, "Start with one small thing done well. Momentum follows.")
        // Three parts of one day never repeat a word.
        for day in 0..<60 {
            let words = MotivationPicker.DaySlot.allCases.map { WellnessWords.word($0, day: day).text }
            XCTAssertEqual(Set(words).count, 3)
        }
    }

    /// Night Watch in Wellness mode: the evening's reflection, kept through the night until 5 AM.
    func testNightWatchUsesTheEveningReflection() {
        let (evening, cal) = at(21)
        XCTAssertEqual(WellnessWords.nightWord(at: evening, calendar: cal), WellnessWords.word(.evening, day: 20_803))
        let (afterMidnight, c2) = at(2, day: 17)
        XCTAssertEqual(WellnessWords.nightWord(at: afterMidnight, calendar: c2), WellnessWords.word(.evening, day: 20_803),
                       "after midnight keeps the evening before's word")
        let (morning, c3) = at(6, day: 17)
        XCTAssertEqual(WellnessWords.nightWord(at: morning, calendar: c3), WellnessWords.word(.evening, day: 20_804))
        XCTAssertTrue(WellnessWords.evening.contains(WellnessWords.nightWord(at: morning, calendar: c3)))
    }

    func testWellnessWordsHaveNoFaithWordsAndAreTranslated() {
        let faithWords = ["god", "jesus", "christ", "lord", "bible", "scripture", "pray", "prayer", "psalm", "amen", "verse"]
        let all = WellnessWords.morning + WellnessWords.afternoon + WellnessWords.evening
        for w in all {
            for f in faithWords {
                XCTAssertNil(w.text.lowercased().range(of: "\\b\(f)\\b", options: .regularExpression), "reflection says \"\(f)\": \(w.text)")
            }
        }
        for lang in ["de", "es-419", "es-ES", "it"] {
            let table = WellnessWords.translations[lang] ?? [:]
            for w in all {
                XCTAssertFalse((table[w.text] ?? "").isEmpty, "\(lang) has no reflection for \(w.text)")
                XCTAssertFalse((table[w.label] ?? "").isEmpty, "\(lang) has no label \(w.label)")
            }
            for k in ["Morning", "Afternoon", "Evening", "Reflection"] { XCTAssertNotNil(table[k], "\(lang) \(k)") }
        }
        XCTAssertEqual(WellnessWords.tr("Reflection", "en"), "Reflection")
    }

    // MARK: The saved choice

    func testOnNeedsATopicAndTheWidgetGetsTheChoice() throws {
        let lib = try bundled()
        let d = UserDefaults.hs
        let old = (d.object(forKey: MotivationSettings.onKey), d.object(forKey: MotivationSettings.topicsKey))
        defer {
            d.set(old.0, forKey: MotivationSettings.onKey); d.set(old.1, forKey: MotivationSettings.topicsKey)
            MotivationSettings.mirrorToWidget()
        }
        MotivationSettings.save(on: true, topics: [])
        XCTAssertFalse(MotivationSettings.on, "on with no topic must not stick")
        XCTAssertFalse(MotivationShared.read().on)

        let pick = try XCTUnwrap(MotivationSettings.offered.first).id
        MotivationSettings.save(on: true, topics: [pick, "not_a_topic"])
        XCTAssertTrue(MotivationSettings.on)
        XCTAssertEqual(MotivationSettings.topics, [pick])
        let shared = MotivationShared.read()
        XCTAssertTrue(shared.on)
        XCTAssertEqual(shared.topics, [pick])
        XCTAssertTrue(MotivationLibrary.languages.contains(shared.lang))
        XCTAssertEqual(shared.wellness, !ContentMode.isFaith)
        XCTAssertNotNil(lib.topic(pick))

        MotivationSettings.save(on: false, topics: [pick])
        XCTAssertFalse(MotivationSettings.on)
        XCTAssertEqual(MotivationSettings.topics, [pick], "turning it off keeps the topics for next time")
        XCTAssertFalse(MotivationShared.read().on)
    }

    /// The choice lives in the app's settings, so the encrypted backup carries it.
    func testChoiceIsInTheBackup() {
        XCTAssertFalse(Backup.isDeviceKey(MotivationSettings.onKey))
        XCTAssertFalse(Backup.isDeviceKey(MotivationSettings.topicsKey))
    }

    // MARK: Words

    static let newWords = [
        "Daily motivation on\nyour Home Screen",
        "The HolySteps widget can also show a short message of encouragement from topics you choose. It's off unless you turn it on, and you can change it anytime in Profile.",
        "Daily motivation",
        "On your Home Screen widget, from the topics you picked",
        "Show daily motivation",
        "On: the HolySteps widget shows a short message from the topics you pick.",
        "Off: the widget shows only today's verse.",
        "Off: the widget shows only the day's reflection.",
        "Pick one or more topics",
        "Choose at least one topic.",
        "To see it, add the HolySteps widget: touch and hold your Home Screen, tap Edit, then Add Widget.",
        "Daily motivation on your Home Screen",
        "Stays on this phone. Nothing is sent anywhere.",
        "Daily motivation widget"
    ]

    @MainActor func testNewWordsAreTranslated() {
        let old = I18n.shared.choice
        defer { I18n.shared.setChoice(old) }
        for choice in [I18n.Choice.de, .es419, .esES, .it] {
            I18n.shared.setChoice(choice)
            for line in Self.newWords {
                XCTAssertNotEqual(line, tr(line), "\(choice.rawValue) has no translation for: \(line)")
            }
        }
    }

    /// The choice rides in the sealed widget state (SharedState), next to what is already there, never in the clear.
    func testSharedChoiceKeepsTheOtherWidgetValues() {
        let s = MotivationShared.Settings(on: true, topics: ["a", "b"], lang: "de", wellness: true, teen: false, header: "MOTIVATION")
        let v = MotivationShared.applying(s, to: ["w.steps": NSNumber(value: 5), "w.faithUntil": NSNumber(value: 0)])
        XCTAssertEqual(MotivationShared.read(v), s)
        XCTAssertEqual((v["w.steps"] as? NSNumber)?.intValue, 5)
        XCTAssertEqual((v["w.wellness"] as? NSNumber)?.boolValue, true)
        XCTAssertFalse(MotivationShared.read([:]).on, "nothing handed over: off")
    }

    func testWidgetHeaderInEveryLanguage() {
        for lang in MotivationLibrary.languages { XCTAssertFalse(MotivationShared.header(lang).isEmpty) }
        XCTAssertEqual(MotivationShared.header("de"), "MOTIVATION", "German spells it the same")
        XCTAssertNotEqual(MotivationShared.header("it"), MotivationShared.header("en"))
        XCTAssertNotEqual(MotivationShared.header("es-419"), MotivationShared.header("en"))
    }
}
