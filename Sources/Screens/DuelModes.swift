import Foundation

/// The kinds of Scripture Duel (Android's DuelModes.kt, kept the same so an iPhone and an Android phone can play any
/// of them together). Fill the Gap is the first duel: type the 3 missing words, 3 rounds. The others are multiple
/// choice: 5 rounds of 15 seconds, 5 points for a right answer plus up to 5 for speed, and the last round counts double.
/// A choice round's answer travels in blankedWords[0], so the rules check every kind the same way.
/// People are only matched with someone who picked the same kind.
enum DuelMode: String, CaseIterable, Identifiable {
    case blanks, whereIs = "where", finish, quiz, books, mix
    var id: String { rawValue }

    var title: String {
        switch self {
        case .blanks: "Fill the Gap"
        case .whereIs: "Where Is It Found?"
        case .finish: "Finish the Verse"
        case .quiz: "Bible Quiz"
        case .books: "Books of the Bible"
        case .mix: "Surprise Mix"
        }
    }
    var blurb: String {
        switch self {
        case .blanks: "Type the 3 missing words of a verse."
        case .whereIs: "See a verse and pick where it's found."
        case .finish: "Pick the words that complete the verse."
        case .quiz: "Questions from Genesis to Revelation."
        case .books: "Know your way around all 66 books."
        case .mix: "A different kind of question every round."
        }
    }
    var symbol: String {
        switch self {
        case .blanks: "square.and.pencil"
        case .whereIs: "mappin.and.ellipse"
        case .finish: "puzzlepiece"
        case .quiz: "questionmark.circle"
        case .books: "books.vertical"
        case .mix: "shuffle"
        }
    }
    var rounds: Int { self == .blanks ? 3 : 5 }
    var howItGoes: String { self == .blanks ? "3 rounds · type the words" : "5 rounds · 15 seconds each · the last counts double" }

    static func of(_ id: String) -> DuelMode { DuelMode(rawValue: id) ?? .blanks }
}

/// A well-known verse for the duels: the King James and Reina-Valera 1909 text exactly as in the app's Bibles.
struct DuelVerse: Decodable { let id, ref, esRef, en, es: String }

enum DuelContent {
    static let seconds = 15
    /// Written in the queue ("v"), and the least an opponent needs for verse rounds (Duels: `bigPool = p["v"].int >=
    /// DuelContent.version`), the same rule and number as Android's DuelContent.VERSION. 3: Android apps that carry the
    /// duel verse list now write 3, so an Android phone that sets up a duel makes verse rounds for this iPhone too. An
    /// opponent still at 2 (older Android, which can't show verse rounds, and older iPhones) gets quiz rounds instead.
    static let version: Int64 = 3
    static let choiceKinds = ["where", "finish", "quiz", "books"]

    static let books = [
        "Genesis", "Exodus", "Leviticus", "Numbers", "Deuteronomy", "Joshua", "Judges", "Ruth", "1 Samuel", "2 Samuel",
        "1 Kings", "2 Kings", "1 Chronicles", "2 Chronicles", "Ezra", "Nehemiah", "Esther", "Job", "Psalms", "Proverbs",
        "Ecclesiastes", "Song of Solomon", "Isaiah", "Jeremiah", "Lamentations", "Ezekiel", "Daniel", "Hosea", "Joel", "Amos",
        "Obadiah", "Jonah", "Micah", "Nahum", "Habakkuk", "Zephaniah", "Haggai", "Zechariah", "Malachi",
        "Matthew", "Mark", "Luke", "John", "Acts", "Romans", "1 Corinthians", "2 Corinthians", "Galatians", "Ephesians",
        "Philippians", "Colossians", "1 Thessalonians", "2 Thessalonians", "1 Timothy", "2 Timothy", "Titus", "Philemon",
        "Hebrews", "James", "1 Peter", "2 Peter", "1 John", "2 John", "3 John", "Jude", "Revelation",
    ]
    static let ntStart = 39   // Matthew
    static let first = "Which of these books comes first in the Bible?"
    static let last = "Which of these books comes last in the Bible?"
    static let inNT = "Which of these books is in the New Testament?"
    static let inOT = "Which of these books is in the Old Testament?"

    static let verses: [DuelVerse] = {
        guard let u = Bundle.main.url(forResource: "duel_verses", withExtension: "json"), let d = try? Data(contentsOf: u) else { return [] }
        return (try? JSONDecoder().decode([DuelVerse].self, from: d)) ?? []
    }()
    static func verse(_ id: String) -> DuelVerse? { verses.first { $0.id == id } }

    /// The Spanish of each quiz question: English question → [question, answer, wrong 1, wrong 2, wrong 3].
    static let quizSpanish: [String: [String]] = {
        guard let u = Bundle.main.url(forResource: "quiz_es", withExtension: "json"), let d = try? Data(contentsOf: u) else { return [:] }
        return (try? JSONDecoder().decode([String: [String]].self, from: d)) ?? [:]
    }()

    /// A quiz question, or one of its answers, in the player's language (the duel keeps the English).
    static func quizText(_ question: String, _ english: String) -> String {
        guard I18n.shared.spanish, let es = quizSpanish[question] else { return english }
        if english == question { return es.first ?? english }
        guard let q = BibleQuiz.all.first(where: { $0.q == question }), let i = ([q.a] + q.w).firstIndex(of: english), i + 1 < es.count else { return english }
        return es[i + 1]
    }

    static func text(_ v: DuelVerse) -> String { I18n.shared.spanish && !v.es.isEmpty ? v.es : v.en }
    static func ref(_ v: DuelVerse) -> String { I18n.shared.spanish && !v.esRef.isEmpty ? v.esRef : v.ref }

    /// A verse cut in two at the pause nearest its middle (a comma, semicolon or colon), else between words.
    static func split(_ text: String) -> (String, String) {
        let words = text.split(separator: " ").map(String.init)
        guard words.count >= 6 else { return (text, "") }
        let mid = text.count / 2
        var best = -1, bestGap = Int.max, pos = 0
        for i in 0..<(words.count - 1) {
            pos += words[i].count + 1
            let left = i + 1
            if left < 3 || words.count - left < 3 { continue }
            let pause = words[i].hasSuffix(",") || words[i].hasSuffix(";") || words[i].hasSuffix(":")
            let gap = abs(pos - mid) - (pause ? 1000 : 0)
            if gap < bestGap { bestGap = gap; best = left }
        }
        guard best > 0 else { return (text, "") }
        return (words[..<best].joined(separator: " "), words[best...].joined(separator: " "))
    }

    /// Points for a choice round: 5 for a right answer and up to 5 more for speed; the last round counts double.
    static func points(correct: Bool, elapsedMs: Int64, last: Bool) -> Int64 {
        guard correct else { return 0 }
        let bonus = min(5, max(0, 5 - Int64(max(0, elapsedMs) / 3000)))
        return (5 + bonus) * (last ? 2 : 1)
    }

    /// What a choice round asks, in the player's language: a short heading and the question itself.
    static func question(_ r: FSDoc) -> (String, String) {
        let id = r["verseId"].string, prompt = r["prompt"].string
        switch r["kind"].string {
        case "where": return (tr("Where is this verse found?"), verse(id).map { "“\(text($0))”" } ?? "")
        case "finish": return (tr("Finish the verse"), verse(id).map { "“\(split(text($0)).0) …”" } ?? "")
        case "quiz": return (tr("Bible Quiz"), quizText(prompt, prompt))
        default: return (tr("Books of the Bible"), tr(prompt))
        }
    }

    /// One answer of a choice round, as the player sees it.
    static func option(_ r: FSDoc, _ o: String) -> String {
        switch r["kind"].string {
        case "where": return verse(o).map { ref($0) } ?? o
        case "finish": return verse(o).map { "… " + split(text($0)).1 } ?? o
        case "quiz": return quizText(r["prompt"].string, o)
        default: return tr(o)
        }
    }

    /// The rounds of a new duel. bigPool: both players' apps know the bigger verse list (otherwise Fill the Gap keeps
    /// to the 21 verses every app has).
    static func buildRounds(_ mode: DuelMode, bigPool: Bool) -> [[String: FSValue]] {
        if mode == .blanks {
            let src: [(String, String)] = bigPool && verses.count >= 20 ? verses.map { ($0.id, $0.en) }
                : VerseMemory.all.filter { !$0.premium }.map { ($0.id, $0.text) }
            return src.shuffled().prefix(mode.rounds).map { blanksRound($0.0, $0.1) }
        }
        let kinds = mode == .mix ? Array((choiceKinds.shuffled() + [choiceKinds.randomElement()!]).prefix(mode.rounds))
            : Array(repeating: mode.rawValue, count: mode.rounds)
        var usedVerses = Set<String>(), usedQuiz = Set<Int>()
        return kinds.map { k -> [String: FSValue] in
            if (k == "where" || k == "finish") && verses.count < 8 { return quizRound(&usedQuiz) }
            switch k {
            case "where": return whereRound(&usedVerses)
            case "finish": return finishRound(&usedVerses)
            case "quiz": return quizRound(&usedQuiz)
            default: return booksRound()
            }
        }
    }

    private static let strip = CharacterSet(charactersIn: ",.;:'\"?!’‘")

    private static func base(_ fields: [String: FSValue]) -> [String: FSValue] {
        fields.merging(["player1AnswerMs": .int(0), "player1Correct": .int(-1), "player2AnswerMs": .int(0), "player2Correct": .int(-1)]) { a, _ in a }
    }

    private static func blanksRound(_ id: String, _ text: String) -> [String: FSValue] {
        let words = text.split(separator: " ").map(String.init)
        let ok = words.indices.filter { words[$0].trimmingCharacters(in: strip).count > 3 }
        let idx = (ok.count >= 3 ? ok : Array(words.indices)).shuffled().prefix(3).sorted()
        return base(["verseId": .string(id), "blankedWords": .array(idx.map { .string(words[$0].trimmingCharacters(in: strip)) })])
    }

    private static func choice(_ kind: String, verseId: String = "", prompt: String = "", options: [String], answer: String) -> [String: FSValue] {
        base(["verseId": .string(verseId), "blankedWords": .array([.string(answer)]), "kind": .string(kind),
              "prompt": .string(prompt), "options": .array(options.map { .string($0) })])
    }

    private static func bookOf(_ v: DuelVerse) -> String {
        guard let sp = v.ref.lastIndex(of: " ") else { return v.ref }
        return String(v.ref[..<sp])
    }

    private static func whereRound(_ used: inout Set<String>) -> [String: FSValue] {
        let v = (verses.filter { !used.contains($0.id) }.randomElement() ?? verses.randomElement())!
        used.insert(v.id)
        // One wrong answer from the same book when there is one, so the book alone doesn't give it away.
        let same = Array(verses.filter { $0.id != v.id && bookOf($0) == bookOf(v) }.shuffled().prefix(1))
        let others = Array((same + verses.filter { o in o.id != v.id && !same.contains { $0.id == o.id } }.shuffled()).prefix(3))
        return choice("where", verseId: v.id, options: (others.map(\.id) + [v.id]).shuffled(), answer: v.id)
    }

    private static func goodSplit(_ v: DuelVerse) -> Bool { !split(v.en).1.isEmpty && (v.es.isEmpty || !split(v.es).1.isEmpty) }

    private static func finishRound(_ used: inout Set<String>) -> [String: FSValue] {
        let pool = verses.filter(goodSplit).isEmpty ? verses : verses.filter(goodSplit)
        let v = (pool.filter { !used.contains($0.id) }.randomElement() ?? pool.randomElement())!
        used.insert(v.id)
        let others = pool.filter { $0.id != v.id }.shuffled().prefix(3)
        return choice("finish", verseId: v.id, options: (others.map(\.id) + [v.id]).shuffled(), answer: v.id)
    }

    private static func quizRound(_ used: inout Set<Int>) -> [String: FSValue] {
        let all = BibleQuiz.all
        guard !all.isEmpty else { return booksRound() }
        let i = (all.indices.filter { !used.contains($0) }.randomElement() ?? all.indices.randomElement())!
        used.insert(i)
        let q = all[i]
        return choice("quiz", prompt: q.q, options: (q.w + [q.a]).shuffled(), answer: q.a)
    }

    private static func booksRound() -> [String: FSValue] {
        switch Int.random(in: 0...3) {
        case 0:
            let four = Array(books.indices.shuffled().prefix(4))
            return choice("books", prompt: first, options: four.map { books[$0] }, answer: books[four.min()!])
        case 1:
            let four = Array(books.indices.shuffled().prefix(4))
            return choice("books", prompt: last, options: four.map { books[$0] }, answer: books[four.max()!])
        case 2:
            let nt = Int.random(in: ntStart..<books.count), ot = Array((0..<ntStart).shuffled().prefix(3))
            return choice("books", prompt: inNT, options: (ot + [nt]).shuffled().map { books[$0] }, answer: books[nt])
        default:
            let ot = Int.random(in: 0..<ntStart), nt = Array((ntStart..<books.count).shuffled().prefix(3))
            return choice("books", prompt: inOT, options: (nt + [ot]).shuffled().map { books[$0] }, answer: books[ot])
        }
    }
}
