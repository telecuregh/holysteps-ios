import Foundation
import SwiftUI

/// The ONE list of words and phrases that mean someone may be thinking about suicide, self-harm or harming their baby
/// (English and Spanish), shared with Android: Resources/crisis_words.json is a copy of Android's
/// assets/crisis_words.json (CrisisWords.kt); keep the two files identical. Every place that checks text uses [matches]: the AI chats, the journal,
/// Testimony Wall posts and comments, and Cycle Circle posts. A match shows the private crisis card first, before any AI
/// reply and before any plan check.
///
/// Text is lowercased, curly quotes made straight, accents removed and spaces collapsed before matching, so every entry
/// is written without accents ("dano", "bebe"). Phrases that could also be everyday words ("kms" for kilometers,
/// "can't go on the trip", "will running hurt my baby?") are narrow regexes in the file's "patterns".
enum CrisisWords {
    /// Android's assets/crisis_words.json, copied as is: "words" (English and Spanish together) and "patterns".
    /// An older split form ("en", "es") is read too.
    private struct File: Decodable { let words: [String]?; let en: [String]?; let es: [String]?; let patterns: [String]? }

    /// Used only if the bundled file can't be read, so crisis help never silently stops.
    private static let fallback = [
        "kill myself", "suicide", "suicid", "self harm", "self-harm", "hurt myself", "want to die", "end it all", "end my life",
        "better off dead", "better off without me", "unalive", "don't want to live", "dont want to live",
        "matarme", "quitarme la vida", "quiero morir", "hacerme dano", "lastimarme", "autolesi", "acabar con todo", "no quiero vivir",
    ]

    private static let loaded: (words: [String], patterns: [NSRegularExpression]) = {
        guard let url = Bundle.main.url(forResource: "crisis_words", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return (fallback, []) }
        let words = ((file.words ?? []) + (file.en ?? []) + (file.es ?? [])).map { normalize($0) }.filter { !$0.isEmpty }
        let patterns = (file.patterns ?? []).compactMap { try? NSRegularExpression(pattern: $0) }
        return (words.isEmpty ? fallback : words, patterns)
    }()

    private static let spaces = try! NSRegularExpression(pattern: #"\s+"#)

    /// Lowercase, straight quotes, no accents (ñ becomes n), single spaces.
    static func normalize(_ text: String) -> String {
        let lower = text.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
        let plain = lower.folding(options: [.diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return spaces.stringByReplacingMatches(in: plain, range: NSRange(plain.startIndex..., in: plain), withTemplate: " ")
    }

    static func matches(_ text: String) -> Bool {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        let t = normalize(text)
        if loaded.words.contains(where: { t.contains($0) }) { return true }
        let range = NSRange(t.startIndex..., in: t)
        return loaded.patterns.contains { $0.firstMatch(in: t, range: range) != nil }
    }

    // The crisis card's words: the same in every country, no hotline names or numbers. HolySteps is used worldwide, so
    // the app never names a hotline or a number: it tells people to call their local emergency number or reach out to a
    // crisis line where they live, and links an international directory. Fixed words, translated through tr() (Spanish
    // in ios_es.json), never built from the phone's region, and no call button (no number to dial).
    static let guidance = "If you might act on these thoughts, call your local emergency number now, or reach out to a crisis line where you live."
    /// An international directory of free, confidential crisis lines by country, so the app itself names no number.
    static let directory = URL(string: "https://findahelpline.com")!
    static let findHelpline = "Find a helpline near you"
    static let findHelplineNote = "Opens an international directory of free, confidential crisis lines where you live."
    static let callLocal = "Call your local emergency number"

    // Shown when a community post or comment has crisis words, before anything is posted.
    static let communityHeld = "Nothing has been posted yet. Your words stay on this phone unless you choose to share them."
    static let communityShare = "Share it with the community"
    static let communityNotNow = "Not now"
}

/// The private crisis card for a community post or comment with crisis words (Testimony Wall, Cycle Circles). It shows
/// before anything is posted and before any plan check, for free and paid users alike. Nothing is shared unless the
/// person taps "Share it with the community" ([onShare], called before the sheet closes: present anything next from
/// the sheet's onDismiss); "Not now" posts nothing.
struct CommunityCrisisSheet: View {
    var onShare: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HSSheet(title: "You're not alone") {
            ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                CrisisHelpCard()
                T(CrisisWords.communityHeld).font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button { dismiss() } label: {
                        T(CrisisWords.communityNotNow).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.overlay(0.2), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    Button { dismiss(); onShare() } label: {
                        T(CrisisWords.communityShare).font(.hs(14, .semibold)).foregroundStyle(HS.text).multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.overlay(0.2), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(24)
            }
        }
    }
}
