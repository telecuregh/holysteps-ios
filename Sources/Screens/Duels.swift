import SwiftUI

/// Android's Scripture Duels (DuelsScreen.kt and the AppViewModel duel functions), on the same Firestore documents and
/// with the same matchmaking, so an iPhone and an Android phone can duel. Two searchers each name the other in the
/// queue, both tap Start, and the one with the lower uid creates the duel. Three rounds: fill in the three missing words
/// of a verse; each correct word is a point and the faster answer gets one more. Rating is Elo (K 24), kept on this phone.
@MainActor
final class DuelModel: ObservableObject {
    enum Phase { case idle, searching, paired, playing, done }
    @Published var phase = Phase.idle
    @Published var opponent = ""
    @Published var opponentRating = 0
    @Published var opponentReady = false
    @Published var iAmReady = false
    @Published var notice = ""
    @Published var duelId = ""
    @Published var duel: FSDoc?
    @Published var rounds: [FSDoc] = []
    @Published var ratingDelta: Int?
    @AppStorage("duelRating") var rating = 1000
    /// The kind of duel picked on the duel screen (DuelMode), kept between duels.
    @AppStorage("duelMode") var modeId = "blanks"
    private var pairedUid = "", ready = false, skipUntil: [String: Int64] = [:], loop: Task<Void, Never>?, settled = Set<String>()
    private var searchMode = DuelMode.blanks
    var uid: String? { AccountStore.shared.uid }
    static let fresh: Int64 = 20_000, stale: Int64 = 15 * 60_000, blanks = 3

    /// While searching for any kind but Fill the Gap, duelId holds "~" + the kind, so older apps (which only match a
    /// blank duelId) never pick this searcher.
    private func queueDoc(_ name: String, duel: String = "", matched: String = "") -> [String: FSValue] {
        let tag = duel.isEmpty && searchMode != .blanks ? "~" + searchMode.rawValue : duel
        return ["uid": .string(uid ?? ""), "displayName": .string(String(name.prefix(100))), "rating": .int(Int64(rating)), "queuedAt": .int(Firestore.nowMs),
                "duelId": .string(tag), "matchedUid": .string(matched), "pairedUid": .string(pairedUid), "ready": .bool(ready),
                "mode": .string(searchMode.rawValue), "v": .int(DuelContent.version)]
    }

    /// The kind of duel a searcher wants: its mode, or the "~kind" tag, or Fill the Gap for older apps.
    private static func kind(_ e: FSDoc) -> String {
        let m = e["mode"].string, d = e["duelId"].string
        return !m.isEmpty ? m : d.hasPrefix("~") ? String(d.dropFirst()) : "blanks"
    }

    /// How many rounds this duel has (3 on duels started by older apps).
    var totalRounds: Int { let n = Int(duel?["rounds"].int ?? 0); return n == 0 ? 3 : max(1, min(7, n)) }

    func search(name: String) {
        guard let uid, phase == .idle || phase == .done else { return }
        reset(); searchMode = DuelMode.of(modeId); phase = .searching
        DuelAnnounce.searching()   // tells the people who turned on duel alerts (Android phones; iPhones can't get them yet)
        loop = Task {
            var proposedAt: Int64 = 0, pairedSince: Int64 = 0
            while !Task.isCancelled, phase == .searching || phase == .paired {
                let now = Firestore.nowMs
                let q = ((try? await Firestore.query("duelQueue", filters: [.init(field: "queuedAt", op: "GREATER_THAN", value: .int(now - Self.fresh))], orderBy: nil, limit: 50)) ?? [])
                    .filter { $0["uid"].string != uid && !$0["uid"].string.isEmpty && now - $0["queuedAt"].int < Self.fresh }
                if ready, let inv = q.first(where: { $0["matchedUid"].string == uid && !$0["duelId"].string.isEmpty && !$0["duelId"].string.hasPrefix("~") && $0["uid"].string == pairedUid }),
                   let d = try? await Firestore.get("duels/\(inv["duelId"].string)"), d["status"].string == "ACTIVE" {
                    try? await Firestore.commit([.delete("duelQueue/\(uid)")])
                    duelId = d.id; duel = d; phase = .playing; await watch(); return
                }
                var partner = q.first { $0["uid"].string == pairedUid }
                if !pairedUid.isEmpty {
                    let mutual = partner?["pairedUid"].string == uid
                    let gone = partner == nil || (!(partner?["pairedUid"].string ?? "").isEmpty && partner?["pairedUid"].string != uid)
                    let skipped = (skipUntil[pairedUid] ?? 0) > now
                    if gone || (!mutual && now - proposedAt > 9_000) || (mutual && pairedSince > 0 && now - pairedSince > 90_000) || skipped {
                        if phase == .paired && !skipped { notice = tr("\(opponent.isEmpty ? tr("Your opponent") : opponent) left. Looking for someone else…") }
                        skipUntil[pairedUid] = now + (skipped ? 60_000 : 15_000); pairedUid = ""; ready = false; partner = nil; pairedSince = 0
                    }
                }
                if pairedUid.isEmpty {
                    // Only people looking for the same kind of duel (older apps: Fill the Gap).
                    let free = q.filter { ($0["duelId"].string.isEmpty || $0["duelId"].string.hasPrefix("~")) && Self.kind($0) == searchMode.rawValue
                        && (skipUntil[$0["uid"].string] ?? 0) <= now }
                    let pick = free.filter { $0["pairedUid"].string == uid }.min { $0["uid"].string < $1["uid"].string }
                        ?? free.filter { $0["pairedUid"].string.isEmpty && uid < $0["uid"].string }
                            .min { abs(Int($0["rating"].int) - rating) < abs(Int($1["rating"].int) - rating) }
                    if let pick { pairedUid = pick["uid"].string; proposedAt = now; partner = pick }
                }
                let mutual = partner?["pairedUid"].string == uid
                if mutual && pairedSince == 0 { pairedSince = now }
                if !mutual { ready = false }
                phase = mutual ? .paired : .searching
                opponent = mutual ? partner?["displayName"].string ?? "" : ""
                opponentRating = mutual ? Int(partner?["rating"].int ?? 0) : 0
                opponentReady = mutual && partner?["ready"].bool == true
                iAmReady = mutual && ready
                if mutual { notice = "" }
                if let p = partner, mutual, ready, p["ready"].bool, uid < p["uid"].string {
                    let id = Firestore.newId(), opp = p["uid"].string
                    var writes: [FSWrite] = [.set("duels/\(id)", [
                        "player1Uid": .string(uid), "player1Name": .string(String(name.prefix(100))), "player2Uid": .string(opp),
                        "player2Name": .string(p["displayName"].string), "status": .string("ACTIVE"), "currentRound": .int(0),
                        "player1Score": .int(0), "player2Score": .int(0), "winnerUid": .string(""), "createdAt": .int(Firestore.nowMs), "endedBy": .string(""),
                        "mode": .string(searchMode.rawValue), "rounds": .int(Int64(searchMode.rounds))], mustNotExist: true)]
                    let bigPool = p["v"].int >= DuelContent.version
                    for (i, r) in DuelContent.buildRounds(searchMode, bigPool: bigPool).enumerated() { writes.append(.set("duels/\(id)/rounds/\(i)", r)) }
                    if (try? await Firestore.commit([writes[0]])) != nil, (try? await Firestore.commit(Array(writes.dropFirst()))) != nil {
                        duelId = id; phase = .playing
                        Task { for _ in 0..<12 { try? await Firestore.commit([.set("duelQueue/\(uid)", queueDoc(name, duel: id, matched: opp))])
                                try? await Task.sleep(nanoseconds: 5_000_000_000); if duelId != id { break } }
                            try? await Firestore.commit([.delete("duelQueue/\(uid)")]) }
                        await watch(); return
                    }
                }
                guard phase == .searching || phase == .paired else { break }
                do { try await Firestore.commit([.set("duelQueue/\(uid)", queueDoc(name))]) }
                catch FSError.denied { notice = tr("Couldn't start a duel right now. Try again in a moment."); phase = .idle; return }
                catch {}
                try? await Task.sleep(nanoseconds: pairedUid.isEmpty ? UInt64(2_500 + Int.random(in: 0...600)) * 1_000_000 : 1_500_000_000)
            }
        }
    }

    func start() { if phase == .paired { ready = true; iAmReady = true } }
    func skip() { if !pairedUid.isEmpty { skipUntil[pairedUid] = Firestore.nowMs + 60_000 }; ready = false; opponent = ""; phase = .searching }
    func cancel() {
        loop?.cancel(); reset(); phase = .idle
        if let uid { Task { try? await Firestore.commit([.delete("duelQueue/\(uid)")]) } }
    }
    private func reset() { pairedUid = ""; ready = false; iAmReady = false; opponentReady = false; opponent = ""; notice = ""; duelId = ""; duel = nil; rounds = []; ratingDelta = nil }

    /// Follows the duel until it ends, advancing a round once both answers are in (whichever phone sees it first).
    func watch() async {
        while !Task.isCancelled, phase == .playing, !duelId.isEmpty {
            if let d = try? await Firestore.get("duels/\(duelId)") { duel = d }
            rounds = ((try? await Firestore.query("rounds", parent: "duels/\(duelId)", limit: 7)) ?? []).sorted { $0.id < $1.id }
            guard let d = duel else { break }
            if d["status"].string != "ACTIVE" { await settle(d); phase = .done; return }
            let i = Int(d["currentRound"].int)
            if i < rounds.count {
                let r = rounds[i], c1 = r["player1Correct"].int, c2 = r["player2Correct"].int
                if c1 >= 0, c2 >= 0, settled.insert("\(duelId):\(i)").inserted {
                    let total = totalRounds, choice = DuelContent.choiceKinds.contains(r["kind"].string)
                    var d = d
                    if choice {
                        // A moment for both players to see the right answer before the next question.
                        try? await Task.sleep(nanoseconds: 1_800_000_000)
                        guard let now = try? await Firestore.get("duels/\(duelId)") else { settled.remove("\(duelId):\(i)"); continue }
                        duel = now; d = now
                        if d["status"].string != "ACTIVE" || Int(d["currentRound"].int) != i { continue }   // the other phone moved on
                    }
                    let t1 = r["player1AnswerMs"].int, t2 = r["player2AnswerMs"].int
                    let last = i == total - 1
                    let g1 = choice ? DuelContent.points(correct: c1 > 0, elapsedMs: t1, last: last) : c1 + (t1 <= t2 ? 1 : 0)
                    let g2 = choice ? DuelContent.points(correct: c2 > 0, elapsedMs: t2, last: last) : c2 + (t2 <= t1 ? 1 : 0)
                    let s1 = d["player1Score"].int + g1, s2 = d["player2Score"].int + g2
                    var f: [String: FSValue] = ["player1Score": .int(s1), "player2Score": .int(s2), "currentRound": .int(Int64(i + 1))]
                    if i + 1 >= total {
                        f["status"] = .string("COMPLETED")
                        f["winnerUid"] = .string(s1 > s2 ? d["player1Uid"].string : s2 > s1 ? d["player2Uid"].string : "")
                    }
                    if (try? await Firestore.commit([.update("duels/\(duelId)", f)])) == nil, i + 1 < total { settled.remove("\(duelId):\(i)") }
                    continue
                }
            }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
        }
    }

    var isP1: Bool { duel?["player1Uid"].string == uid }
    func answer(_ i: Int, _ given: [String]) async {
        guard i < rounds.count else { return }
        let want = rounds[i]["blankedWords"].array.map(\.string)
        let strip = CharacterSet(charactersIn: ",.;:?!")
        let n = zip(want, given).filter { $0.0.lowercased() == $0.1.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: strip).lowercased() }.count
        let side = isP1 ? "player1" : "player2"
        try? await Firestore.commit([.update("duels/\(duelId)/rounds/\(i)", ["\(side)AnswerMs": .int(Firestore.nowMs), "\(side)Correct": .int(Int64(n))])])
    }

    /// A pick in a choice round: right or wrong, and how long it took (a missed timer is wrong).
    func choose(_ i: Int, _ option: String, _ ms: Int64) async {
        guard i < rounds.count else { return }
        let right = !option.isEmpty && option == rounds[i]["blankedWords"].array.first?.string
        let side = isP1 ? "player1" : "player2"
        try? await Firestore.commit([.update("duels/\(duelId)/rounds/\(i)", ["\(side)AnswerMs": .int(min(max(ms, 0), Int64(DuelContent.seconds) * 1000)),
                                                                         "\(side)Correct": .int(right ? 1 : 0)])])
    }

    private func settle(_ d: FSDoc) async {
        guard ratingDelta == nil, d["status"].string == "COMPLETED" else { return }
        let me = isP1 ? d["player1Score"].int : d["player2Score"].int, them = isP1 ? d["player2Score"].int : d["player1Score"].int
        let result = me > them ? 1.0 : me < them ? 0.0 : 0.5
        let opp = Double(opponentRating > 0 ? opponentRating : rating)
        let expected = 1 / (1 + pow(10, (opp - Double(rating)) / 400))
        let delta = Int((24 * (result - expected)).rounded())
        rating = min(3000, max(100, rating + delta)); ratingDelta = delta
    }

    func abandon() {
        guard let uid, !duelId.isEmpty else { cancel(); return }
        let id = duelId
        Task { try? await Firestore.commit([.update("duels/\(id)", ["status": .string("ABANDONED"), "endedBy": .string(uid)])]) }
        cancel()
    }
}

struct DuelsView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var m = DuelModel()
    @State private var answers = ["", "", ""]
    @State private var answered: Set<Int> = []
    @State private var shareInfo: DuelShareInfo?

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T("⚔️ SCRIPTURE DUELS").font(.hs(12, .bold)).foregroundStyle(HS.readable(0xD9B49F))
                    T(m.phase == .playing || m.phase == .done ? DuelMode.of(m.duel?["mode"].string ?? "").title : "Pick a duel, head-to-head").font(.hs(24)).foregroundStyle(HS.text)
                    D(tr("Your rating: \(m.rating)")).font(.hs(13)).foregroundStyle(HS.textSecondary)
                    if !m.notice.isEmpty { D(m.notice).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                    switch m.phase {
                    case .idle:
                        T("Choose a duel").font(.hs(13, .semibold)).foregroundStyle(HS.textMuted)
                        ForEach(DuelMode.allCases) { k in modeCard(k) }
                        GoldButton(title: "Find an opponent") { m.search(name: store.name) }
                    case .searching:
                        HStack { ProgressView(); T("Looking for someone to duel…").font(.hs(14)).foregroundStyle(HS.text) }
                        T(DuelMode.of(m.modeId).title).font(.hs(13)).foregroundStyle(HS.textSecondary)
                        Button(tr("Cancel")) { m.cancel() }.buttonStyle(.bordered)
                    case .paired:
                        GlassCard {
                            VStack(alignment: .leading, spacing: 8) {
                                D(tr("Opponent found: \(m.opponent)")).font(.hs(16, .bold)).foregroundStyle(HS.text)
                                T(DuelMode.of(m.modeId).title).font(.hs(13)).foregroundStyle(HS.textSecondary)
                                D(tr("Rating \(m.opponentRating)")).font(.hs(12)).foregroundStyle(HS.textMuted)
                                if m.iAmReady { T(m.opponentReady ? "Starting…" : "Waiting for them to tap Start…").font(.hs(13)).foregroundStyle(HS.textSecondary) }
                                else { GoldButton(title: "Start duel") { m.start() } }
                                Button(tr("Find someone else")) { m.skip() }.font(.hs(12))
                            }
                        }
                    case .playing: playing
                    case .done: done
                    }
                }.padding(20)
            }
        }
        .onDisappear { if m.phase == .searching || m.phase == .paired { m.cancel() } }
        .sheet(item: $shareInfo) { DuelShareView(info: $0) }
    }

    @ViewBuilder private var playing: some View {
        let i = Int(m.duel?["currentRound"].int ?? 0)
        let me = m.isP1 ? m.duel?["player1Score"].int ?? 0 : m.duel?["player2Score"].int ?? 0
        let them = m.isP1 ? m.duel?["player2Score"].int ?? 0 : m.duel?["player1Score"].int ?? 0
        let opp = m.isP1 ? m.duel?["player2Name"].string ?? "" : m.duel?["player1Name"].string ?? ""
        let total = m.totalRounds
        D(tr("Round \(min(i + 1, total)) of \(total) · You \(me) – \(them) \(opp)")).font(.hs(14, .semibold)).foregroundStyle(HS.text)
        if i < m.rounds.count, DuelContent.choiceKinds.contains(m.rounds[i]["kind"].string) {
            DuelChoiceRound(m: m, round: m.rounds[i], index: i, last: i == total - 1, opponent: opp).id("\(m.duelId)-\(i)")
        } else if i < m.rounds.count, let v = VerseMemory.all.first(where: { $0.id == m.rounds[i]["verseId"].string })
                    ?? DuelContent.verse(m.rounds[i]["verseId"].string).map({ MemoryVerse(id: $0.id, ref: $0.ref, text: $0.en, premium: false) }) {
            let blanks = m.rounds[i]["blankedWords"].array.map(\.string)
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    D(Self.blanked(v.text, blanks)).font(.hs(16)).foregroundStyle(HS.text)
                    D(v.ref).font(.hs(12)).foregroundStyle(HS.textMuted)
                    if answered.contains(i) { T("Answer sent. Waiting for your opponent…").font(.hs(13)).foregroundStyle(HS.textSecondary) }
                    else {
                        ForEach(0..<blanks.count, id: \.self) { k in
                            TextField(tr("Word \(k + 1)"), text: $answers[k]).textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                        }
                        GoldButton(title: "Send") { let a = answers; answered.insert(i); answers = ["", "", ""]; Task { await m.answer(i, a) } }
                    }
                }
            }
        } else { ProgressView() }
        Button(tr("Leave the duel"), role: .destructive) { m.abandon(); answered = [] }.font(.hs(12))
    }

    @ViewBuilder private var done: some View {
        let d = m.duel
        let st = d?["status"].string ?? ""
        let w = d?["winnerUid"].string ?? ""
        D(st == "ABANDONED" ? tr("The duel ended early.") : w.isEmpty ? tr("It's a tie!") : w == m.uid ? tr("You won! 🎉") : tr("Good duel. They won this one."))
            .font(.hs(22, .bold)).foregroundStyle(HS.text)
        if let r = m.ratingDelta { D(tr("Rating \(r >= 0 ? "+" : "")\(r) → \(m.rating)")).font(.hs(14)).foregroundStyle(HS.textSecondary) }
        // A win or a tie can be shared as a picture (only this player's own name, never the other player's).
        if st != "ABANDONED" && (w.isEmpty || w == m.uid) {
            Button {
                let me = Int(m.isP1 ? d?["player1Score"].int ?? 0 : d?["player2Score"].int ?? 0)
                let them = Int(m.isP1 ? d?["player2Score"].int ?? 0 : d?["player1Score"].int ?? 0)
                let name = m.isP1 ? d?["player1Name"].string ?? "" : d?["player2Name"].string ?? ""
                shareInfo = DuelShareInfo(myScore: me, theirScore: them, tied: w.isEmpty, rating: m.rating, delta: m.ratingDelta ?? 0,
                                          name: name.trimmingCharacters(in: .whitespacesAndNewlines))
            } label: {
                T(w.isEmpty ? "Share the tie" : "Share my win").font(.hs(15, .semibold)).foregroundStyle(HS.gold)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(Capsule().strokeBorder(HS.gold.opacity(0.7), lineWidth: 1))
            }
        }
        GoldButton(title: "Duel again") { answered = []; m.search(name: store.name) }
    }

    private func modeCard(_ k: DuelMode) -> some View {
        let on = m.modeId == k.rawValue
        return Button { m.modeId = k.rawValue } label: {
            HStack(spacing: 12) {
                Image(systemName: k.symbol).font(.system(size: 20)).foregroundStyle(on ? HS.gold : HS.textSecondary).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    T(k.title).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    T(k.blurb).font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                    T(k.howItGoes).font(.hs(11)).foregroundStyle(HS.textMuted)
                }
                Spacer(minLength: 0)
                if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(HS.gold) }
            }
            .multilineTextAlignment(.leading)
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(on ? HS.gold.opacity(0.12) : Color.white.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(on ? HS.gold.opacity(0.8) : Color.white.opacity(0.12), lineWidth: 1))
        }.buttonStyle(.plain)
    }

    /// The verse with each missing word shown as a blank, in order.
    static func blanked(_ text: String, _ blanks: [String]) -> String {
        var left = blanks, out: [String] = []
        let strip = CharacterSet(charactersIn: ",.;:'\"?!’‘")
        for w in text.split(separator: " ").map(String.init) {
            if let f = left.first, w.trimmingCharacters(in: strip) == f { out.append(w.replacingOccurrences(of: f, with: "_____")); left.removeFirst() } else { out.append(w) }
        }
        return out.joined(separator: " ")
    }
}

/// A multiple-choice round: 15 seconds, four answers, one tap. The tap is final; the right answer shows straight after,
/// with the points, and the next round comes once both players have answered (or run out of time). Android: DuelChoiceRound.
struct DuelChoiceRound: View {
    @ObservedObject var m: DuelModel
    let round: FSDoc
    let index: Int
    let last: Bool
    let opponent: String
    @State private var chosen: String?
    @State private var took: Int64 = 0
    @State private var started = Date()
    @State private var now = Date()
    private let tick = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    private var limit: Double { Double(DuelContent.seconds) }
    private var mine: Int64 { m.isP1 ? round["player1Correct"].int : round["player2Correct"].int }
    private var theirs: Int64 { m.isP1 ? round["player2Correct"].int : round["player1Correct"].int }
    private var done: Bool { chosen != nil || mine >= 0 }
    private var answer: String { round["blankedWords"].array.first?.string ?? "" }

    var body: some View {
        let q = DuelContent.question(round)
        let elapsed = now.timeIntervalSince(started)
        VStack(alignment: .leading, spacing: 12) {
            if last {
                T("Double points!").font(.hs(13, .bold)).foregroundStyle(HS.gold)
                    .padding(.horizontal, 12).padding(.vertical, 4).background(Capsule().fill(HS.gold.opacity(0.15)))
                    .frame(maxWidth: .infinity)
            }
            ProgressView(value: done ? 0 : max(0, 1 - elapsed / limit)).tint(!done && elapsed > limit - 5 ? .orange : HS.gold)
            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    D(q.0.uppercased()).font(.hs(12, .bold)).foregroundStyle(HS.gold)
                    D(q.1).font(.hs(17)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(round["options"].array.map(\.string), id: \.self) { o in
                let right = o == answer, picked = chosen == o
                Button {
                    guard !done else { return }
                    let ms = Int64(Date().timeIntervalSince(started) * 1000)
                    chosen = o; took = ms
                    Task { await m.choose(index, o, ms) }
                } label: {
                    D(DuelContent.option(round, o)).font(.hs(15, done && right ? .semibold : .regular)).foregroundStyle(HS.text)
                        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 52)
                        .background(RoundedRectangle(cornerRadius: 14).fill(done && right ? Color.green.opacity(0.18) : done && picked ? Color.orange.opacity(0.15) : Color.white.opacity(0.05)))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(done && right ? Color.green : done && picked ? Color.orange : Color.white.opacity(0.18), lineWidth: 1))
                }.buttonStyle(.plain).disabled(done)
            }
            if done {
                let got = chosen.map { $0 == answer } ?? (mine > 0)
                D(chosen == "" ? tr("Time's up")
                  : got && chosen != nil ? tr("Correct! +{0}").replacingOccurrences(of: "{0}", with: "\(DuelContent.points(correct: true, elapsedMs: took, last: last))")
                  : got ? tr("Correct!") : tr("Not this time"))
                    .font(.hs(15, .bold)).foregroundStyle(got ? Color.green : Color.orange).frame(maxWidth: .infinity)
                let who = opponent.isEmpty ? tr("Your opponent") : opponent
                D((theirs < 0 ? tr("Waiting for {0}…") : theirs > 0 ? tr("{0} got it right") : tr("{0} missed it")).replacingOccurrences(of: "{0}", with: who))
                    .font(.hs(13)).foregroundStyle(HS.textSecondary).frame(maxWidth: .infinity)
            }
        }
        .onReceive(tick) { t in
            now = t
            if !done && t.timeIntervalSince(started) >= limit {
                chosen = ""; took = Int64(limit * 1000)
                Task { await m.choose(index, "", Int64(limit * 1000)) }
            }
        }
    }
}
