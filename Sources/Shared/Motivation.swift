import Foundation

/// The daily-motivation library (Resources/motivation_v1.json, shared with Android): topics the person can choose at
/// sign-up or in Profile, and short messages for each, in every app language. Shared by the app (the topic picker)
/// and the verse widget (which shows one message from the chosen topics). Everything is in the bundle: no network.
struct MotivationLibrary: Decodable, Equatable {
    struct Topic: Decodable, Equatable, Identifiable {
        let id: String
        /// A faith topic (prayer, Scripture, God's promises): hidden in Wellness mode.
        let faith: Bool
        /// Suitable for teens: only these are offered in Teen Mode.
        let teen: Bool
        let label: [String: String]
        let blurb: [String: String]
    }
    struct Message: Decodable, Equatable, Identifiable {
        let id: String
        let topic: String
        let text: [String: String]
        /// A Scripture reference or a source, when the message has one.
        let ref: String?
    }

    let version: Int
    let topics: [Topic]
    let messages: [Message]

    static let resourceName = "motivation_v1"
    /// Every language the library must carry (the app's certified languages).
    static let languages = ["en", "es-419", "es-ES", "de", "it"]

    /// The library bundled with the app (or with the widget, inside the widget extension).
    static func bundled(_ bundle: Bundle = .main) -> MotivationLibrary? {
        guard let url = bundle.url(forResource: resourceName, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return decode(data)
    }

    static func decode(_ data: Data) -> MotivationLibrary? { try? JSONDecoder().decode(MotivationLibrary.self, from: data) }

    /// The library's language key for the app's language tag (I18n.language: "en", "es", "es-ES", "de", "it", ...).
    /// Latin American Spanish is "es" in the app and "es-419" in the library. Anything else reads English.
    static func key(forAppLanguage tag: String) -> String {
        switch tag {
        case "es", "es-419", "es-US", "es-MX": return "es-419"
        case "es-ES": return "es-ES"
        case "de": return "de"
        case "it": return "it"
        default:
            let lower = tag.lowercased()
            if lower.hasPrefix("es-es") || lower.hasPrefix("es_es") { return "es-ES" }
            if lower.hasPrefix("es") { return "es-419" }
            if lower.hasPrefix("de") { return "de" }
            if lower.hasPrefix("it") { return "it" }
            return "en"
        }
    }

    static func text(_ map: [String: String], _ lang: String) -> String {
        if let s = map[lang], !s.isEmpty { return s }
        return map["en"] ?? map.values.first ?? ""
    }

    /// Topics this person may see: faith topics only in Faith mode, and only teen topics in Teen Mode.
    func offered(faith: Bool, teen: Bool) -> [Topic] {
        topics.filter { (faith || !$0.faith) && (!teen || $0.teen) }
    }

    /// The chosen topics that are still allowed (a later switch to Wellness or Teen Mode drops the ones that don't fit),
    /// in the library's order.
    func effectiveTopics(chosen: [String], faith: Bool, teen: Bool) -> [String] {
        let wanted = Set(chosen)
        return offered(faith: faith, teen: teen).map(\.id).filter { wanted.contains($0) }
    }

    func topic(_ id: String) -> Topic? { topics.first { $0.id == id } }
}

/// Which message the widget shows: the same steps as Android's widget (ScriptureWidget.plan, MotivationContent.pick),
/// so the same day and part of the day give the same message on every phone. The day has three parts: morning
/// (5 to 12), afternoon (12 to 17) and evening (17 to 5; the hours after midnight still belong to the evening before).
/// The chosen topics take turns; inside a topic the messages are walked with a stride that shares no factor with the
/// topic's size, so no message repeats until every message of that topic has been shown, and each new round starts at
/// a different place.
enum MotivationPicker {
    enum DaySlot: Int, CaseIterable { case morning, afternoon, evening
        static func at(hour: Int) -> DaySlot { (5...11).contains(hour) ? .morning : (12...16).contains(hour) ? .afternoon : .evening }
        var startHour: Int { [5, 12, 17][rawValue] }
    }

    /// The part of the day and the local day it began (days since 1970-01-01), for `date`.
    static func slotNow(_ date: Date, calendar: Calendar = .current) -> (slot: DaySlot, day: Int) {
        let hour = calendar.component(.hour, from: date)
        let day = dayNumber(date, calendar: calendar)
        return (DaySlot.at(hour: hour), hour < 5 ? day - 1 : day)
    }

    /// Every part of every day has its own number.
    static func slotIndex(_ slot: DaySlot, day: Int) -> Int { day * 3 + slot.rawValue }

    /// On the smaller sizes the message takes turns with the verse: every other part of the day, so each part of the
    /// day gets both on alternate days. `counter` numbers those turns 0, 1, 2…
    static func motivationTurn(_ slot: DaySlot, day: Int) -> Bool { floorMod(slotIndex(slot, day: day), 2) == 1 }
    static func counter(_ slot: DaySlot, day: Int) -> Int { floorDiv(slotIndex(slot, day: day), 2) }

    /// The local calendar day as a count of days since 1970-01-01 (a civil date, so it doesn't move with time zones).
    static func dayNumber(_ date: Date, calendar: Calendar = .current) -> Int {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return daysFromCivil(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }

    /// Howard Hinnant's days_from_civil (proleptic Gregorian).
    static func daysFromCivil(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (month + 9) % 12
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    /// The message for the `counter`-th motivation turn, from `topics` (in the order given; topics without messages
    /// are skipped). Nil when there is nothing to show.
    static func pick(_ library: MotivationLibrary, topics: [String], counter: Int) -> MotivationLibrary.Message? {
        var byTopic: [String: [MotivationLibrary.Message]] = [:]
        for m in library.messages { byTopic[m.topic, default: []].append(m) }   // the file's order
        let ids = topics.filter { !(byTopic[$0]?.isEmpty ?? true) }
        guard !ids.isEmpty else { return nil }
        let c = floorMod(counter, Int.max)
        let topicId = ids[c % ids.count]
        let k = c / ids.count
        let list = byTopic[topicId]!
        let n = list.count
        let round = k / n, i = k % n
        let topicIndex = library.topics.firstIndex { $0.id == topicId } ?? -1
        let offset = floorMod(round &* 13 &+ topicIndex * 7, n)
        // Remainders before multiplying keep this from overflowing; the result is the same as (offset + i * stride) % n.
        return list[(offset + (i % n) * (stride(n) % n)) % n]
    }

    /// The smallest number above n/2 that shares no factor with n (1 for a topic of one or two messages).
    static func stride(_ n: Int) -> Int {
        if n <= 2 { return 1 }
        var s = n / 2 + 1
        while gcd(s, n) != 1 { s += 1 }
        return s
    }

    private static func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
    static func floorMod(_ a: Int, _ b: Int) -> Int { let r = a % b; return r < 0 ? r + b : r }
    static func floorDiv(_ a: Int, _ b: Int) -> Int { (a - floorMod(a, b)) / b }
}

/// A verse message's reference in the app's language: "Psalm 46:1 (KJV)" reads "Psalm 46:1" (the wording on screen is
/// the KJV only in English), with the book's name in German, Spanish or Italian. The widget can't use the app's
/// translation tables, so the names are here.
enum MotivationRef {
    static func shown(_ ref: String, lang: String) -> String {
        let plain = ref.replacingOccurrences(of: #"\s*\(KJV\)\s*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        guard lang != "en", let names = books[lang],
              let r = plain.range(of: #"^(.+?) (\d+(?::\d+)?(?:[–-]\d+(?::\d+)?)?)$"#, options: .regularExpression) else { return plain }
        let s = String(plain[r])
        guard let sp = s.range(of: #" \d"#, options: [.regularExpression, .backwards]) else { return plain }
        let book = String(s[..<sp.lowerBound]), rest = String(s[sp.lowerBound...])
        guard let i = english.firstIndex(of: book) else { return plain }
        return names[i] + rest
    }

    static let english = ["Genesis", "Exodus", "Numbers", "Deuteronomy", "Joshua", "Psalm", "Psalms", "Proverbs", "Ecclesiastes",
                          "Isaiah", "Jeremiah", "Lamentations", "Micah", "Zephaniah", "Matthew", "Mark", "Luke", "John", "Acts",
                          "Romans", "1 Corinthians", "2 Corinthians", "Galatians", "Ephesians", "Philippians", "Colossians",
                          "1 Thessalonians", "2 Thessalonians", "1 Timothy", "2 Timothy", "Hebrews", "James", "1 Peter",
                          "2 Peter", "1 John", "Revelation"]
    static let books: [String: [String]] = [
        "de": ["1. Mose", "2. Mose", "4. Mose", "5. Mose", "Josua", "Psalm", "Psalm", "Sprüche", "Prediger",
               "Jesaja", "Jeremia", "Klagelieder", "Micha", "Zephanja", "Matthäus", "Markus", "Lukas", "Johannes", "Apostelgeschichte",
               "Römer", "1. Korinther", "2. Korinther", "Galater", "Epheser", "Philipper", "Kolosser",
               "1. Thessalonicher", "2. Thessalonicher", "1. Timotheus", "2. Timotheus", "Hebräer", "Jakobus", "1. Petrus",
               "2. Petrus", "1. Johannes", "Offenbarung"],
        "es-419": spanish, "es-ES": spanish,
        "it": ["Genesi", "Esodo", "Numeri", "Deuteronomio", "Giosuè", "Salmo", "Salmi", "Proverbi", "Ecclesiaste",
               "Isaia", "Geremia", "Lamentazioni", "Michea", "Sofonia", "Matteo", "Marco", "Luca", "Giovanni", "Atti",
               "Romani", "1 Corinzi", "2 Corinzi", "Galati", "Efesini", "Filippesi", "Colossesi",
               "1 Tessalonicesi", "2 Tessalonicesi", "1 Timoteo", "2 Timoteo", "Ebrei", "Giacomo", "1 Pietro",
               "2 Pietro", "1 Giovanni", "Apocalisse"]
    ]
    private static let spanish = ["Génesis", "Éxodo", "Números", "Deuteronomio", "Josué", "Salmo", "Salmos", "Proverbios", "Eclesiastés",
                                  "Isaías", "Jeremías", "Lamentaciones", "Miqueas", "Sofonías", "Mateo", "Marcos", "Lucas", "Juan", "Hechos",
                                  "Romanos", "1 Corintios", "2 Corintios", "Gálatas", "Efesios", "Filipenses", "Colosenses",
                                  "1 Tesalonicenses", "2 Tesalonicenses", "1 Timoteo", "2 Timoteo", "Hebreos", "Santiago", "1 Pedro",
                                  "2 Pedro", "1 Juan", "Apocalipsis"]
}

/// What the app hands the widget about daily motivation, in the app group (this phone only; the app's own copy in its
/// settings is the one that goes into the encrypted backup).
enum MotivationShared {
    static let onKey = "w.motivationOn"
    static let topicsKey = "w.motivationTopics"
    static let langKey = "w.lang"
    static let wellnessKey = "w.wellness"
    static let teenKey = "w.teen"
    static let headerKey = "w.motivationHeader"

    struct Settings: Equatable {
        var on: Bool
        var topics: [String]
        /// The library's language key (MotivationLibrary.languages).
        var lang: String
        var wellness: Bool
        var teen: Bool
        /// The label over the message, from the app's translation of "Motivation" (as on Android's widget).
        var header: String = ""
    }

    /// The widget's view of the choice: opened from the sealed widget state (SharedState), like steps and the mode. Nothing
    /// about the person's topics is in the app group in the clear.
    static func read(_ v: [String: Any] = SharedState.values()) -> Settings {
        Settings(on: (v[onKey] as? NSNumber)?.boolValue ?? false, topics: v[topicsKey] as? [String] ?? [],
                 lang: v[langKey] as? String ?? MotivationLibrary.key(forAppLanguage: Locale.preferredLanguages.first ?? "en"),
                 wellness: (v[wellnessKey] as? NSNumber)?.boolValue ?? false, teen: (v[teenKey] as? NSNumber)?.boolValue ?? false,
                 header: v[headerKey] as? String ?? "")
    }

    /// `v` with the choice set (pure).
    static func applying(_ s: Settings, to v: [String: Any]) -> [String: Any] {
        var out = v
        out[onKey] = NSNumber(value: s.on); out[topicsKey] = s.topics; out[langKey] = s.lang
        out[wellnessKey] = NSNumber(value: s.wellness); out[teenKey] = NSNumber(value: s.teen); out[headerKey] = s.header
        return out
    }

    /// Called from the app: adds the choice to the sealed widget state (the other values stay).
    static func write(_ s: Settings) {
        SharedState.write(applying(s, to: SharedState.values()), to: SharedState.defaults, key: SharedKey.key(create: true))
    }

    /// The label over the message until the app has handed over its own (the widget can't use the app's tables).
    static func header(_ lang: String) -> String {
        ["en": "MOTIVATION", "es-419": "MOTIVACIÓN", "es-ES": "MOTIVACIÓN", "de": "MOTIVATION", "it": "MOTIVAZIONE"][lang] ?? "MOTIVATION"
    }
}
