import SwiftUI

/// The objectionable-content check every shared text goes through before it leaves the phone (App Review 1.2): posts,
/// comments, reading thoughts, circle notes, room titles, group names and display names. It refuses profanity and
/// slurs (whole words, any case, with common leetspeak like "sh1t" or "@ss"), links (http, www, name.com) and phone
/// numbers. Private notes that stay on the phone don't use it.
enum ContentFilter {
    static let message = "Please keep it kind. Remove links, phone numbers or offensive words."

    /// The friendly message to show when [text] can't be shared, or nil when it's fine.
    static func problem(_ text: String) -> String? { isClean(text) ? nil : tr(message) }

    static func isClean(_ text: String) -> Bool { !hasLink(text) && !hasPhone(text) && !hasBadWord(text) }

    // MARK: Words

    /// Offensive whole words (after folding case, accents and leetspeak).
    private static let words: Set<String> = [
        // English profanity and sexual insults
        "asshole", "assholes", "arsehole", "dumbass", "jackass", "smartass", "bastard", "bastards", "bollocks", "bullshit",
        "cocksucker", "dickhead", "dickheads", "dildo", "douche", "douchebag", "jizz", "pussy", "pussies", "tits", "titties",
        "twat", "twats", "wanker", "wankers", "whore", "whores", "skank", "thot", "fck", "fcking", "fuk", "fuq", "phuck",
        "wtf", "stfu", "kys", "sht", "biatch",
        // slurs
        "nigga", "niggas", "nigger", "niggers", "chink", "chinks", "spic", "spics", "kike", "kikes", "gook", "gooks",
        "wetback", "wetbacks", "beaner", "beaners", "raghead", "ragheads", "towelhead", "towelheads", "tranny", "trannies",
        "dyke", "dykes", "coon", "coons", "paki", "pakis", "fag", "fags", "faggot", "faggots", "retard", "retards", "retarded",
        // Spanish
        "puta", "putas", "puto", "putos", "pendejo", "pendeja", "pendejos", "pendejas", "cabron", "cabrona", "cabrones",
        "mierda", "verga", "marica", "maricon", "maricones", "culero", "culera", "joder",
    ]
    /// Words that are offensive however they end ("shitty", "bitches", "sluts").
    private static let prefixes = ["fuck", "shit", "bitch", "cunt", "slut", "motherf", "nigg", "chinga"]
    /// Words that are offensive anywhere inside a word ("motherfucker", "clusterfuck").
    private static let anywhere = ["fuck", "nigger", "nigga"]
    /// Real words the rules above would catch: KJV's shittim wood and shittah tree, snigger.
    private static let allowed: Set<String> = ["shittim", "shittah", "snigger", "sniggers", "sniggered", "sniggering"]

    private static let leet: [Character: Character] = ["0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "8": "b",
                                                       "@": "a", "$": "s", "!": "i", "|": "i", "+": "t"]

    static func hasBadWord(_ text: String) -> Bool {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).lowercased()
        for chunk in folded.split(whereSeparator: { $0.isWhitespace }) {
            // Punctuation at the ends is punctuation ("shit!"), except leet characters that start a word ("@ss", "$hit").
            var s = Substring(chunk)
            while let c = s.last, !c.isLetter, !c.isNumber, c != "$" { s = s.dropLast() }
            while let c = s.first, !c.isLetter, !c.isNumber, c != "@", c != "$" { s = s.dropFirst() }
            let mapped = String(s.map { leet[$0] ?? $0 })
            // The whole chunk with the symbols inside dropped ("f.u.c.k"), and each piece between them ("word,word").
            var tokens = [String(mapped.filter(\.isLetter))]
            tokens += mapped.split(whereSeparator: { !$0.isLetter }).map(String.init)
            for t in tokens where !t.isEmpty && !allowed.contains(t) {
                if bad(t) || bad(collapse(t, keep: 2)) || bad(collapse(t, keep: 1)) { return true }
            }
        }
        // "f u c k" spelled out with spaces.
        let letters = String(folded.map { leet[$0] ?? $0 }.filter(\.isLetter))
        return letters.contains("fuck")
    }

    private static func bad(_ t: String) -> Bool {
        !allowed.contains(t) && (words.contains(t) || prefixes.contains { t.hasPrefix($0) } || anywhere.contains { t.contains($0) })
    }

    /// "fuuuuck" -> "fuuck" (keep 2) or "fuck" (keep 1): a run of the same letter cut to [keep].
    private static func collapse(_ t: String, keep: Int) -> String {
        var out = "", run: Character?, count = 0
        for c in t {
            if c == run { count += 1 } else { run = c; count = 1 }
            if count <= keep { out.append(c) }
        }
        return out
    }

    // MARK: Links and phone numbers

    private static let linkPatterns = [
        #"(?i)\b(?:https?|ftp)://"#,
        #"(?i)\bwww\s*\."#,
        #"(?i)\b[a-z0-9][a-z0-9-]*\.(?:com|net|org|io|co|me|ly|gg|xyz|info|biz|app|link|tv|uk|ru|tk|site|online|shop|store|club|church|ng|gh|ca|au)\b"#,
        #"(?i)\bdot\s*(?:com|net|org)\b"#,
        #"(?i)\b(?:t\.me|wa\.me|bit\.ly)\b"#,
    ]
    static func hasLink(_ text: String) -> Bool {
        linkPatterns.contains { text.range(of: $0, options: .regularExpression) != nil }
    }

    /// Seven or more digits, with or without spaces, dashes, dots, brackets or a leading +.
    /// Dates ("2026-12-05", "12/05/2026") are left out first.
    static func hasPhone(_ text: String) -> Bool {
        let noDates = text.replacingOccurrences(of: #"\b\d{1,4}[-./]\d{1,2}[-./]\d{1,4}\b"#, with: " ", options: .regularExpression)
        return noDates.range(of: #"\+?\d(?:[\s\-.()]{0,3}\d){6,}"#, options: .regularExpression) != nil
    }
}

/// People this person chose not to see in shared spaces (church comments, reading thoughts, circle notes, Cycle
/// Circles, live rooms, duels and leagues). Kept on this phone only, in UserDefaults, as id -> the name they showed, so
/// Profile can list them with Unblock. Quiet: nobody is told. The Prayer Wall keeps its own list (WallModel.hidden).
@MainActor
final class BlockList: ObservableObject {
    static let shared = BlockList()
    private static let key = "blockedUids"
    @Published private(set) var people: [String: String] = (UserDefaults.standard.dictionary(forKey: BlockList.key) as? [String: String]) ?? [:] {
        didSet { UserDefaults.standard.set(people, forKey: Self.key) }
    }

    func isBlocked(_ id: String) -> Bool { !id.isEmpty && people[id] != nil }
    func block(_ id: String, name: String) {
        guard !id.isEmpty, id != AccountStore.shared.uid else { return }
        people[id] = String((name.isEmpty ? tr("Someone") : name).prefix(60))
    }
    func unblock(_ id: String) { people[id] = nil }
}

/// Reports to `contentReports`, the same shape and moderation queue the Cycle Circles and Prayer Wall reports use.
/// The admin console reviews them; content is removed and accounts ejected within 24 hours.
@MainActor
enum ContentReports {
    /// The reasons firestore.rules accepts, with what the person sees.
    static let reasons: [(id: String, label: String)] = [
        ("hate", "Hateful or offensive"), ("harassment", "Bullying or harassment"), ("sexual", "Sexual content"),
        ("violence", "Violence or threats"), ("selfharm", "Self-harm or suicide"), ("advice", "Harmful or false health advice"),
        ("spam", "Spam or a scam"), ("other", "Something else"),
    ]

    /// Sends one report. [kind] and [refPath] name what it's about (e.g. "churchComment" and its document path). Kinds
    /// the deployed rules don't know yet are sent as a reference-free report (kind "ai" shape, refPath "") that carries
    /// the real kind and path in its details, so the report always reaches the team.
    static func send(kind: String, refPath: String, authorUid: String, excerpt: String, reason: String = "other", details: String = "") async -> Bool {
        guard let uid = AccountStore.shared.uid else { return false }
        // Sealed-group content (CONTRACT 2.8): kind "sgItem", and never the author's account (only the words the
        // reporter chose to send, decrypted on their phone).
        let sealed = refPath.hasPrefix("sg/")
        let kind = sealed ? "sgItem" : kind
        // Duel challenge names (kind "dcName", refPath dc/…) carry no account either: the reviewer sees only the name.
        let author = sealed || refPath.hasPrefix("dc/") || authorUid == uid ? "" : String(authorUid.prefix(128))
        func fields(_ k: String, _ path: String, _ d: String) -> [String: FSValue] {
            ["reporterUid": .string(uid), "kind": .string(k), "reason": .string(reason), "refPath": .string(path),
             "authorUid": .string(author), "excerpt": .string(String(excerpt.prefix(2000))), "details": .string(String(d.prefix(500))),
             "status": .string("open")]
        }
        do {
            try await Firestore.commit([.createStamped("contentReports/\(Firestore.newId())", fields(kind, refPath, details), serverTime: ["createdAt"])])
            return true
        } catch FSError.denied where kind != "ai" {
            let d = "kind: \(kind); path: \(refPath)" + (details.isEmpty ? "" : "; \(details)")
            do {
                try await Firestore.commit([.createStamped("contentReports/\(Firestore.newId())", fields("ai", "", d), serverTime: ["createdAt"])])
                return true
            } catch { return false }
        } catch { return false }
    }

    static let thanks = "Thanks. The HolySteps team will look at it within 24 hours."
    static let failed = "Couldn't send the report. Check your connection and try again."
}

/// Report and Block for one person's shared content, as a menu's buttons (the Prayer Wall's pattern): Report sends it
/// to the team, Block hides everything from that person on this phone after a confirmation.
struct ReportBlockButtons: View {
    let kind: String
    let refPath: String
    let authorUid: String
    let authorName: String
    let excerpt: String
    /// Shown after a report: the thanks or the failure.
    var onReported: (String) -> Void = { _ in }
    var canBlock = true

    var body: some View {
        Menu(tr("Report")) {
            ForEach(ContentReports.reasons, id: \.id) { r in
                Button(tr(r.label)) {
                    Task {
                        let ok = await ContentReports.send(kind: kind, refPath: refPath, authorUid: authorUid, excerpt: excerpt, reason: r.id)
                        onReported(tr(ok ? ContentReports.thanks : ContentReports.failed))
                    }
                }
            }
        }
        if canBlock && !authorUid.isEmpty && authorUid != AccountStore.shared.uid {
            Button(tr("Block this person"), role: .destructive) { BlockList.shared.block(authorUid, name: authorName) }
        }
    }
}

/// Profile's list of blocked people, with Unblock.
struct BlockedPeopleView: View {
    @ObservedObject private var blocks = BlockList.shared
    @ObservedObject private var wall = WallModel.shared

    var body: some View {
        List {
            Section {
                if blocks.people.isEmpty {
                    T("You haven't blocked anyone.").foregroundStyle(HS.textMuted)
                }
                ForEach(blocks.people.sorted { $0.value < $1.value }, id: \.key) { entry in
                    HStack {
                        D(entry.value)
                        Spacer()
                        Button(tr("Unblock")) { blocks.unblock(entry.key) }.tint(HS.goldButton)
                    }
                }
            } footer: { T("Blocked people's posts, comments, notes, names and rooms are hidden on this phone. They aren't told.") }
            if !wall.hidden.isEmpty {
                Section {
                    HStack {
                        T(wall.hidden.count == 1 ? "1 person hidden on the Prayer Wall" : "\(wall.hidden.count) people hidden on the Prayer Wall")
                        Spacer()
                        Button(tr("Unblock all")) { wall.hidden = [] }.tint(HS.goldButton)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(HSBackground())
        .navigationTitle(tr("Blocked people"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
