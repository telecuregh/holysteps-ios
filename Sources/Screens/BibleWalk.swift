import SwiftUI
import HealthKit

/// Android's Walk through the Bible (BibleWalk.kt, BibleWalkScreen.kt): every kilometer walked since the start day opens
/// the next chapter, Genesis 1 to Revelation 22 (1,189 chapters). Walking opens chapters; reading them is up to her, and
/// both counts are kept. Steps come from Apple Health (summed since the start day) plus walks logged by hand.
enum BibleWalk {
    static let books: [(String, Int)] = [
        ("Genesis", 50), ("Exodus", 40), ("Leviticus", 27), ("Numbers", 36), ("Deuteronomy", 34), ("Joshua", 24),
        ("Judges", 21), ("Ruth", 4), ("1 Samuel", 31), ("2 Samuel", 24), ("1 Kings", 22), ("2 Kings", 25),
        ("1 Chronicles", 29), ("2 Chronicles", 36), ("Ezra", 10), ("Nehemiah", 13), ("Esther", 10), ("Job", 42),
        ("Psalms", 150), ("Proverbs", 31), ("Ecclesiastes", 12), ("Song of Solomon", 8), ("Isaiah", 66), ("Jeremiah", 52),
        ("Lamentations", 5), ("Ezekiel", 48), ("Daniel", 12), ("Hosea", 14), ("Joel", 3), ("Amos", 9),
        ("Obadiah", 1), ("Jonah", 4), ("Micah", 7), ("Nahum", 3), ("Habakkuk", 3), ("Zephaniah", 3),
        ("Haggai", 2), ("Zechariah", 14), ("Malachi", 4), ("Matthew", 28), ("Mark", 16), ("Luke", 24),
        ("John", 21), ("Acts", 28), ("Romans", 16), ("1 Corinthians", 16), ("2 Corinthians", 13), ("Galatians", 6),
        ("Ephesians", 6), ("Philippians", 4), ("Colossians", 4), ("1 Thessalonians", 5), ("2 Thessalonians", 3), ("1 Timothy", 6),
        ("2 Timothy", 4), ("Titus", 3), ("Philemon", 1), ("Hebrews", 13), ("James", 5), ("1 Peter", 5),
        ("2 Peter", 3), ("1 John", 5), ("2 John", 1), ("3 John", 1), ("Jude", 1), ("Revelation", 22)
    ]
    static let total = books.reduce(0) { $0 + $1.1 }
    static let strideKm = 0.000762
    static var stepsPerChapter: Int { Int(1 / strideKm) }

    static func chapter(_ n: Int) -> (book: String, ch: Int) {
        var left = min(max(n, 1), total)
        for b in books { if left <= b.1 { return (b.0, left) }; left -= b.1 }
        return (books.last!.0, books.last!.1)
    }
    /// The Faith tile's line (Android's bibleWalkSubtitle), from the chapters opened when the walk was last looked at.
    static var faithSubtitle: String {
        let d = UserDefaults.hs
        let started = !(d.string(forKey: "bibleWalkStart") ?? "").isEmpty, unlocked = d.integer(forKey: "bibleWalkUnlocked")
        if !started {
            return d.string(forKey: "distanceUnit") == "km" ? tr("1 km walked = 1 chapter opened, Genesis to Revelation")
                : tr("About 1,300 steps opens each chapter, Genesis to Revelation")
        }
        if unlocked >= total { return tr("You walked through the whole Bible!") }
        if unlocked == 0 { return tr("Walking toward Genesis 1") }
        return tr("In {0} · {1} of {2} chapters").replacingOccurrences(of: "{0}", with: label(unlocked))
            .replacingOccurrences(of: "{1}", with: unlocked.formatted()).replacingOccurrences(of: "{2}", with: total.formatted())
    }

    static func label(_ n: Int) -> String { let c = chapter(n); return c.book == "Psalms" ? "Psalm \(c.ch)" : "\(c.book) \(c.ch)" }
    static func booksDone(_ chapters: Int) -> Int {
        var left = chapters, done = 0
        for b in books { if left < b.1 { break }; left -= b.1; done += 1 }
        return done
    }
    static func milestone(_ chapters: Int) -> String? {
        guard chapters > 0 else { return nil }
        if chapters >= total { return "You walked through the whole Bible, Genesis to Revelation!" }
        let c = chapter(chapters)
        guard let b = books.first(where: { $0.0 == c.book }), c.ch == b.1 else { return nil }
        switch c.book {
        case "Deuteronomy": return "You walked through the Law, Genesis to Deuteronomy!"
        case "Malachi": return "You walked through the whole Old Testament!"
        case "John": return "You walked through all four Gospels!"
        case "Psalms": return "You walked through all 150 Psalms!"
        default: return "You finished \(c.book)!"
        }
    }
    struct Progress { let started: Bool; let km: Double; let unlocked, read, stepsToNext: Int
        var waiting: Int { max(0, unlocked - read) }; var fraction: Double { Double(unlocked) / Double(total) } }
    static func progress(steps: Int, started: Bool, read: Int) -> Progress {
        guard started else { return Progress(started: false, km: 0, unlocked: 0, read: 0, stepsToNext: stepsPerChapter) }
        let km = Double(max(0, steps)) * strideKm
        let unlocked = min(max(Int(km), 0), total)
        let next = unlocked >= total ? 0 : max(1, Int((Double(unlocked + 1) - km) / strideKm))
        return Progress(started: true, km: km, unlocked: unlocked, read: min(max(read, 0), unlocked), stepsToNext: next)
    }
}

@MainActor
final class BibleWalkModel: ObservableObject {
    @SealedStorage("bibleWalkStart") var start = ""          // dayKey
    @SealedStorage("bibleWalkRead") var read = 0
    @SealedStorage("bibleWalkSeen") var seen = 0
    @Published var steps = 0
    @Published var celebrate: String?
    private let health = HKHealthStore()

    var progress: BibleWalk.Progress { BibleWalk.progress(steps: steps, started: !start.isEmpty, read: read) }

    func refresh() async {
        guard let from = AppStore.date(fromKey: start) else { steps = 0; return }
        var total = 0
        if HKHealthStore.isHealthDataAvailable(), let type = HKQuantityType.quantityType(forIdentifier: .stepCount) {
            total = await withCheckedContinuation { (c: CheckedContinuation<Int, Never>) in
                let q = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: HKQuery.predicateForSamples(withStart: from, end: Date()),
                                          options: .cumulativeSum) { _, s, _ in c.resume(returning: Int(s?.sumQuantity()?.doubleValue(for: .count()) ?? 0)) }
                health.execute(q)
            }
        }
        let manual = (UserDefaults.hs.dictionary(forKey: "manualSteps") as? [String: Int] ?? [:]).filter { $0.key >= start }.values.reduce(0, +)
        if total > 0 { Task { @MainActor in await SharedCounts.shared.send("steps_sync") } }
        steps = total + manual
        let u = progress.unlocked
        UserDefaults.hs.set(u, forKey: "bibleWalkUnlocked")
        if u > seen { celebrate = (seen + 1...u).reversed().lazy.compactMap { BibleWalk.milestone($0) }.first; seen = u }
    }
    func begin() { start = AppStore.dayKey(); read = 0; seen = 0; steps = 0 }
    func markRead(_ yes: Bool) { read = min(max(read + (yes ? 1 : -1), 0), progress.unlocked) }
}

struct BibleWalkView: View {
    @StateObject private var m = BibleWalkModel()
    @State private var reading: Int?
    @State private var restart = false
    @State private var walk = false
    @SealedStorage("distanceUnit") private var unit = "mi"
    private var miles: Bool { unit != "km" }

    var body: some View {
        let p = m.progress
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    GlassCard(glow: HS.goldButton, warm: true) {
                        VStack(alignment: .leading, spacing: 4) {
                            T("📖 WALK THROUGH THE BIBLE").font(.hs(11, .semibold)).tracking(1.4).foregroundStyle(HS.peach)
                            D(!p.started ? tr(miles ? "About 1,300 steps, one chapter" : "One kilometer, one chapter")
                              : p.unlocked == 0 ? tr("Genesis 1 is \(p.stepsToNext.formatted()) steps away")
                              : tr("You've walked into \(BibleWalk.label(p.unlocked))")).font(.hs(24, .light)).foregroundStyle(HS.text)
                                .accessibilityAddTraits(.isHeader)
                            ItalicAccent(text: "step by step through Scripture", size: 18)
                            D(tr(miles ? "Every 1,300 steps or so (about 0.6 mile)" : "Every kilometer you walk")
                              + " " + tr("opens the next chapter, from Genesis to Revelation: {0} chapters, {1}. About {2} steps a chapter, wherever you walk.")
                                .replacingOccurrences(of: "{0}", with: BibleWalk.total.formatted())
                                .replacingOccurrences(of: "{1}", with: miles ? String(format: "%.0f mi", Double(BibleWalk.total) * 0.621371) : "\(BibleWalk.total.formatted()) km")
                                .replacingOccurrences(of: "{2}", with: BibleWalk.stepsPerChapter.formatted()))
                                .font(.hs(13)).lineSpacing(4).foregroundStyle(HS.textSecondary).padding(.top, 4)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 8)

                    if !p.started {
                        GoldButton(title: "Start at Genesis 1 today") { m.begin() }.padding(20)
                    } else {
                        progressCard(p)
                        readingCard(p)
                        T("The books").font(.hs(16, .bold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                            .padding(.leading, 20).padding(.top, 12).padding(.bottom, 4)
                        books(p)
                        Button { restart = true } label: {
                            T(p.unlocked >= BibleWalk.total ? "Walk through the Bible again" : "Start over at Genesis 1").font(.hs(14)).foregroundStyle(HS.peach)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.overlay(0.25), lineWidth: 1))
                        }
                        .buttonStyle(.plain).padding(20)
                    }
                }
                .padding(.bottom, 100)
            }
            .refreshable { await m.refresh() }
        }
        .task { await m.refresh() }
        .navigationDestination(isPresented: $walk) { WalkSetupView() }
        .sheet(item: Binding(get: { reading.map { WalkChapter(n: $0) } }, set: { reading = $0?.n })) { c in
            let ch = BibleWalk.chapter(c.n)
            NavigationStack { BibleReaderView(startBook: ch.book, startCh: ch.ch) }
        }
        .alert(tr("Start again at Genesis 1?"), isPresented: $restart) {
            Button(tr("Start again")) { m.begin() }
            Button(tr("Not now"), role: .cancel) {}
        } message: { T("Your walk through the Bible starts over from today. Chapters you opened and read so far are cleared.") }
        .alert(Text(tr(m.celebrate ?? "")), isPresented: Binding(get: { m.celebrate != nil }, set: { if !$0 { m.celebrate = nil } })) {
            Button(tr("Amen")) { m.celebrate = nil }
        }
    }

    private func progressCard(_ p: BibleWalk.Progress) -> some View {
        let finished = p.unlocked >= BibleWalk.total
        let walked = miles ? String(format: "%.1f mi", p.km * 0.621371) : String(format: "%.1f km", p.km)
        return GlassCard(glow: HS.goldButton) {
            VStack(alignment: .leading, spacing: 0) {
                HSProgressBar(progress: p.fraction)
                Spacer().frame(height: 8)
                D(tr("{0} of {1} chapters · {2} of 66 books · {3} walked")
                    .replacingOccurrences(of: "{0}", with: p.unlocked.formatted()).replacingOccurrences(of: "{1}", with: BibleWalk.total.formatted())
                    .replacingOccurrences(of: "{2}", with: "\(BibleWalk.booksDone(p.unlocked))").replacingOccurrences(of: "{3}", with: walked))
                    .font(.hs(13, .semibold)).foregroundStyle(HS.text)
                if !finished {
                    D(tr("{0} more steps opens {1}.").replacingOccurrences(of: "{0}", with: p.stepsToNext.formatted())
                        .replacingOccurrences(of: "{1}", with: BibleWalk.label(p.unlocked + 1)))
                        .font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                Spacer().frame(height: 6)
                D(tr("Started {0}. It's always on: every step you take counts, whether you record a walk or not.")
                    .replacingOccurrences(of: "{0}", with: startedLabel))
                    .font(.hs(11)).foregroundStyle(HS.textSubtle)
                if StepsModel.shared.available && StepsModel.shared.asked {
                    AppleHealthBadge(text: "Steps from Apple Health").padding(.top, 6)
                }
                if !finished {
                    Spacer().frame(height: 10)
                    GoldButton(title: "Start a walk") { walk = true }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 20).padding(.vertical, 8)
    }

    private func readingCard(_ p: BibleWalk.Progress) -> some View {
        let finished = p.unlocked >= BibleWalk.total
        return GlassCard {
            VStack(alignment: .leading, spacing: 0) {
                T("Your reading").font(.hs(16, .bold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                Spacer().frame(height: 4)
                if p.waiting > 0 {
                    let next = p.read + 1
                    D(tr("Next to read: \(BibleWalk.label(next))") + (p.waiting > 1 ? " · " + tr("\(p.waiting) chapters ready") : ""))
                        .font(.hs(14)).foregroundStyle(HS.textSecondary)
                    Spacer().frame(height: 10)
                    HStack(spacing: 10) {
                        Button { reading = next } label: {
                            D(tr("Read \(BibleWalk.label(next))")).font(.hs(14, .semibold)).foregroundStyle(HS.onGold)
                                .padding(.horizontal, 16).padding(.vertical, 10).background(GoldSatin(shape: RoundedRectangle(cornerRadius: 14)))
                        }.buttonStyle(.plain)
                        Button { m.markRead(true) } label: {
                            T("✓ I read it").font(.hs(14)).foregroundStyle(HS.body)
                                .padding(.horizontal, 16).padding(.vertical, 10)
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.overlay(0.25), lineWidth: 1))
                        }.buttonStyle(.plain)
                    }
                } else if p.unlocked == 0 {
                    T(miles ? "Walk your first 0.6 mile to open Genesis 1." : "Walk your first kilometer to open Genesis 1.").font(.hs(14)).foregroundStyle(HS.textSecondary)
                } else {
                    D(finished ? tr("You've read every chapter. Well done, good and faithful servant.")
                      : tr("You're all caught up. Keep walking to open \(BibleWalk.label(p.unlocked + 1)).")).font(.hs(14)).foregroundStyle(HS.textSecondary)
                }
                if p.read > 0 {
                    Button { m.markRead(false) } label: {
                        D(tr("Undo: I didn't read \(BibleWalk.label(p.read))")).font(.hs(12)).foregroundStyle(HS.textSubtle).padding(.vertical, 4)
                    }.buttonStyle(.plain).padding(.top, 6)
                }
                T("Each chapter opens in the HolySteps Bible.").font(.hs(11)).foregroundStyle(HS.textSubtle).padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 20).padding(.vertical, 8)
    }

    @ViewBuilder private func books(_ p: BibleWalk.Progress) -> some View {
        let rows: [(name: String, chapters: Int, startAt: Int, open: Int)] = {
            var before = 0
            return BibleWalk.books.map { b in
                let r = (name: b.0, chapters: b.1, startAt: before, open: min(max(p.unlocked - before, 0), b.1)); before += b.1; return r
            }
        }()
        ForEach(rows, id: \.name) { b in
            let done = b.open == b.chapters
            let current = (!done && b.open > 0) || (!done && b.startAt == p.unlocked && p.unlocked < BibleWalk.total)
            Button { if b.open > 0 { reading = b.startAt + b.open } } label: {
                HStack(spacing: 10) {
                    T(done ? "✅" : current ? "📖" : "▫️").font(.scaled(14))
                    D(tr(b.name)).font(.hs(14)).foregroundStyle(b.open > 0 ? HS.text : HS.textMuted)
                    Spacer()
                    D("\(b.open) / \(b.chapters)").font(.hs(12)).foregroundStyle(HS.textSubtle)
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 12).fill(current ? HS.goldButton.opacity(0.18) : HS.cardFill))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(current ? HS.gold : HS.gold.opacity(0.16), lineWidth: 1))
            }
            .buttonStyle(.plain).disabled(b.open == 0)
            .padding(.horizontal, 20).padding(.vertical, 3)
        }
    }

    /// "2026-11-21" → "Nov 21" (or "Nov 21, 2025" for another year).
    private var startedLabel: String {
        guard let d = AppStore.date(fromKey: m.start) else { return m.start }
        let sameYear = Calendar.current.component(.year, from: d) == Calendar.current.component(.year, from: Date())
        return sameYear ? d.formatted(.dateTime.month(.abbreviated).day().locale(I18n.shared.locale))
            : d.formatted(.dateTime.month(.abbreviated).day().year().locale(I18n.shared.locale))
    }
}

private struct WalkChapter: Identifiable { let n: Int; var id: Int { n } }
