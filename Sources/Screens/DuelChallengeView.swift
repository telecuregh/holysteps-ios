import SwiftUI
import CryptoKit

// Shareable Scripture Duel challenges: the Firestore client, the challenge screen with all its states, the entry on the
// Duels screen, the Paste / typed-code fallback, "My challenges" and the first-launch sheet (DUEL-CHALLENGE-CONTRACT.md).
//
// What the server holds (dc/{cid}): a mode, a size, a count, times, a random hash of the creator's token, and per player
// a score, a time, a "teen" flag and a name sealed with a key made from the code (which the server never sees). No
// account id, email, IP address, device id, avatar or location is written or logged here. Nothing posts until the
// person taps Play. A challenge never changes the duel rating. The clipboard is read only inside the system PasteButton,
// which the person taps. Teens (13-17) get the Teen Mode message instead: no challenges for them in this version.

/// "A message with {0} in it", translated, then filled in.
private func fmt(_ template: String, _ args: String...) -> String {
    var s = tr(template)
    for (i, a) in args.enumerated() { s = s.replacingOccurrences(of: "{\(i)}", with: a) }
    return s
}

/// The two words the app's shared Spanish table renders differently ("Play" is the media button, "Open" an adjective).
private func both(_ en: String, _ es: String) -> String { I18n.shared.spanish ? es : en }

private struct DCGoldButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            D(title).font(.hs(16, .semibold)).foregroundStyle(HS.onGold).frame(maxWidth: .infinity).padding(.vertical, 14)
                .background(GoldSatin(shape: Capsule()))
        }
    }
}

// MARK: - The client

enum DuelChallengeClient {
    struct Result { let name: String; let s: Int; let ms: Int; let c: Int; let at: Int64; let pid: String }

    /// Make a challenge: one document, the creator's name sealed. Returns the phone's entry (code and tokens stay here).
    @MainActor static func create(mode: String, max: Int, name: String) async throws -> DuelChallengeEntry {
        guard DuelChallenge.canCreate(teen: TeenProfile.isTeen) else { throw FSError.denied }
        guard await AccountStore.shared.ensureUid() != nil else { throw FSError.notSignedIn }
        let clean = DuelChallenge.cleanName(name)
        var e = DuelChallengeEntry.make(code: DuelChallenge.newCode(), mode: mode, max: max, exp: Firestore.expMs(DuelChallenge.days), host: true,
                                        name: clean, status: "open")
        guard let token = e.creatorToken,
              let box = PairCrypto.seal(key(e), ["cn": clean], context: DuelChallenge.docPath(e.cid)) else { throw FSError.failed(0) }
        let fields: [String: FSValue] = [
            "v": .int(1), "mode": .string(mode), "pv": .int(Int64(DuelChallenge.poolVersion)), "max": .int(Int64(max)), "players": .int(0),
            "ah": .string(DuelChallenge.authorHash(token)), "box": .string(box), "at": .int(Firestore.nowMs), "exp": .timestamp(e.exp),
        ]
        try await Firestore.commit([.set(DuelChallenge.docPath(e.cid), fields, mustNotExist: true)])
        e.added = Firestore.nowMs
        DuelChallengeStore.upsert(e)
        DuelChallengeStore.noteCreated()
        UserDefaults.standard.set(clean, forKey: DuelChallengeStore.nameKey)
        FeatureUse.shared.use("duel_challenge_created")
        return e
    }

    static func key(_ e: DuelChallengeEntry) -> SymmetricKey { PairCrypto.key(e.code, docId: DuelChallenge.docPath(e.cid)) }
    static func key(code: String) -> SymmetricKey { PairCrypto.key(code, docId: DuelChallenge.docPath(DuelChallenge.cid(code))) }

    /// The result batch: the result document plus the counter bump, which the rules check together.
    @MainActor static func postResult(_ e: DuelChallengeEntry) async throws {
        guard let s = e.myS, let c = e.myC, let ms = e.myMs else { return }
        let path = DuelChallenge.resultPath(e.cid, e.myPid)
        guard let box = PairCrypto.seal(key(e), ["n": e.name], context: path) else { throw FSError.failed(0) }
        let fields: [String: FSValue] = [
            "v": .int(1), "t": .bool(TeenProfile.isTeen), "s": .int(Int64(s)), "ms": .int(Int64(ms)), "c": .int(Int64(c)), "box": .string(box),
            "hid": .bool(false), "at": .int(Firestore.nowMs), "exp": .timestamp(e.exp),
        ]
        try await Firestore.commit([
            .set(path, fields, mustNotExist: true),
            .update(DuelChallenge.docPath(e.cid), ["last": .string(e.myPid)], increments: ["players": 1]),
        ])
    }

    /// The host hides one row for everyone: the creator-token proof and the flag in one batch. Cannot be undone.
    @MainActor static func hide(_ e: DuelChallengeEntry, pid: String) async throws {
        guard let token = e.creatorToken else { throw FSError.denied }
        try await Firestore.commit([
            .set("dc/\(e.cid)/proofs/\(pid)", ["t": .string(token)], mustNotExist: true),
            .update(DuelChallenge.resultPath(e.cid, pid), ["hid": .bool(true)]),
        ])
    }

    /// The leaderboard: not hidden, score high to low, then time (the composite index in firestore.indexes.json).
    static func results(_ e: DuelChallengeEntry, now: Int64 = Firestore.nowMs) async throws -> [Result] {
        let docs = try await Firestore.query("results", parent: DuelChallenge.docPath(e.cid), filters: [.init(field: "hid", op: "EQUAL", value: .bool(false))],
                                             orderBy: "s", descending: true, thenBy: "ms", thenDescending: false, limit: 50)
        let k = key(e)
        let rows = docs.compactMap { d -> Result? in
            // TTL can lag a day: a row past its exp is ignored.
            if d["exp"].int > 0 && d["exp"].int <= now { return nil }
            let name = (PairCrypto.open(k, d["box"].string, context: DuelChallenge.resultPath(e.cid, d.id))?["n"] as? String) ?? ""
            return Result(name: name, s: Int(d["s"].int), ms: Int(d["ms"].int), c: Int(d["c"].int), at: d["at"].int, pid: d.id)
        }
        return DuelChallenge.ranked(rows, s: \.s, ms: \.ms, at: \.at)
    }
}

// MARK: - The model

@MainActor
final class DuelChallengeModel: ObservableObject {
    enum Terminal: String { case expired, notFound, full, needsUpdate, paused }
    enum State: Equatable { case loading, offline, ready, playing, results, terminal(Terminal) }

    @Published var state = State.loading
    @Published var entry: DuelChallengeEntry?
    @Published var players = 0
    @Published var max = 0
    @Published var exp: Int64 = 0
    @Published var hostName = ""
    @Published var rows: [DuelChallengeClient.Result] = []
    @Published var cached = false
    @Published var notice = ""
    @Published var rounds: [ChallengeRound] = []

    let code: String
    let cid: String
    init(code: String) { self.code = code; cid = DuelChallenge.cid(code) }

    var mode: String { entry?.mode ?? "blanks" }
    var key: SymmetricKey { DuelChallengeClient.key(code: code) }
    var round: Int { entry?.roundsDone ?? 0 }
    var isHost: Bool { entry?.host == true }
    var myRank: Int? { entry.flatMap { e in rows.firstIndex { $0.pid == e.myPid } }.map { $0 + 1 } }

    // MARK: Opening

    func open() async {
        guard !TeenProfile.isTeen else { return }
        guard DuelChallengeFlag.isOn else { state = .terminal(.paused); return }
        guard DuelChallenge.pool != nil else { state = .terminal(.needsUpdate); return }
        if let e = DuelChallengeStore.entry(cid) { entry = e; mirror(e) }
        FeatureUse.shared.use("duel_challenge_opened")
        await retryUnposted()
        do {
            guard await AccountStore.shared.ensureUid() != nil else { throw FSError.notSignedIn }
            guard let d = try await Firestore.get(DuelChallenge.docPath(cid)) else {
                if let e = entry, e.exp > 0, e.exp <= Firestore.nowMs { state = .terminal(.expired) } else { state = .terminal(.notFound) }
                return
            }
            cached = false
            apply(d)
            await loadBoard()
        } catch FSError.denied {
            state = .terminal(.notFound)
        } catch {
            fromPhoneCopy()
        }
    }

    /// Offline: the phone's own copy when there is one, else the "we'll open it when you're back" state.
    private func fromPhoneCopy() {
        guard let e = entry, e.exp > 0 else {
            var p = DuelChallengeStore.entry(cid) ?? DuelChallengeEntry.make(code: code)
            p.status = p.status.isEmpty ? "pending" : p.status
            DuelChallengeStore.upsert(p)
            entry = p
            state = .offline
            return
        }
        cached = true
        state = e.exp <= Firestore.nowMs ? .terminal(.expired) : settledState(e)
    }

    private func mirror(_ e: DuelChallengeEntry) { if e.max > 0 { max = e.max }; if e.exp > 0 { exp = e.exp } }

    private func settledState(_ e: DuelChallengeEntry) -> State { e.played ? .results : state == .playing ? .playing : .ready }

    private func apply(_ d: FSDoc) {
        guard d["v"].int == 1, DuelChallenge.modes.contains(d["mode"].string) else { state = .terminal(.notFound); return }
        guard Int(d["pv"].int) == DuelChallenge.poolVersion else { state = .terminal(.needsUpdate); return }
        let mode = d["mode"].string
        max = Int(d["max"].int); players = Int(d["players"].int); exp = d["exp"].int
        hostName = (PairCrypto.open(key, d["box"].string, context: DuelChallenge.docPath(cid))?["cn"] as? String) ?? ""
        var e = entry ?? DuelChallengeEntry.make(code: code, mode: mode, max: max, exp: exp, status: "open")
        e.mode = mode; e.max = max; e.exp = exp
        if e.status == "pending" { e.status = "open" }
        entry = e
        DuelChallengeStore.upsert(e)
        if exp <= Firestore.nowMs { state = .terminal(.expired); return }
        if e.played { state = .results; return }
        if players >= max { state = .terminal(.full); return }
        if state != .playing { state = .ready }
    }

    func refresh() async {
        guard state == .ready || state == .results || state == .terminal(.full) else { return }
        if let d = try? await Firestore.get(DuelChallenge.docPath(cid)) {
            let was = state
            apply(d)
            if state == .terminal(.notFound) { state = was }
        }
        await loadBoard()
        await retryUnposted()
    }

    func loadBoard() async {
        guard let e = entry else { return }
        if let r = try? await DuelChallengeClient.results(e) { rows = r }
    }

    // MARK: Playing

    /// Starts (or resumes) the challenge with the name the person chose. Teens never get here.
    func begin(name: String) {
        guard var e = entry, let pool = DuelChallenge.pool, DuelChallenge.canPlay(teen: TeenProfile.isTeen) else { return }
        if e.status != "playing" { e.answers = []; e.roundsDone = 0 }
        e.name = DuelChallenge.cleanName(name)
        e.status = "playing"
        UserDefaults.standard.set(e.name, forKey: DuelChallengeStore.nameKey)
        entry = e
        DuelChallengeStore.upsert(e)
        rounds = DuelChallenge.rounds(pool: pool, mode: e.mode, code: code)
        state = .playing
    }

    func record(_ a: ChallengeAnswer) {
        guard var e = entry else { return }
        e.answers.append(a)
        e.roundsDone = e.answers.count
        entry = e
        DuelChallengeStore.upsert(e)
        if e.roundsDone >= DuelChallenge.roundCount(e.mode) { finish() }
    }

    /// The end: the rounds not played count as timeouts (leaving through the confirm dialog), then the result is posted.
    func finish() {
        guard var e = entry else { return }
        let total = DuelChallenge.roundCount(e.mode), lim = DuelChallenge.limitMs(e.mode)
        while e.answers.count < total { e.answers.append(ChallengeAnswer(points: 0, right: 0, ms: lim)) }
        let t = DuelChallenge.totals(mode: e.mode, answers: e.answers)
        e.myS = t.s; e.myC = t.c; e.myMs = DuelChallenge.clampedMs(mode: e.mode, ms: t.ms)
        e.roundsDone = total
        e.status = "finished"
        entry = e
        DuelChallengeStore.upsert(e)
        state = .results
        FeatureUse.shared.use("duel_challenge_played")
        Task { await post() }
    }

    /// Posts once. Offline or a server hiccup keeps the result on the phone and tries again later; a refusal (closed, full)
    /// becomes "not posted". An "already exists" answer means an earlier try got through.
    func post() async {
        guard var e = entry, e.status == "finished" else { return }
        if e.exp > 0 && e.exp <= Firestore.nowMs { e.status = "notPosted"; entry = e; DuelChallengeStore.upsert(e); return }
        do {
            guard await AccountStore.shared.ensureUid() != nil else { return }
            try await DuelChallengeClient.postResult(e)
            e.status = "posted"
        } catch FSError.denied {
            e.status = "notPosted"
        } catch FSError.failed(let code) where code == 409 {
            e.status = "posted"
        } catch FSError.failed(let code) where code == 400 || code == 412 {
            e.status = "notPosted"
        } catch {
            return   // offline: it stays "finished" and posts when the person is back
        }
        entry = e
        DuelChallengeStore.upsert(e)
        await loadBoard()
    }

    /// Every finished result that never posted (offline earlier), tried again.
    func retryUnposted() async {
        for e in DuelChallengeStore.load() where e.status == "finished" {
            if e.cid == cid, entry != nil { await post(); continue }
            if e.exp > Firestore.nowMs, (try? await DuelChallengeClient.postResult(e)) != nil {
                var done = e; done.status = "posted"; DuelChallengeStore.upsert(done)
            }
        }
        if let e = DuelChallengeStore.entry(cid) { entry = e }
    }

    // MARK: Host and reports

    func hide(_ row: DuelChallengeClient.Result) async {
        guard let e = entry, e.host else { return }
        do { try await DuelChallengeClient.hide(e, pid: row.pid); rows.removeAll { $0.pid == row.pid } }
        catch { notice = tr("Couldn't hide that player right now. Try again in a moment.") }
    }

    func shareText() -> String {
        DuelChallenge.shareText(code: code, ref: ShareLinks.refCode, spanish: I18n.shared.spanish,
                                ft: FaithFamilyLinks.token(via: "duel", scope: "duel:" + code))
    }
}

// MARK: - Text for the rounds, in the player's language

enum DCText {
    struct Option: Identifiable { let id: String; let text: String }
    struct Content { let heading: String; let body: String; let options: [Option] }

    private static func verse(_ id: String, _ pool: DuelPool) -> DuelPoolVerse? { pool.verses.first { $0.id == id } }

    static func content(_ r: ChallengeRound, pool: DuelPool) -> Content {
        let es = I18n.shared.spanish
        switch r.kind {
        case "where":
            let v = verse(r.verseId ?? "", pool)
            let text = v.map { es && !$0.es.isEmpty ? $0.es : $0.en } ?? ""
            return Content(heading: tr("Where is this verse found?"), body: "“\(text)”",
                           options: r.options.map { id in Option(id: id, text: verse(id, pool).map { es && !$0.esRef.isEmpty ? $0.esRef : $0.ref } ?? id) })
        case "finish":
            let v = verse(r.verseId ?? "", pool)
            let a = v.map { es && !$0.es.isEmpty ? $0.esA : $0.enA } ?? ""
            return Content(heading: tr("Finish the verse"), body: "“\(a) …”",
                           options: r.options.map { id in Option(id: id, text: verse(id, pool).map { "… " + (es && !$0.es.isEmpty ? $0.esB : $0.enB) } ?? id) })
        case "quiz":
            let q = r.quizIndex.flatMap { $0 < pool.quiz.count ? pool.quiz[$0] : nil }
            let spanish = es && q != nil && q!.es.count >= 5
            let order = q.map { [$0.a] + $0.w } ?? []
            return Content(heading: tr("Bible Quiz"), body: spanish ? q!.es[0] : (r.prompt ?? ""),
                           options: r.options.map { o -> Option in
                               if spanish, let i = order.firstIndex(of: o), i + 1 < q!.es.count { return Option(id: o, text: q!.es[i + 1]) }
                               return Option(id: o, text: o)
                           })
        case "books":
            return Content(heading: tr("Books of the Bible"), body: tr(r.prompt ?? ""), options: r.options.map { Option(id: $0, text: tr($0)) })
        default:
            return Content(heading: tr("Fill the Gap"), body: "", options: [])
        }
    }

    /// A blanks round's verse (always the English KJV text) with the three words replaced by blanks.
    static func blanked(_ r: ChallengeRound, pool: DuelPool) -> (text: String, ref: String, answers: [String]) {
        guard let v = verse(r.verseId ?? "", pool) else { return ("", "", []) }
        var words = DuelChallenge.words(v.en)
        var answers: [String] = []
        for i in r.blank ?? [] where i < words.count { answers.append(words[i]); words[i] = "_____" }
        return (words.joined(separator: " "), v.ref, answers)
    }

    /// 0:41.3
    static func clock(_ ms: Int) -> String { String(format: "%d:%04.1f", ms / 60_000, Double(ms % 60_000) / 1000) }

    static func date(_ ms: Int64) -> String {
        let f = DateFormatter()
        f.locale = I18n.shared.locale
        f.dateStyle = .medium
        return f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
    }
}

// MARK: - The challenge screen

struct DuelChallengeScreen: View {
    let code: String
    @StateObject private var m: DuelChallengeModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = UserDefaults.standard.string(forKey: DuelChallengeStore.nameKey) ?? ""
    @State private var nameProblem = ""
    @State private var confirmLeave = false
    @State private var shareInfo: DuelShareInfo?
    @State private var copied = false
    @State private var hideTarget: DuelChallengeClient.Result?
    @State private var showAll = false

    init(code: String) {
        self.code = code
        _m = StateObject(wrappedValue: DuelChallengeModel(code: code))
    }

    private static let amber = Color(hex: 0xFBBF24)
    private static let ink = Color(hex: 0x1F1B16)
    private var warning: Color { HS.ink(0xEA580C) }

    var body: some View {
        ZStack {
            HSBackground()
            if TeenProfile.isTeen {
                TeenNotHereView(reason: "community")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header.padding(.bottom, 10)
                        content
                    }
                    .padding(.horizontal, 20).padding(.vertical, 8)
                }
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { if m.state == .playing { confirmLeave = true } else { dismiss() } } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel(tr("Back"))
            }
        }
        .alert(tr("Leave this challenge?"), isPresented: $confirmLeave) {
            Button(tr("Leave"), role: .destructive) { m.finish(); }
            Button(tr("Keep playing"), role: .cancel) {}
        } message: { T("Your answers so far will be counted.") }
        .alert(tr("Hide this player?"), isPresented: Binding(get: { hideTarget != nil }, set: { if !$0 { hideTarget = nil } })) {
            Button(tr("Hide"), role: .destructive) { if let r = hideTarget { Task { await m.hide(r) } }; hideTarget = nil }
            Button(tr("Cancel"), role: .cancel) { hideTarget = nil }
        } message: { T("They disappear from the list for everyone. This can't be undone.") }
        .sheet(item: $shareInfo) { DuelShareView(info: $0) }
        .task { await m.open() }
        .task {
            // The list refreshes every few seconds while it's showing (no one waits for anyone; this only keeps it current).
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                await m.refresh()
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            T("SCRIPTURE DUEL CHALLENGE").font(.hs(12, .bold)).foregroundStyle(HS.readable(0xFBBF24))
            if m.state != .loading, m.state != .offline {
                T(DuelMode.of(m.mode).title).font(.hs(18, .bold)).foregroundStyle(HS.text)
            }
        }
    }

    @ViewBuilder private var content: some View {
        if m.cached, m.state != .playing {
            T("You're offline. Showing what this phone has.").font(.hs(12, .semibold)).foregroundStyle(HS.textSecondary)
                .padding(.horizontal, 12).padding(.vertical, 6).background(Capsule().fill(HS.cardFill)).padding(.bottom, 10)
        }
        switch m.state {
        case .loading: loading
        case .offline: offline
        case .ready: ready
        case .playing: DCPlayView(m: m)
        case .results: results
        case .terminal(let t): terminal(t)
        }
    }

    // MARK: States

    private var loading: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large).tint(Self.amber)
            T("Opening the challenge...").font(.hs(15)).foregroundStyle(HS.textSecondary)
        }.frame(maxWidth: .infinity, minHeight: 240)
    }

    private var offline: some View {
        card {
            T("You're offline. We'll open this challenge when you're back.").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                .multilineTextAlignment(.center)
            Button { Task { await m.open() } } label: { outlined("Try again", HS.text, HS.overlay(0.35)) }.buttonStyle(.plain).padding(.top, 12)
        }
    }

    private var ready: some View {
        let mode = DuelMode.of(m.mode)
        let host = m.isHost
        let resume = (m.entry?.status == "playing") && m.round > 0
        return VStack(alignment: .leading, spacing: 12) {
            D(m.hostName.isEmpty ? tr("A friend invited you") : fmt("{0} invited you", m.hostName))
                .font(.hs(16, .semibold)).foregroundStyle(HS.text)
            card {
                HStack(spacing: 12) {
                    Image(systemName: mode.symbol).font(.scaled(24)).foregroundStyle(HS.gold).frame(width: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        T(mode.title).font(.hs(16, .bold)).foregroundStyle(HS.text)
                        T(mode.howItGoes).font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                    Spacer(minLength: 0)
                }
                D(fmt("{0} of {1} played · closes {2}", "\(m.players)", "\(m.max)", DCText.date(m.exp)))
                    .font(.hs(13)).foregroundStyle(HS.textSecondary).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
            }
            if !resume {
                T("Your name on the list").font(.hs(13, .semibold)).foregroundStyle(HS.textMuted)
                TextField(tr("Your name"), text: $name).textInputAutocapitalization(.words).autocorrectionDisabled()
                    .font(.hs(16)).foregroundStyle(HS.text).padding(14)
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(HS.overlay(0.2), lineWidth: 1))
                    .onChange(of: name) { _, v in if v.unicodeScalars.count > DuelChallenge.maxName { name = DuelChallenge.cleanName(v) }; nameProblem = "" }
                if !nameProblem.isEmpty { D(nameProblem).font(.hs(12)).foregroundStyle(warning) }
            }
            DCGoldButton(title: resume ? tr("Continue") : both("Play", "Jugar")) { start(resume: resume) }
            T("You play once. Your score joins the list.").font(.hs(12)).foregroundStyle(HS.textMuted).frame(maxWidth: .infinity)
            if resume {
                Button { m.finish() } label: { outlined("Finish now", HS.text, HS.overlay(0.35)) }.buttonStyle(.plain)
            }
            if host { shareRow }
            board(limit: showAll ? 50 : 5)
        }
    }

    private func start(resume: Bool) {
        if !resume {
            let n = DuelChallenge.cleanName(name)
            if !n.isEmpty {
                if let p = ContentFilter.problem(n) { nameProblem = p; return }
                if DuelChallenge.impersonates(n) { nameProblem = tr(ContentFilter.message); return }
            }
            m.begin(name: n)
        } else {
            m.begin(name: m.entry?.name ?? "")
        }
    }

    private var results: some View {
        let e = m.entry
        let s = e?.myS ?? 0, ms = e?.myMs ?? 0, c = e?.myC ?? 0
        let posted = e?.status == "posted", queued = e?.status == "finished", failed = e?.status == "notPosted"
        return VStack(spacing: 0) {
            T("🏆").font(.scaled(54))
            Spacer().frame(height: 8)
            D("\(s)").font(.hs(44, .heavy)).foregroundStyle(HS.gold)
            if let r = m.myRank {
                D(fmt("You are #{0} of {1}", "\(r)", "\(m.rows.count)")).font(.hs(16, .semibold)).foregroundStyle(HS.text)
            }
            D("\(DCText.clock(ms)) · " + fmt("You got {0} right", "\(c)")).font(.hs(14)).foregroundStyle(HS.textSecondary).padding(.top, 2)
            if queued { T("Your score is saved. It will post when you're online.").font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.top, 8).multilineTextAlignment(.center) }
            if failed { T("Your score was saved on this phone, but the challenge closed before it could post.").font(.hs(13)).foregroundStyle(warning).padding(.top, 8).multilineTextAlignment(.center) }
            if posted || queued || failed, e?.status != nil { Spacer().frame(height: 14) }
            board(limit: 50).padding(.top, 6)
            Spacer().frame(height: 16)
            Button {
                shareInfo = DuelShareInfo(myScore: s, theirScore: 0, tied: false, rating: 0, delta: 0, name: DuelChallenge.cleanName(e?.name ?? ""),
                                          challenge: .init(rank: m.myRank, players: m.rows.count, shareText: m.shareText()))
                FeatureUse.shared.use("duel_challenge_shared")
            } label: { outlined("Share my result", HS.gold, HS.gold) }.buttonStyle(.plain)
            Spacer().frame(height: 10)
            ShareLink(item: m.shareText()) { outlined("Invite more", HS.text, HS.overlay(0.35)) }
                .simultaneousGesture(TapGesture().onEnded { FeatureUse.shared.use("duel_challenge_shared") })
            Spacer().frame(height: 10)
            Button { dismiss() } label: {
                T("Done").font(.hs(16, .bold)).foregroundStyle(HS.onGold).frame(maxWidth: .infinity, minHeight: 50)
                    .background(GoldSatin(shape: RoundedRectangle(cornerRadius: 14)))
            }.buttonStyle(.plain)
            Spacer().frame(height: 12)
            T("Challenges don't change your rating.").font(.hs(12)).foregroundStyle(HS.textMuted)
            if !m.notice.isEmpty { D(m.notice).font(.hs(12)).foregroundStyle(warning).padding(.top, 6) }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func terminal(_ t: DuelChallengeModel.Terminal) -> some View {
        let mine = m.entry?.played == true
        VStack(spacing: 12) {
            card {
                switch t {
                case .expired: T("This challenge has ended. Scores are removed after 7 days.")
                case .notFound: T("We couldn't find this challenge. It may have ended, or the link is incomplete.")
                case .full: D(fmt("This challenge is full ({0} players).", "\(m.max)"))
                case .needsUpdate: T("Update HolySteps to play this challenge.")
                case .paused: T("Challenges are paused right now. Please try again later.")
                }
            }
            if mine, let s = m.entry?.myS {
                D(fmt("You already played this one. Your score: {0}.", "\(s)")).font(.hs(14, .semibold)).foregroundStyle(HS.text)
            }
            if t == .expired || t == .full { board(limit: showAll ? 50 : 5) }
            Button { dismiss() } label: { outlined("Done", HS.text, HS.overlay(0.35)) }.buttonStyle(.plain)
        }
    }

    // MARK: Pieces

    private var shareRow: some View {
        VStack(spacing: 10) {
            ShareLink(item: m.shareText()) { outlined("Invite more", HS.text, HS.overlay(0.35)) }
                .simultaneousGesture(TapGesture().onEnded { FeatureUse.shared.use("duel_challenge_shared") })
            Button {
                UIPasteboard.general.setValue(DuelChallenge.shareURL(code: code, ref: ShareLinks.refCode,
                                                                     ft: FaithFamilyLinks.token(via: "duel", scope: "duel:" + code)).absoluteString, forPasteboardType: "public.utf8-plain-text")
                copied = true
            } label: { outlined(copied ? "Link copied" : "Copy link", HS.text, HS.overlay(0.35)) }.buttonStyle(.plain)
            D(DuelChallenge.display(code)).font(.hs(15, .semibold)).foregroundStyle(HS.textSecondary)
        }
    }

    private func board(limit: Int) -> some View {
        let list = Array(m.rows.prefix(limit))
        return VStack(alignment: .leading, spacing: 6) {
            if list.isEmpty {
                T("Be the first to play.").font(.hs(13)).foregroundStyle(HS.textMuted).padding(.top, 8)
            } else {
                ForEach(Array(list.enumerated()), id: \.element.pid) { i, r in
                    let mine = r.pid == m.entry?.myPid
                    HStack(spacing: 8) {
                        D("\(i + 1)").font(.hs(14, .bold)).foregroundStyle(HS.gold).frame(width: 26, alignment: .leading)
                        D(r.name.isEmpty ? tr("Player") : r.name).font(.hs(15, mine ? .bold : .regular)).foregroundStyle(HS.text).lineLimit(1)
                        if mine { T("You").font(.hs(11, .bold)).foregroundStyle(HS.onGold).padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(HS.gold)) }
                        Spacer(minLength: 4)
                        D(DCText.clock(r.ms)).font(.hs(12)).foregroundStyle(HS.textMuted)
                        D("\(r.s)").font(.hs(15, .bold)).foregroundStyle(HS.text).frame(minWidth: 32, alignment: .trailing)
                        if !mine { rowMenu(r) }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 12).fill(mine ? Self.amber.opacity(0.12) : HS.cardFill))
                }
                if m.rows.count > limit && limit < 50 {
                    Button { showAll = true } label: { T("See all").font(.hs(13, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44) }.buttonStyle(.plain)
                }
            }
        }
    }

    /// Someone else's row: the host can hide it; anyone can report the name.
    private func rowMenu(_ r: DuelChallengeClient.Result) -> some View {
        Menu {
            if m.isHost { Button(tr("Hide this player"), role: .destructive) { hideTarget = r } }
            ReportBlockButtons(kind: "dcName", refPath: DuelChallenge.resultPath(m.cid, r.pid), authorUid: "", authorName: r.name,
                               excerpt: String(r.name.prefix(40)), onReported: { m.notice = $0 }, canBlock: false)
        } label: {
            Image(systemName: "ellipsis").font(.scaled(14)).foregroundStyle(HS.textMuted).frame(width: 32, height: 32)
        }
        .accessibilityLabel(tr("More"))
    }

    private func card<C: View>(@ViewBuilder _ inner: () -> C) -> some View {
        VStack(spacing: 0) { inner() }
            .font(.hs(15)).foregroundStyle(HS.text)
            .padding(18).frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HS.overlay(0.12), lineWidth: 1))
    }

    private func outlined(_ title: String, _ color: Color, _ edge: Color) -> some View {
        T(title).font(.hs(15, .semibold)).foregroundStyle(color)
            .frame(maxWidth: .infinity, minHeight: 50)
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(edge, lineWidth: 1))
            .contentShape(Rectangle())
    }
}

// MARK: - Playing

struct DCPlayView: View {
    @ObservedObject var m: DuelChallengeModel

    var body: some View {
        let total = DuelChallenge.roundCount(m.mode)
        let i = min(m.round, total - 1)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                D(fmt("Round {0} of {1}", "\(i + 1)", "\(total)")).font(.hs(13)).foregroundStyle(HS.textMuted)
                Spacer()
                D(fmt("Challenge score {0}", "\(m.entry?.answers.reduce(0) { $0 + $1.points } ?? 0)")).font(.hs(15, .bold)).foregroundStyle(HS.body)
            }
            if i < m.rounds.count, let pool = DuelChallenge.pool {
                DCRoundView(round: m.rounds[i], pool: pool, last: i == total - 1, mode: m.mode) { m.record($0) }.id("\(m.cid)-\(i)")
            } else {
                ProgressView().tint(Color(hex: 0xFBBF24)).frame(maxWidth: .infinity, minHeight: 200)
            }
        }
    }
}

/// One round: choice rounds have 15 seconds and one tap; Fill the Gap has 60 seconds and three words. The clock is the
/// phone's monotonic uptime, not the wall clock. After the answer, the right one shows and Next moves on.
struct DCRoundView: View {
    let round: ChallengeRound
    let pool: DuelPool
    let last: Bool
    let mode: String
    let onDone: (ChallengeAnswer) -> Void

    @State private var started = ProcessInfo.processInfo.systemUptime
    @State private var elapsedMs = 0
    @State private var chosen: String?
    @State private var typed = ["", "", ""]
    @State private var result: ChallengeAnswer?
    private let tick = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    private var limitMs: Int { DuelChallenge.limitMs(mode) }
    private var blanks: Bool { round.kind == "blanks" }

    private func nowMs() -> Int { Int((ProcessInfo.processInfo.systemUptime - started) * 1000) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if last && !blanks {
                T("Double points!").font(.hs(13, .bold)).foregroundStyle(HS.gold)
                    .padding(.horizontal, 12).padding(.vertical, 4).background(Capsule().fill(HS.gold.opacity(0.15))).frame(maxWidth: .infinity)
            }
            ProgressView(value: result != nil ? 0 : max(0, 1 - Double(elapsedMs) / Double(limitMs)))
                .tint(result == nil && elapsedMs > limitMs - 5000 ? HS.ink(0xEA580C) : HS.gold)
            if blanks { blanksBody } else { choiceBody }
            if result != nil {
                Button {
                    if let r = result { onDone(r) }
                } label: {
                    T(last ? "See results" : "Next").font(.hs(16, .bold)).foregroundStyle(HS.onGold).frame(maxWidth: .infinity, minHeight: 50)
                        .background(GoldSatin(shape: RoundedRectangle(cornerRadius: 14)))
                }.buttonStyle(.plain)
            }
        }
        .onReceive(tick) { _ in
            guard result == nil else { return }
            elapsedMs = nowMs()
            if elapsedMs >= limitMs { timeUp() }
        }
    }

    // MARK: Choice

    @ViewBuilder private var choiceBody: some View {
        let c = DCText.content(round, pool: pool)
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                D(c.heading.uppercased()).font(.hs(12, .bold)).foregroundStyle(HS.gold)
                D(c.body).font(.hs(17)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
            }
        }
        ForEach(c.options) { o in
            let right = o.id == round.answer, picked = chosen == o.id, done = result != nil
            Button { pick(o.id) } label: {
                D(o.text).font(.hs(15, done && right ? .semibold : .regular)).foregroundStyle(HS.text)
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 52)
                    .background(RoundedRectangle(cornerRadius: 14).fill(done && right ? HS.body.opacity(0.18) : done && picked ? HS.ink(0xEA580C).opacity(0.15) : HS.overlay(0.05)))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(done && right ? HS.body : done && picked ? HS.ink(0xEA580C) : HS.overlay(0.18), lineWidth: 1))
            }.buttonStyle(.plain).disabled(done)
        }
        if let r = result {
            D(r.right == 1 ? fmt("Correct! +{0}", "\(r.points)") : (chosen ?? "").isEmpty ? tr("Time's up") : tr("Not this time"))
                .font(.hs(15, .bold)).foregroundStyle(r.right == 1 ? HS.body : HS.ink(0xEA580C)).frame(maxWidth: .infinity)
        }
    }

    private func pick(_ id: String) {
        guard result == nil else { return }
        let ms = min(nowMs(), limitMs)
        chosen = id
        let ok = id == round.answer
        result = ChallengeAnswer(points: DuelChallenge.choicePoints(correct: ok, ms: ms, last: last), right: ok ? 1 : 0, ms: ms)
    }

    private func timeUp() {
        guard result == nil else { return }
        if blanks { submitBlanks() } else { chosen = ""; result = ChallengeAnswer(points: 0, right: 0, ms: limitMs) }
    }

    // MARK: Fill the Gap

    @ViewBuilder private var blanksBody: some View {
        let b = DCText.blanked(round, pool: pool)
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                T("FILL THE GAP").font(.hs(12, .bold)).foregroundStyle(HS.gold)
                D("\"\(b.text)\"").font(.hs(16)).lineSpacing(6).foregroundStyle(HS.text)
                D("— " + b.ref).font(.hs(12, .semibold)).foregroundStyle(HS.peach)
                if I18n.shared.spanish { T("The verse is in English (KJV).").font(.hs(12)).foregroundStyle(HS.textMuted) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        if let r = result {
            D(r.right == 3 ? fmt("All 3 right! +{0}", "\(r.points)") : fmt("{0} of 3 right. +{1}", "\(r.right)", "\(r.points)"))
                .font(.hs(15, .bold)).foregroundStyle(r.right == 3 ? HS.body : HS.ink(0xEA580C)).frame(maxWidth: .infinity)
            D(b.answers.joined(separator: " · ")).font(.hs(13)).foregroundStyle(HS.textSecondary).frame(maxWidth: .infinity)
        } else {
            ForEach(0..<3, id: \.self) { k in
                TextField(fmt("Blank {0}", "\(k + 1)"), text: $typed[k]).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .font(.hs(16)).foregroundStyle(HS.text).padding(14)
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(HS.overlay(0.2), lineWidth: 1))
            }
            Button { submitBlanks() } label: {
                T("Submit").font(.hs(16, .heavy)).foregroundStyle(Color(hex: 0x1F1B16)).frame(maxWidth: .infinity, minHeight: 50)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xFBBF24)))
            }.buttonStyle(.plain)
        }
    }

    private func submitBlanks() {
        guard result == nil else { return }
        let ms = min(nowMs(), limitMs)
        let want = DCText.blanked(round, pool: pool).answers
        let right = zip(want, typed).filter { DuelChallenge.sameWord($0.1, $0.0) }.count
        result = ChallengeAnswer(points: DuelChallenge.blanksPoints(wordsRight: right, ms: ms), right: right, ms: ms)
    }
}

// MARK: - The Duels screen's entry, paste and My challenges

/// The two buttons under the mode list (adults; the whole Duels screen is already hidden for teens), and "My challenges".
struct DuelChallengeEntryButtons: View {
    let modeId: String
    @State private var creating = false
    @State private var haveLink = false
    @State private var mine = false
    @State private var open: DCCodeItem?
    /// The challenge to open once the sheet that chose it has gone: a full-screen cover set while that sheet is still
    /// closing is dropped by SwiftUI ("already presenting"), so Create, Open and My challenges seemed to do nothing.
    @State private var pending: DCCodeItem?
    private func openPending() { if let p = pending { pending = nil; open = p } }

    var body: some View {
        if DuelChallengeFlag.isOn, DuelChallenge.pool != nil, !TeenProfile.isTeen {
            VStack(spacing: 10) {
                Button { creating = true } label: {
                    VStack(spacing: 2) {
                        T("Challenge someone").font(.hs(15, .bold)).foregroundStyle(HS.text)
                        T("Share a link. Everyone plays the same questions whenever they like.").font(.hs(12)).foregroundStyle(HS.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, minHeight: 56).padding(.horizontal, 12)
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.overlay(0.35), lineWidth: 1)).contentShape(Rectangle())
                }.buttonStyle(.plain)
                HStack(spacing: 10) {
                    Button { haveLink = true } label: { small(tr("Have a challenge link?")) }.buttonStyle(.plain)
                    Button { mine = true } label: { small(both("My challenges", "Mis retos")) }.buttonStyle(.plain)
                }
            }
            .padding(.top, 12)
            .sheet(isPresented: $creating, onDismiss: openPending) {
                DCCreateSheet(modeId: modeId) { code in pending = DCCodeItem(code: code); creating = false }
            }
            .sheet(isPresented: $haveLink, onDismiss: openPending) {
                DCCodeSheet(title: "Have a challenge link?") { code in pending = DCCodeItem(code: code); haveLink = false }
            }
            .sheet(isPresented: $mine, onDismiss: openPending) {
                DCMineSheet { code in pending = DCCodeItem(code: code); mine = false }
            }
            .fullScreenCover(item: $open) { item in
                NavigationStack { DuelChallengeScreen(code: item.code) }
            }
        }
    }

    private func small(_ title: String) -> some View {
        D(title).font(.hs(13, .semibold)).foregroundStyle(HS.gold).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 44)
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.gold.opacity(0.45), lineWidth: 1)).contentShape(Rectangle())
    }
}

struct DCCodeItem: Identifiable { let code: String; var id: String { code } }

/// Pick a size, type the name to show, and create. Share sheet comes with the challenge screen (Invite more / Copy link).
struct DCCreateSheet: View {
    let modeId: String
    let onCreated: (String) -> Void
    @State private var size = 20
    @State private var name = UserDefaults.standard.string(forKey: DuelChallengeStore.nameKey) ?? ""
    @State private var problem = ""
    @State private var busy = false
    @State private var shareText: String?

    var body: some View {
        HSSheet(title: tr("Challenge someone")) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    T(DuelMode.of(modeId).title).font(.hs(17, .bold)).foregroundStyle(HS.text)
                    T(DuelMode.of(modeId).howItGoes).font(.hs(13)).foregroundStyle(HS.textMuted)
                    T("How many players?").font(.hs(13, .semibold)).foregroundStyle(HS.textMuted).padding(.top, 6)
                    Picker("", selection: $size) {
                        ForEach([5, 10, 20, 50], id: \.self) { n in Text("\(n)").tag(n) }
                    }.pickerStyle(.segmented)
                    T("Your name on the list").font(.hs(13, .semibold)).foregroundStyle(HS.textMuted).padding(.top, 6)
                    TextField(tr("Your name"), text: $name).textInputAutocapitalization(.words).autocorrectionDisabled()
                        .font(.hs(16)).foregroundStyle(HS.text).padding(14)
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(HS.overlay(0.2), lineWidth: 1))
                        .onChange(of: name) { _, v in if v.unicodeScalars.count > DuelChallenge.maxName { name = DuelChallenge.cleanName(v) }; problem = "" }
                    if !problem.isEmpty { D(problem).font(.hs(13)).foregroundStyle(HS.ink(0xEA580C)) }
                    if busy { ProgressView().tint(HS.gold).frame(maxWidth: .infinity) }
                    else { GoldButton(title: "Create and share") { create() } }
                    T("Challenges don't change your rating.").font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                .padding(20)
            }
        }
    }

    private func create() {
        let n = DuelChallenge.cleanName(name)
        if let lim = DuelChallengeStore.limitReached() {
            switch lim {
            case .open(let c): problem = fmt("You have {0} open challenges. Wait for one to close.", "\(c)")
            case .daily: problem = tr("You've made 5 challenges today. Try again tomorrow.")
            }
            return
        }
        if !n.isEmpty {
            if let p = ContentFilter.problem(n) { problem = p; return }
            if DuelChallenge.impersonates(n) { problem = tr(ContentFilter.message); return }
        }
        busy = true
        Task {
            do {
                let e = try await DuelChallengeClient.create(mode: modeId, max: size, name: n)
                busy = false
                onCreated(e.code)
            } catch {
                busy = false
                problem = (error as? FSError).map { _ in tr("Couldn't create the challenge right now. Try again in a moment.") }
                    ?? tr("You're offline. Connect to create a challenge.")
            }
        }
    }
}

/// "Paste or type the code": the system Paste button (the tap is the permission, so iOS shows no paste prompt), a text
/// field, and Open. The clipboard is never read any other way.
struct DCCodeSheet: View {
    let title: String
    let onOpen: (String) -> Void
    @State private var text = ""
    @State private var problem = ""

    var body: some View {
        HSSheet(title: tr(title)) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    DCCodeEntry(text: $text, problem: $problem, onOpen: onOpen)
                }.padding(20)
            }
        }
    }
}

struct DCCodeEntry: View {
    @Binding var text: String
    @Binding var problem: String
    let onOpen: (String) -> Void

    var body: some View {
        T("Paste or type the code").font(.hs(15, .semibold)).foregroundStyle(HS.text)
        // The person's own tap on the system button is what reads the clipboard.
        PasteButton(payloadType: String.self) { strings in
            if let s = strings.first { text = String(s.prefix(600)); attempt() }
        }
        .tint(HS.goldButton)
        TextField("K7M2-QX9H-TW4P", text: $text).textInputAutocapitalization(.characters).autocorrectionDisabled()
            .font(.hs(17, .semibold)).foregroundStyle(HS.text).padding(14)
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(HS.overlay(0.2), lineWidth: 1))
            .onChange(of: text) { _, _ in problem = "" }
        if !problem.isEmpty { D(problem).font(.hs(13)).foregroundStyle(HS.ink(0xEA580C)) }
        GoldButton(title: "Open challenge") { attempt() }
    }

    private func attempt() {
        if let p = DuelChallenge.parseLink(text) { onOpen(p.code) }
        else { problem = tr("That doesn't look like a challenge link.") }
    }
}

/// My challenges: the phone's own list, newest first. "Forget" removes it from this phone only.
struct DCMineSheet: View {
    let onOpen: (String) -> Void
    @State private var list = DuelChallengeStore.entries()

    var body: some View {
        HSSheet(title: both("My challenges", "Mis retos")) {
            ScrollView {
                VStack(spacing: 8) {
                    if list.isEmpty { T("No challenges yet.").font(.hs(14)).foregroundStyle(HS.textMuted).padding(.top, 30) }
                    ForEach(list) { e in
                        Button { onOpen(e.code) } label: { row(e) }.buttonStyle(.plain)
                            .contextMenu {
                                Button(tr("Forget this challenge"), role: .destructive) { DuelChallengeStore.forget(e.cid); list = DuelChallengeStore.entries() }
                            }
                    }
                }
                .padding(20)
            }
        }
    }

    private func row(_ e: DuelChallengeEntry) -> some View {
        let now = Firestore.nowMs
        let closed = e.exp > 0 && e.exp <= now
        let days = e.exp > now ? Int((e.exp - now) / 86_400_000) : 0
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                T(DuelMode.of(e.mode).title).font(.hs(15, .bold)).foregroundStyle(HS.text)
                D(e.played ? fmt("Played · {0}", "\(e.myS ?? 0)") : tr("Not played")).font(.hs(13)).foregroundStyle(HS.textSecondary)
                D(closed ? tr("Closed") : e.exp == 0 ? both("Open", "Abierto") : days == 0 ? tr("Closes today") : days == 1 ? tr("Closes in 1 day") : fmt("Closes in {0} days", "\(days)"))
                    .font(.hs(12)).foregroundStyle(HS.textMuted)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.scaled(13)).foregroundStyle(HS.textMuted)
        }
        .padding(14).background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
    }
}

// MARK: - First launch (iPhone: the friend's link can't ride through the App Store, so the person pastes it)

struct DCFirstLaunchSheet: View {
    let onOpen: (String) -> Void
    let onClose: () -> Void
    @State private var text = ""
    @State private var problem = ""

    var body: some View {
        HSSheet(title: tr("Scripture Duel challenge"), doneLabel: "No thanks") {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T("Did a friend send you a Scripture Duel challenge?").font(.hs(18, .bold)).foregroundStyle(HS.text)
                    DCCodeEntry(text: $text, problem: $problem, onOpen: onOpen)
                }.padding(20)
            }
        }
        .onDisappear { onClose() }
    }
}

private struct DuelChallengeFirstLaunchModifier: ViewModifier {
    @State private var show = false
    @State private var open: DCCodeItem?
    @State private var pending: DCCodeItem?

    func body(content: Content) -> some View {
        content
            .task {
                guard !KidsMode.active, !ProcessInfo.processInfo.arguments.contains("-uiTestReset"), DuelChallenge.pool != nil else { return }
                // A moment first, so a link the app was opened with (a duel link, an invite) is on screen already: the
                // question never goes over it, and a duel link answers it (DeepLinks marks it shown).
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                let age = Date().timeIntervalSince(AppTelemetry.installedAt()) / 86_400
                if TabRouter.shared.quick == nil,
                   DuelChallengeFirstLaunch.shouldShow(teen: TeenProfile.isTeen, flagOn: DuelChallengeFlag.isOn, installAgeDays: age) { show = true }
            }
            .sheet(isPresented: $show, onDismiss: { if let p = pending { pending = nil; open = p } }) {
                DCFirstLaunchSheet(onOpen: { code in pending = DCCodeItem(code: code); show = false }, onClose: { DuelChallengeFirstLaunch.dismissForever() })
            }
            .fullScreenCover(item: $open) { item in NavigationStack { DuelChallengeScreen(code: item.code) } }
    }
}

extension View {
    /// Once, on a new install: "Did a friend send you a Scripture Duel challenge?" with a Paste button.
    func duelChallengeFirstLaunch() -> some View { modifier(DuelChallengeFirstLaunchModifier()) }
}
