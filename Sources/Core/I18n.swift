import Foundation
import SwiftUI

/// The app's languages, ported from the Android app's I18n.kt. English text stays in code. A certified Android pack
/// can be added as Resources/<locale>.json(.gz), with optional iOS-only additions in ios_<locale>.json. Text built
/// from parts ("Hi {0}, {1} steps today") is stored as a template and matched at run time. The old es.json.gz and
/// ios_es.json names remain supported so existing Spanish installs and tests do not change.
final class I18n: ObservableObject {
    enum Choice: String, CaseIterable, Identifiable {
        case system, en, de, es419 = "es-419", esES = "es-ES", ptBR = "pt-BR", fr, fil, it
        /// Source compatibility for older call sites. Persisted `es` is normalized to es-419 by `choice`.
        case es
        var id: String { rawValue }
        var label: String {
            switch self {
            case .system: return "Automatic"
            case .en: return "English"
            case .de: return "Deutsch"
            case .es, .es419: return "Español (Latinoamérica)"
            case .esES: return "Español (España)"
            case .ptBR: return "Português (Brasil)"
            case .fr: return "Français"
            case .fil: return "Filipino"
            case .it: return "Italiano"
            }
        }

        /// Languages appear in Settings only when their certified pack is actually in the app bundle.
        static let allCases: [Choice] = [.system, .en, .de, .es419, .esES, .ptBR, .fr, .fil, .it]
    }

    static let shared = I18n()
    static let preferenceKey = "hs_lang"

    /// The exact language tag the app shows (for example `en`, `es`, `es-ES`, or `pt-BR`).
    @Published private(set) var language: String = "en"
    var spanish: Bool { language == "es" || language.hasPrefix("es-") }

    private var tables: [String: Table] = [:]
    private let lock = NSLock()
    private var cache: [String: String] = [:]

    private init() {
        language = resolvedLanguage(for: choice, phoneLang: Locale.preferredLanguages.first ?? "en")
    }

    var choice: Choice {
        let saved = UserDefaults.hs.string(forKey: I18n.preferenceKey) ?? ""
        return saved == "es" ? .es419 : (Choice(rawValue: saved) ?? .system)
    }

    /// False only until the first-run language screen has been confirmed. Merely following the phone is not consent.
    var hasExplicitChoice: Bool { UserDefaults.hs.object(forKey: I18n.preferenceKey) != nil }

    var availableChoices: [Choice] {
        Choice.allCases.filter { $0 == .system || $0 == .en || hasPack(for: $0) }
    }

    /// Best bundled, certified choice for the phone. Unsupported phone languages safely recommend English.
    func suggestedChoice(phoneLang: String = Locale.preferredLanguages.first ?? "en") -> Choice {
        let wanted = I18n.resolve(.system, phoneLang: phoneLang)
        return availableChoices.first { choice in
            choice != .system && I18n.resolve(choice, phoneLang: "en") == wanted
        } ?? .en
    }

    func setChoice(_ c: Choice) {
        UserDefaults.hs.set(c.rawValue, forKey: I18n.preferenceKey)
        lock.lock(); cache.removeAll(); lock.unlock()
        language = resolvedLanguage(for: c, phoneLang: Locale.preferredLanguages.first ?? "en")
        // The widget's motivational message follows the app's language.
        MotivationSettings.mirrorToWidget()
    }

    static func resolve(_ c: Choice, phoneLang: String) -> String {
        switch c {
        case .en: return "en"
        case .de: return "de"
        case .es, .es419: return "es"
        case .esES: return "es-ES"
        case .ptBR: return "pt-BR"
        case .fr: return "fr"
        case .fil: return "fil"
        case .it: return "it"
        case .system:
            let tag = phoneLang.replacingOccurrences(of: "_", with: "-").lowercased()
            if tag.hasPrefix("es-es") { return "es-ES" }
            if tag.hasPrefix("es") { return "es" }
            if tag.hasPrefix("pt-br") { return "pt-BR" }
            if tag.hasPrefix("de") { return "de" }
            if tag.hasPrefix("fr") { return "fr" }
            if tag.hasPrefix("fil") || tag.hasPrefix("tl") { return "fil" }
            if tag.hasPrefix("it") { return "it" }
            return "en"
        }
    }

    private static func resourceNames(for language: String) -> [String] {
        switch language {
        case "es": return ["es-419.json.gz", "es-419.json", "es.json.gz", "es.json"]
        default: return ["\(language).json.gz", "\(language).json"]
        }
    }

    /// Loaded after everything else, so it wins: lines added after the shared packs were certified, and corrections
    /// to wrong certified lines (Bible book names, "Save"), taken from the specialist-reviewed Android packs where
    /// they exist. The certified .json.gz packs stay byte-for-byte as certified. Lines here were translated or
    /// corrected by Claude (AI) as localizer, matching the Android packs' wording; a native speaker's check is advised.
    private static func correctionsName(for language: String) -> String {
        "ios_corrections_\(language == "es" ? "es-419" : language).json"
    }

    /// The files read last for a language, in this order: reviewed iOS fixes to its certified pack (see entries(for:)),
    /// then the corrections.
    private static func overlayNames(for language: String) -> [String] {
        [language == "es" ? "ios_es-419.json" : "ios_\(language).json", correctionsName(for: language)]
    }

    private func hasPack(language: String) -> Bool {
        language == "en" || I18n.resourceNames(for: language).contains { Bundle.main.url(forResource: $0, withExtension: nil) != nil }
    }

    private func hasPack(for choice: Choice) -> Bool { hasPack(language: I18n.resolve(choice, phoneLang: "en")) }

    private func resolvedLanguage(for choice: Choice, phoneLang: String) -> String {
        let wanted = I18n.resolve(choice, phoneLang: phoneLang)
        return hasPack(language: wanted) ? wanted : "en"
    }

    /// The phone's language code to choose a Bible by: Spanish when the app is in Spanish.
    var bibleLang: String {
        spanish ? "es" : language.split(separator: "-").first.map(String.init) ?? "en"
    }

    /// The locale for dates and numbers follows the language selected in HolySteps.
    var locale: Locale {
        let identifiers = ["en": "en_US", "es": "es_US", "de": "de_DE", "es-ES": "es_ES",
                           "pt-BR": "pt_BR", "fr": "fr_FR", "fil": "fil_PH", "it": "it_IT"]
        return Locale(identifier: identifiers[language] ?? language)
    }

    /// The voice to read prompts in.
    var speechLanguage: String {
        ["en": "en-US", "es": "es-US", "de": "de-DE", "es-ES": "es-ES", "pt-BR": "pt-BR",
         "fr": "fr-FR", "fil": "fil-PH", "it": "it-IT"][language] ?? language
    }

    /// Exact language tag used by server-hosted catalogs. There is deliberately no silent English fallback: an
    /// English recording beside translated captions would sound as if HolySteps had localized audio when it had not.
    var contentLanguage: String { language }

    /// Bundled/remote Grace voices currently verified for this language. Other languages show translated captions
    /// and use the normal no-recording tone until a matching voice pack is released.
    var narrationVoice: String? {
        if language == "en" { return "af_heart" }
        if spanish { return "es_heart" }
        return nil
    }

    static func aiReplyInstruction(for language: String) -> String {
        let name: String
        switch language {
        case "de": name = "German"
        case "es": name = "natural, warm Latin American Spanish using the tú form"
        case "es-ES": name = "natural, warm Spanish as used in Spain using the tú form"
        case "pt-BR": name = "natural, warm Brazilian Portuguese"
        case "fr": name = "natural, warm French"
        case "fil": name = "natural, warm Filipino"
        case "it": name = "natural, warm Italian"
        default: return ""
        }
        let scripture = language.hasPrefix("es")
            ? " Quote Scripture from Reina-Valera 1909 only when you are certain of its exact wording."
            : " Do not invent a localized Scripture quotation; unless you are certain of exact public-domain wording, give the reference and clearly paraphrase it."
        return "\n\nIMPORTANT: The user reads HolySteps in \(name). Always reply in that language, regardless of the language of the instructions above.\(scripture)"
    }

    private func ensureTable(language: String) -> Table {
        lock.lock(); defer { lock.unlock() }
        if let t = tables[language] { return t }
        let t = Table.parse(Self.entries(for: language))
        tables[language] = t
        return t
    }

    /// The iOS-only Spanish files (Latin American Spanish, the app's first translation). ios_es_privacy.json holds the
    /// privacy and sharing lines and ios_es_patent.json the patent design-around lines (kept apart so they merge cleanly).
    /// ios_es_qa.json holds the lines the Dec 10 QA pass found in English (tools/es_missing.py lists any still missing).
    /// ios_es_cx.json holds the Dec 10 customer-experience lines (free week, help, Faith or Wellness setup, the short
    /// privacy summary).
    static let iosSpanishFiles = ["ios_es.json", "ios_es_privacy.json", "ios_es_patent.json", "ios_es_subpoena.json", "ios_es_walkcard.json", "ios_es_teen.json", "ios_es_duelchallenge.json", "ios_es_qa.json", "ios_es_faithfamily.json", "ios_es_kidsyear.json", "ios_es_parity.json", "ios_es_cx.json", "ios_es_ownbackup.json", "ios_es_milestones.json", "ios_es_localonly.json", "ios_es_treadmill.json", "ios_es_more.json"]

    private static func json(_ name: String) -> [String: String]? {
        guard let data = Bundle.main.resourceData(name) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: String]
    }

    /// Every Latin American Spanish line (the app's "es"): see entries(for:).
    static func spanishEntries() -> [String: String] { entries(for: "es") }

    /// Every line of one language.
    /// - es (Latin America): the shared Android es.json.gz, then the iOS-only files over it (they hold the iOS screens'
    ///   reviewed wording, e.g. "Back" is "Atrás", and the exact privacy lines App Review saw), then the certified
    ///   es-419 pack for lines neither has, then ios_es-419.json.
    /// - es-ES: the certified Spain pack; the Latin American lines above only fill what it doesn't have yet, so a Spain
    ///   line is never replaced; then ios_es-ES.json.
    /// - any other language: its certified pack, then ios_<language>.json.
    /// The last file of each (ios_<locale>.json) holds reviewed fixes to certified lines (for example "Back").
    static func entries(for language: String) -> [String: String] {
        var exact: [String: String] = [:]
        func applyIOSSpanish(fillOnlyAll: Bool) {
            for file in iosSpanishFiles {
                guard let obj = json(file) else { continue }
                // My Faith Family's table only fills words nobody translated yet ("Challenges" and "Walk Safety" keep their
                // app-wide Spanish elsewhere; the Faith Family screen reads its own table first, FFCopy). The Android-parity screens'
                // table (weekly report, church care, Mind Companion, plan lock) fills only too, so a short word like
                // "Sleep" keeps the Spanish it already has.
                let fillOnly = fillOnlyAll || file == "ios_es_faithfamily.json" || file == "ios_es_parity.json"
                for (k, v) in obj where !fillOnly || exact[k] == nil { exact[k] = v }
            }
        }
        if language == "es" {
            if let legacy = json("es.json.gz") ?? json("es.json") { exact = legacy }
            applyIOSSpanish(fillOnlyAll: false)
            // The certified es-419 pack adds the lines the tables above don't have yet. It doesn't replace them: some
            // of its short lines read wrongly on iOS screens ("Home" as "Casa", "John" left in English, "Back" as
            // "de vuelta"), and the iOS lines are the ones the Spanish tests and App Review saw.
            if let certified = json("es-419.json.gz") ?? json("es-419.json") {
                for (k, v) in certified where exact[k] == nil { exact[k] = v }
            }
        } else {
            for name in resourceNames(for: language) {
                if let obj = json(name) { exact = obj; break }
            }
            if language.hasPrefix("es-") {
                if let legacy = json("es.json.gz") ?? json("es.json") {
                    for (k, v) in legacy where exact[k] == nil { exact[k] = v }
                }
                applyIOSSpanish(fillOnlyAll: true)
            }
        }
        for name in overlayNames(for: language) {
            if let obj = json(name) { for (k, v) in obj { exact[k] = v } }
        }
        return exact
    }

    /// Loads the selected language table off the main thread so its first screen doesn't wait for it.
    func warmUp() {
        let selected = language
        guard selected != "en" else { return }
        DispatchQueue.global(qos: .userInitiated).async { _ = self.ensureTable(language: selected) }
    }

    /// The text in the app's language. English, unknown text (names, numbers) and blanks come back unchanged.
    func tr(_ s: String) -> String {
        if language == "en" || s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return s }
        lock.lock()
        if let hit = cache[s] { lock.unlock(); return hit }
        lock.unlock()
        let t = ensureTable(language: language)
        let out = t.translate(s, depth: 0)
        lock.lock()
        if cache.count < 20_000 { cache[s] = out }
        lock.unlock()
        return out
    }

    // MARK: - Table

    final class Table {
        struct Tpl {
            let en: String
            let es: String
            let regex: NSRegularExpression
            let literal: Int
        }

        private let exact: [String: String]
        private let templates: [Tpl]
        private let byPrefix: [String: [Tpl]]
        private lazy var upper: [String: String] = {
            var m: [String: String] = [:]
            m.reserveCapacity(exact.count)
            for (en, es) in exact where m[en.uppercased()] == nil { m[en.uppercased()] = es.uppercased() }
            return m
        }()

        static let ph = try! NSRegularExpression(pattern: #"\{(\d+)\}"#)
        private static let boundaries = [" · ", " — ", " – ", " • ", ". "]
        private static let separators = ["\n", " · ", " — ", " – ", " • ", " | ", ": ", ". ", ", "]
        private static let reference = try! NSRegularExpression(
            pattern: #"^((?:[1-3] )?[A-Z][a-z]+(?: of [A-Z][a-z]+| [A-Z][a-z]+)?) (\d+(?::\d+)?(?:[–-]\d+(?::\d+)?)?(?:, ?\d+(?:[–-]\d+)?)*)(.*)$"#,
            options: [.dotMatchesLineSeparators])
        private static let leadingNumber = try! NSRegularExpression(
            pattern: #"^([\d.,:/+%×x-]+\s*)(\D.*)$"#, options: [.dotMatchesLineSeparators])

        private static func key(_ en: String) -> String { en.hasPrefix("{") ? "" : String(en.prefix(2)) }

        init(exact: [String: String], templates: [Tpl]) {
            self.exact = exact
            self.templates = templates
            self.byPrefix = Dictionary(grouping: templates, by: { Table.key($0.en) })
        }

        static func parse(_ obj: [String: String]) -> Table {
            var exact: [String: String] = [:]
            exact.reserveCapacity(obj.count)
            var tpls: [Tpl] = []
            for (en, es) in obj {
                let ns = en as NSString
                let matches = ph.matches(in: en, range: NSRange(location: 0, length: ns.length))
                if matches.isEmpty { exact[en] = es; continue }
                let literal = ph.stringByReplacingMatches(in: en, range: NSRange(location: 0, length: ns.length), withTemplate: "")
                    .filter { $0.isLetter }.count
                if literal < 2 { continue }   // "{0} {1}" would match anything
                var pattern = "^"
                var last = 0
                for m in matches {
                    pattern += NSRegularExpression.escapedPattern(for: ns.substring(with: NSRange(location: last, length: m.range.location - last)))
                    pattern += "(.+?)"
                    last = m.range.location + m.range.length
                }
                pattern += NSRegularExpression.escapedPattern(for: ns.substring(from: last)) + "$"
                if let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) {
                    tpls.append(Tpl(en: en, es: es, regex: re, literal: literal))
                }
            }
            // Most specific first, so "Walked {0} km today" wins over "Walked {0}".
            tpls.sort { $0.literal > $1.literal }
            return Table(exact: exact, templates: tpls)
        }

        private static func fullMatch(_ re: NSRegularExpression, _ s: String) -> [String]? {
            let ns = s as NSString
            guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)),
                  m.range.location == 0, m.range.length == ns.length else { return nil }
            return (0..<m.numberOfRanges).map { i in
                let r = m.range(at: i)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            }
        }

        /// A whole-string template match ("Walked {0} km today"), or nil.
        private func templateMatch(_ s: String, depth: Int) -> String? {
            if depth > 3 { return nil }
            for list in [byPrefix[Table.key(s)] ?? [], byPrefix[""] ?? []] {
                for t in list {
                    guard let groups = Table.fullMatch(t.regex, s) else { continue }
                    let parts = Array(groups.dropFirst())
                    // A short pattern like "{0} and {1}" must not swallow whole sentences or "A · B" parts.
                    if parts.contains(where: { g in Table.boundaries.contains(where: { g.contains($0) }) }) { continue }
                    let done = parts.map { translate($0, depth: depth + 1) }
                    let es = t.es as NSString
                    var out = ""
                    var last = 0
                    for m in Table.ph.matches(in: t.es, range: NSRange(location: 0, length: es.length)) {
                        out += es.substring(with: NSRange(location: last, length: m.range.location - last))
                        let idx = Int(es.substring(with: m.range(at: 1))) ?? -1
                        out += (idx >= 0 && idx < done.count) ? done[idx] : es.substring(with: m.range)
                        last = m.range.location + m.range.length
                    }
                    out += es.substring(from: last)
                    return out
                }
            }
            return nil
        }

        func translate(_ s: String, depth: Int) -> String {
            if let hit = exact[s] { return hit }
            // Keep surrounding spaces: "  Done  ".
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.count != s.count && !trimmed.isEmpty {
                let inner = translate(trimmed, depth: depth)
                if inner != trimmed, let r = s.range(of: trimmed) {
                    return String(s[s.startIndex..<r.lowerBound]) + inner + String(s[r.upperBound...])
                }
                return s
            }
            // A quoted line: translate inside the quotes.
            if s.count > 2, let open = s.first, let close = s.last,
               (open == "\"" && close == "\"") || (open == "\u{201C}" && close == "\u{201D}") {
                let inner = String(s.dropFirst().dropLast())
                let done = translate(inner, depth: depth)
                if done != inner { return String(open) + done + String(close) }
            }
            if depth > 3 { return s }
            if let hit = templateMatch(s, depth: depth) { return hit }
            // Sentences joined into one paragraph ("A. B. C."): use the longest runs the table knows whole,
            // keeping each sentence's period, so a known two-sentence line still matches inside a longer body.
            if depth < 3, !s.contains("\n"), s.contains(". ") {
                let pieces = s.components(separatedBy: ". ")
                let sentences = pieces.indices.map { $0 < pieces.count - 1 ? pieces[$0] + "." : pieces[$0] }
                var out: [String] = []
                var i = 0
                var changed = false
                while i < sentences.count {
                    var j = sentences.count
                    var hit: String? = nil
                    while j > i {
                        let run = sentences[i..<j].joined(separator: " ")
                        if j - i == 1 {
                            let done = translate(run, depth: depth + 1)
                            if done != run { hit = done }
                        } else if !(i == 0 && j == sentences.count) {
                            hit = exact[run] ?? templateMatch(run, depth: depth + 1)
                        }
                        if hit != nil { break }
                        j -= 1
                    }
                    if let hit { out.append(hit); changed = true; i = j } else { out.append(sentences[i]); i += 1 }
                }
                if changed { return out.joined(separator: " ") }
            }
            // Text joined from known pieces: lines, "A · B", "A — B", "A: B", "A, B" and "3 steps".
            if depth < 3 {
                for sep in Table.separators where s.contains(sep) {
                    let parts = s.components(separatedBy: sep)
                    let done = parts.map { $0.trimmingCharacters(in: .whitespaces).isEmpty ? $0 : translate($0, depth: depth + 1) }
                    if done != parts { return done.joined(separator: sep) }
                }
                // Scripture references: "1 Corinthians 10:13" → "1 Corintios 10:13".
                if let g = Table.fullMatch(Table.reference, s), let book = exact[g[1]] {
                    return book + " " + g[2] + translate(g[3], depth: depth + 1)
                }
                if let g = Table.fullMatch(Table.leadingNumber, s) {
                    let rest = translate(g[2], depth: depth + 1)
                    if rest != g[2] { return g[1] + rest }
                }
            }
            // SHOUTED labels ("TODAY").
            if s.count > 1 && s == s.uppercased() && s != s.lowercased(), let hit = upper[s] { return hit }
            return s
        }
    }
}

/// Short form used across the app.
func tr(_ s: String) -> String { I18n.shared.tr(s) }

/// A line whose English is shared by two meanings ("Open" as a status, "Full" as a mode): looked up by its own key
/// ("status.open", "mode.full"; the same keys as Android), so each meaning gets its own translation. English shows `en`.
func trKey(_ key: String, en: String) -> String {
    let t = tr(key)
    return t == key ? tr(en) : t
}

/// A Text in the app's language, shown the way Android's Harmony Text shows it (ui/premium/Text.kt): emoji are left
/// out of words, and a label that is only an emoji becomes the matching outline icon.
func T(_ s: String) -> Text { D(tr(s), symbolFor: s) }

/// Shows text that's already in the app's language, with Android's emoji handling.
func D(_ s: String, symbolFor original: String? = nil) -> Text {
    let shown = Emoji.strip(s)
    if shown.trimmingCharacters(in: .whitespaces).isEmpty, !s.trimmingCharacters(in: .whitespaces).isEmpty {
        if let sym = Emoji.symbol((original ?? s).trimmingCharacters(in: .whitespaces)) { return Text(Image(systemName: sym)) }
        return Text(verbatim: "")
    }
    return Text(verbatim: shown)
}

enum Emoji {
    private static func isEmoji(_ v: UInt32) -> Bool {
        (0x1F000...0x1FAFF).contains(v) || (0x2600...0x2712).contains(v) || (0x2718...0x27BF).contains(v) || v == 0x2B50 || v == 0x2B06 ||
        (0x2194...0x21FF).contains(v) || v == 0xFE0F || v == 0x200D || v == 0x20E3 || (0xE0020...0xE007F).contains(v)
    }

    static func strip(_ s: String) -> String {
        guard s.unicodeScalars.contains(where: { $0.value >= 0x2190 }) else { return s }
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars where !isEmoji(u.value) { out.append(u) }
        var r = String(out).replacingOccurrences(of: #"[ \t]{2,}"#, with: " ", options: .regularExpression)
        r = r.replacingOccurrences(of: #"(?m)^ +| +$"#, with: "", options: .regularExpression)
        return r
    }

    /// Android's iconFor (Material outlined icons) as SF Symbols.
    static func symbol(_ e: String) -> String? {
        switch e.replacingOccurrences(of: "\u{FE0F}", with: "") {
        case "🔥": return "flame"
        case "🕊", "🙏", "🤲", "🙌": return "heart"
        case "👑", "🏆", "🥇", "🥈", "🥉", "🏅": return "rosette"
        case "🌿", "🌱", "🌳", "🌸", "🌼", "🌹": return "leaf"
        case "✨", "🌟", "⭐", "☀", "🌅", "🌄": return "sun.max"
        case "🎉": return "party.popper"
        case "🛡", "🔑", "⚔": return "shield"
        case "🔒": return "lock"
        case "👣", "🚶", "🏃", "👟", "🥾", "🦵": return "figure.walk"
        case "⚡", "🔋": return "bolt"
        case "📖", "📓", "📚", "✝": return "book"
        case "💬", "💭": return "bubble.left"
        case "✅": return "checkmark.circle"
        case "🌙", "😴", "🌗": return "moon"
        case "🎯": return "scope"
        case "💪", "🏋", "🤸": return "dumbbell"
        case "💛", "❤", "💗", "💞", "💚", "💓", "💔", "🤍", "💜": return "heart"
        case "📈", "📊": return "chart.line.uptrend.xyaxis"
        case "🤝": return "hands.clap"
        case "🎧", "🎙", "🎶", "🎵": return "headphones"
        case "🧭", "🗺", "📍": return "safari"
        case "🧠", "🧘": return "figure.mind.and.body"
        case "😊", "🙂": return "face.smiling"
        case "⚠", "🚨": return "exclamationmark.triangle"
        case "🎁": return "gift"
        case "🏠", "🏡": return "house"
        case "🛤", "🏞", "⛰", "🏔": return "mountain.2"
        case "🕯", "💡": return "lightbulb"
        case "📅", "📆", "🕒": return "calendar"
        case "💧", "🩸": return "drop"
        case "🌬": return "wind"
        case "🧩": return "puzzlepiece"
        case "🪞": return "person.crop.square"
        case "🤰": return "figure.stand"
        case "🍽": return "fork.knife"
        case "🪫": return "battery.25"
        case "🌧", "☁", "🌦": return "cloud"
        case "🌊": return "water.waves"
        case "🌌", "🌃": return "moon.stars"
        case "🔇": return "speaker.slash"
        case "🧸", "👶", "🍼": return "figure.and.child.holdinghands"
        case "🩺", "🏥": return "cross.case"
        case "📋", "📝", "✏", "✍": return "square.and.pencil"
        case "👤", "🧍", "👨", "👩": return "person"
        case "👨‍👩‍👧", "👪": return "person.3"
        case "🔁", "🔄", "↩": return "arrow.clockwise"
        case "🔔": return "bell"
        case "⛪", "🏛", "☦": return "building.columns"
        case "🗑": return "trash"
        case "📷": return "camera"
        case "⏱", "⏰": return "timer"
        case "🌐", "🌍": return "globe"
        case "🖼": return "photo"
        case "🔗": return "link"
        case "🖍": return "highlighter"
        case "⇄": return "arrow.left.arrow.right"
        case "↗": return "square.and.arrow.up"
        case "🔍": return "magnifyingglass"
        default: return nil
        }
    }
}
