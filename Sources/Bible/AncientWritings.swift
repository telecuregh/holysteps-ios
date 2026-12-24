import SwiftUI
import CryptoKit

/// Android's AncientWritings: 1 Enoch (R.H. Charles, 1913) and the 14 books of the Apocrypha (King James Version, 1769
/// text), public domain, kept apart from the 66 books. Downloaded once (holysteps.org/bible index "extras"), read offline.
enum AncientWritings {
    /// The id the Bible player reads these books under; Grace's packs are "bancient_<book>_<chapter>".
    static let id = "ANCIENT"
    /// The books once loaded, for the player (printed chapter numbers).
    @MainActor static var loaded: [Book] = []

    struct Book: Identifiable { let name: String; let chapters: [[String]]; let first: Int; var id: String { name } }
    struct Note { let about: String; let accepted: String }

    static let intro = "These books aren't among the 66 books found in many Bibles. Some churches read them as scripture, and many Christians value them as ancient writings. Each one says which Bibles include it."
    static let notes: [String: Note] = [
        "1 Enoch": Note(about: "Visions given to Enoch, Noah's great-grandfather: the Watchers, the flood and the coming judgment. Jude 1:14–15 quotes it.", accepted: "Scripture in the 81-book Bible of the church in Ethiopia. Other churches see it as a respected ancient writing, not scripture."),
        "1 Esdras": Note(about: "The return from exile retold, with the story of the three guards and the strength of truth.", accepted: "Scripture in some Bibles of 76 books or more."),
        "2 Esdras": Note(about: "Ezra's visions and his honest questions to God about suffering and justice.", accepted: "Scripture in some Bibles of 76 books or more; printed as an appendix in some 73-book Bibles."),
        "Tobit": Note(about: "A faithful family in exile, a journey with the angel Raphael, healing and a wedding.", accepted: "Scripture in Bibles of 73 books or more."),
        "Judith": Note(about: "A widow's courage and faith save her people from an invading army.", accepted: "Scripture in Bibles of 73 books or more."),
        "Additions to Esther": Note(about: "Prayers of Mordecai and Esther and letters added to the Greek book of Esther.", accepted: "Scripture in Bibles of 73 books or more (as part of Esther)."),
        "Wisdom of Solomon": Note(about: "On wisdom, righteousness and the hope of the righteous after death.", accepted: "Scripture in Bibles of 73 books or more."),
        "Sirach": Note(about: "Practical wisdom for daily life, like Proverbs: friendship, speech, work and honoring God.", accepted: "Scripture in Bibles of 73 books or more. Also called Ecclesiasticus."),
        "Baruch": Note(about: "A prayer of confession from exile, a poem on wisdom, and the Letter of Jeremiah (chapter 6).", accepted: "Scripture in Bibles of 73 books or more."),
        "Prayer of Azariah": Note(about: "The prayer and song of the three young men in the fiery furnace.", accepted: "Scripture in Bibles of 73 books or more (in Daniel 3)."),
        "Susanna": Note(about: "A faithful woman falsely accused, and young Daniel who proves her innocent.", accepted: "Scripture in Bibles of 73 books or more (Daniel 13)."),
        "Bel and the Dragon": Note(about: "Daniel exposes the false gods of Babylon.", accepted: "Scripture in Bibles of 73 books or more (Daniel 14)."),
        "Prayer of Manasseh": Note(about: "A wicked king's humble prayer of repentance (see 2 Chronicles 33).", accepted: "Scripture in some Bibles of 76 books or more."),
        "1 Maccabees": Note(about: "The Jewish revolt against Antiochus and the rededication of the temple remembered at Hanukkah.", accepted: "Scripture in Bibles of 73 books or more."),
        "2 Maccabees": Note(about: "The same years told with a focus on faithfulness, martyrdom and prayer for the dead.", accepted: "Scripture in Bibles of 73 books or more."),
    ]

    private static var dir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ancient")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d
    }

    static func load() async throws -> [Book] {
        let base = "https://holysteps.org/bible"
        var file: URL? = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))?.first { $0.pathExtension == "gz" }
        if let (d, _) = try? await URLSession.shared.data(from: URL(string: base + "/index.json")!),
           let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           let e = (o["extras"] as? [[String: Any]])?.first(where: { $0["id"] as? String == "ANCIENT" }),
           let name = e["file"] as? String, let sha = e["sha256"] as? String {
            let f = dir.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: f.path), let (bytes, r) = try? await URLSession.shared.data(from: URL(string: base + "/" + name)!),
               (r as? HTTPURLResponse)?.statusCode == 200,
               SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == sha {
                for old in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: old) }
                try? bytes.write(to: f)
            }
            if FileManager.default.fileExists(atPath: f.path) { file = f }
        }
        guard let f = file, let o = try JSONSerialization.jsonObject(with: try Data(contentsOf: f).gunzipped()) as? [String: Any],
              let books = o["books"] as? [[String: Any]] else { throw URLError(.notConnectedToInternet) }
        let list: [Book] = books.compactMap { b in
            guard let n = b["n"] as? String, let c = b["c"] as? [[String]] else { return nil }
            return Book(name: n, chapters: c, first: b["first"] as? Int ?? 1)
        }
        await MainActor.run { loaded = list }
        return list
    }

    /// The books as a Bible text, so the Bible player can read them (chapters numbered from 1; see `firstChapter`).
    static func asText() async throws -> Bible.Text {
        let books = try await load()
        return Bible.Text(id: id, name: "Other ancient writings", books: books.map { (name: $0.name, chapters: $0.chapters) }, local: [:])
    }

    /// The printed number of a book's first chapter (the Additions to Esther start at 10).
    @MainActor static func firstChapter(_ book: String) -> Int { loaded.first { $0.name == book }?.first ?? 1 }
}

struct AncientWritingsView: View {
    @State private var books: [AncientWritings.Book] = []
    @State private var failed = false
    @ObservedObject private var listening = BibleListening.shared
    /// Opened while Grace is reading one of these books (from the Now playing bar): go straight to that book, once.
    @State private var openReading = false
    @State private var autoOpened = false
    private var readingBook: AncientWritings.Book? {
        guard listening.active, listening.translation == AncientWritings.id else { return nil }
        return books.first { $0.name == listening.book }
    }

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    T("Other ancient writings").font(.hs(26)).foregroundStyle(HS.text).padding(.top, 8)
                    T(AncientWritings.intro).font(.hs(13)).foregroundStyle(HS.textSecondary)
                    if failed && books.isEmpty { T("Connect to the internet once to download these books.").font(.hs(14)).foregroundStyle(HS.textMuted) }
                    ForEach(books) { b in
                        NavigationLink { AncientReaderView(book: b) } label: {
                            GlassCard(padding: 14) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack { T(b.name).font(.hs(15, .semibold)).foregroundStyle(HS.text); Spacer(); D("\(b.chapters.count) ch").font(.hs(12)).foregroundStyle(HS.textMuted) }
                                    if let n = AncientWritings.notes[b.name] {
                                        T(n.about).font(.hs(12)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.leading)
                                        T(n.accepted).font(.hs(11)).foregroundStyle(HS.textMuted).multilineTextAlignment(.leading)
                                    }
                                }
                            }
                        }.buttonStyle(.plain)
                    }
                    T("1 Enoch: R.H. Charles, 1913. Apocrypha: King James Version (1769 text). Both public domain.").font(.hs(11)).foregroundStyle(HS.textSubtle).padding(.top, 8)
                }
                .padding(.horizontal, 20).padding(.bottom, 30)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $openReading) {
            if let b = readingBook { AncientReaderView(book: b) }
        }
        .task {
            do { books = try await AncientWritings.load() } catch { failed = true }
            if !autoOpened, readingBook != nil { autoOpened = true; openReading = true }
        }
    }
}

private struct AncientReaderView: View {
    let book: AncientWritings.Book
    @State private var ch = 0
    @ObservedObject private var listening = BibleListening.shared
    private var readingHere: Bool { listening.active && listening.translation == AncientWritings.id && listening.book == book.name }

    /// Grace reads every chapter, the same way she reads the King James Bible; listening is free, like Bible listening.
    private func listen(from v: Int) {
        BibleListening.shared.play(translation: AncientWritings.id, lang: "en", book: book.name, ch: ch + 1, fromVerse: v)
    }

    var body: some View {
        ZStack {
            HSBackground()
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            D("\(book.name) \(book.first + ch)").font(.hs(24)).foregroundStyle(HS.text).id("top")
                            if let n = AncientWritings.notes[book.name] { T(n.accepted).font(.hs(11)).foregroundStyle(HS.textMuted) }
                            Button { listen(from: 1) } label: {
                                T("🎧 Listen to this chapter").font(.hs(14, .semibold)).foregroundStyle(HS.gold)
                            }
                            .padding(.top, 2).padding(.bottom, 6)
                            ForEach(Array(book.chapters[ch].enumerated()), id: \.offset) { i, v in
                                if !v.isEmpty {
                                    let now = readingHere && listening.ch == ch + 1 && listening.verse == i + 1
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        D("\(i + 1)").font(.hs(11, .semibold)).foregroundStyle(HS.gold).frame(width: 22, alignment: .leading)
                                        D(v).font(.hs(17)).foregroundStyle(now ? HS.gold : HS.text).lineSpacing(6)
                                    }
                                    .contentShape(Rectangle())
                                    .onTapGesture { listen(from: i + 1) }
                                    .accessibilityHint(tr("Listen from this verse"))
                                }
                            }
                        }
                        .padding(20)
                    }
                    .onChange(of: ch) { _ in proxy.scrollTo("top", anchor: .top) }
                }
                HStack {
                    if ch > 0 { Button { ch -= 1 } label: { D("‹ " + tr("Chapter") + " \(book.first + ch - 1)").font(.hs(14, .semibold)).foregroundStyle(HS.gold) } }
                    Spacer()
                    if ch < book.chapters.count - 1 { Button { ch += 1 } label: { D(tr("Chapter") + " \(book.first + ch + 1) ›").font(.hs(14, .semibold)).foregroundStyle(HS.gold) } }
                }
                .padding(.horizontal, 20).padding(.vertical, 12).background(HS.cardFill)
                if listening.active && listening.translation == AncientWritings.id {
                    ListeningBar(onGoTo: { if listening.book == book.name { ch = max(0, listening.ch - 1) } })
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        // Opened while Grace is reading this book: start at her chapter.
        .onAppear { if readingHere && listening.ch >= 1 && listening.ch <= book.chapters.count { ch = listening.ch - 1 } }
        // Follow the player when Grace moves on to the next chapter of this book.
        .onChange(of: listening.ch) { c in
            if readingHere && listening.playing && c >= 1 && c <= book.chapters.count { ch = c - 1 }
        }
    }
}
