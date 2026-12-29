import SwiftUI
import UserNotifications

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
    /// When this search began (the clock on the searching screen).
    @Published var searchStarted: Date?
    @SealedStorage("duelRating") var rating = 1000
    /// The kind of duel picked on the duel screen (DuelMode), kept between duels.
    @SealedStorage("duelMode") private(set) var modeId = "blanks"

    // The storage wrapper registers view changes only when hosted by a View.
    // Here the view observes the model, so publish the selection explicitly.
    func selectMode(_ mode: DuelMode) {
        guard modeId != mode.rawValue else { return }
        objectWillChange.send()
        modeId = mode.rawValue
    }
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

    /// Who this person is paired with (for Report and Block on the "Opponent found" screen).
    var opponentUid: String { pairedUid }

    func search(name rawName: String) {
        guard let uid, phase == .idle || phase == .done else { return }
        // A name that wouldn't pass the content filter isn't shown to strangers: the opponent sees "Opponent" instead.
        let name = ContentFilter.isClean(rawName) ? rawName : ""
        reset(); searchMode = DuelMode.of(modeId); phase = .searching; searchStarted = Date()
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
                        && (skipUntil[$0["uid"].string] ?? 0) <= now && !BlockList.shared.isBlocked($0["uid"].string) }
                    let pick = free.filter { $0["pairedUid"].string == uid }.min { $0["uid"].string < $1["uid"].string }
                        ?? free.filter { $0["pairedUid"].string.isEmpty && uid < $0["uid"].string }
                            .min { abs(Int($0["rating"].int) - rating) < abs(Int($1["rating"].int) - rating) }
                    if let pick { pairedUid = pick["uid"].string; proposedAt = now; partner = pick }
                }
                let mutual = partner?["pairedUid"].string == uid
                if mutual && pairedSince == 0 { pairedSince = now }
                if !mutual { ready = false }
                phase = mutual ? .paired : .searching
                let shownName = partner?["displayName"].string ?? ""
                opponent = mutual && ContentFilter.isClean(shownName) ? shownName : ""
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

    /// Android's settleDuelRating: Elo (K 24) against the opponent's rating on the server (publicProfiles), saved on
    /// this phone and on this account's public profile so the next opponent plays against the real number.
    private func settle(_ d: FSDoc) async {
        guard ratingDelta == nil, d["status"].string == "COMPLETED" else { return }
        let me = isP1 ? d["player1Score"].int : d["player2Score"].int, them = isP1 ? d["player2Score"].int : d["player1Score"].int
        let result = me > them ? 1.0 : me < them ? 0.0 : 0.5
        let oppUid = isP1 ? d["player2Uid"].string : d["player1Uid"].string
        var opp = Double(opponentRating > 0 ? opponentRating : rating)
        if !oppUid.isEmpty, let p = try? await Firestore.get("publicProfiles/\(oppUid)"), p["duelRating"].int > 0 { opp = Double(p["duelRating"].int) }
        let expected = 1 / (1 + pow(10, (opp - Double(rating)) / 400))
        let delta = Int((24 * (result - expected)).rounded())
        rating = min(3000, max(100, rating + delta)); ratingDelta = delta
        if let uid {
            let myName = (isP1 ? d["player1Name"].string : d["player2Name"].string).trimmingCharacters(in: .whitespacesAndNewlines)
            let pub = try? await Firestore.get("publicProfiles/\(uid)")
            let name = String((myName.isEmpty ? pub?["displayName"].string ?? "" : myName).prefix(100))
            try? await Firestore.commit([.merge("publicProfiles/\(uid)", ["displayName": .string(name), "duelRating": .int(Int64(rating))])])
        }
    }

    /// Leave a duel before the end: it ends for both players with no winner and no rating change.
    func abandon() {
        guard let uid, !duelId.isEmpty else { cancel(); return }
        let id = duelId
        loop?.cancel()
        Task { try? await Firestore.commit([.update("duels/\(id)", ["status": .string("ABANDONED"), "endedBy": .string(uid)])]) }
        if let d = duel { duel = FSDoc(path: d.path, fields: d.fields.merging(["status": .string("ABANDONED"), "endedBy": .string(uid)]) { _, n in n }) }
        phase = .done
    }

    /// Done: back to picking a duel (the same kind stays picked).
    func leave() { loop?.cancel(); reset(); phase = .idle }

    /// "Duel again": the same kind of duel, against whoever is looking now.
    func again(name: String) { leave(); search(name: name) }
}

struct DuelsView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var m = DuelModel()
    @State private var answers = ["", "", ""]
    @State private var answered: Set<Int> = []
    @State private var shareInfo: DuelShareInfo?
    @State private var confirmLeave = false
    @SealedStorage("duelAlertsOn") private var alerts = false
    private static let amber = Color(hex: 0xFBBF24)
    private static let ink = Color(hex: 0x1F1B16)
    private var warning: Color { HS.ink(0xEA580C) }

    private var inGame: Bool { m.phase == .playing && m.duel?["status"].string == "ACTIVE" }

    var body: some View { TeenGuard(screen: "DuelsView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header.padding(.bottom, 8)
                    switch m.phase {
                    case .idle: idle
                    case .searching: searching
                    case .paired: found
                    case .playing: playing
                    case .done:
                        if m.duel?["status"].string == "ABANDONED" { ended } else { result }
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 8)
            }
        }
        .navigationBarBackButtonHidden(inGame || m.phase == .searching || m.phase == .paired)
        .toolbar {
            if inGame || m.phase == .searching || m.phase == .paired {
                ToolbarItem(placement: .topBarLeading) {
                    Button { goBack() } label: { Image(systemName: "chevron.left") }.accessibilityLabel(tr("Back"))
                }
            }
        }
        // Leaving the screen never strands anyone: searching stops, and a game in progress asks first.
        .alert(tr("Leave this duel?"), isPresented: $confirmLeave) {
            Button(tr("Leave duel"), role: .destructive) { m.abandon(); answered = [] }
            Button(tr("Keep playing"), role: .cancel) {}
        } message: { T("The duel ends for both of you. No one wins and your rating doesn't change.") }
        .onDisappear { if m.phase == .searching || m.phase == .paired { m.cancel() } }
        .sheet(item: $shareInfo) { DuelShareView(info: $0) }
    }

    private func goBack() {
        if inGame { confirmLeave = true }
        else { if m.phase == .searching || m.phase == .paired { m.cancel() }; dismiss() }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                T("⚔️ SCRIPTURE DUELS").font(.hs(12, .bold)).foregroundStyle(HS.readable(0xFBBF24))
                T(m.duel == nil ? "Pick a duel, head-to-head" : DuelMode.of(m.duel?["mode"].string ?? "").title)
                    .font(.hs(18, .bold)).foregroundStyle(HS.text)
            }
            Spacer()
            D(tr("Rating \(m.rating)")).font(.hs(12, .bold)).foregroundStyle(HS.gold)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 10).fill(HS.cardFill))
        }
    }

    // MARK: Pick a duel

    @ViewBuilder private var idle: some View {
        T("Choose a duel").font(.hs(13, .semibold)).foregroundStyle(HS.textMuted).padding(.top, 4).padding(.bottom, 10)
        ForEach(DuelMode.allCases) { k in modeCard(k).padding(.bottom, 8) }
        // Shareable challenges (DuelChallenge): the same questions for everyone, played whenever; no rating. Hidden when the owner pauses them.
        DuelChallengeEntryButtons(modeId: m.modeId)
        // Never blocked by the phone's own "offline" guess: the search simply tries, and says so if it can't reach anyone.
        GoldButton(title: "Find a Duel") { m.search(name: store.name) }.padding(.top, 12)
        // Off until asked for: a note when someone else starts looking, so two people who want a game find each other.
        Toggle(isOn: $alerts) {
            VStack(alignment: .leading, spacing: 2) {
                T("Tell me when someone wants a duel").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                T("A notification when a player is waiting. Never at night.").font(.hs(12)).foregroundStyle(HS.textMuted)
            }
        }
        .tint(HS.goldButton).padding(.top, 20)
        .onChange(of: alerts) { on in DuelAlertsLocal.set(on) }
    }

    // MARK: Looking for an opponent

    private var searching: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let waited = m.searchStarted.map { max(0, Int(ctx.date.timeIntervalSince($0))) } ?? 0
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    ProgressView().controlSize(.large).tint(Self.amber)
                    Spacer().frame(height: 16)
                    T("Looking for an opponent").font(.hs(17, .bold)).foregroundStyle(HS.text)
                    T(DuelMode.of(m.modeId).title).font(.hs(13)).foregroundStyle(HS.textSecondary)
                    Spacer().frame(height: 4)
                    D(String(format: "%d:%02d", waited / 60, waited % 60)).font(.hs(15, .semibold)).foregroundStyle(HS.gold)
                    Spacer().frame(height: 8)
                    if !m.notice.isEmpty {
                        D(m.notice).font(.hs(13, .semibold)).foregroundStyle(HS.gold).multilineTextAlignment(.center).padding(.bottom, 6)
                    }
                    T(waited < 20 ? "You'll be matched with someone near your rating."
                      : "No one is free right now. Keep this screen open and we'll keep looking, or invite a friend.")
                        .font(.hs(13)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center)
                }
                .padding(24).frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 20).fill(HS.cardFill))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(HS.overlay(0.12), lineWidth: 1))
                .padding(.top, 24)
                Spacer().frame(height: 20)
                if waited >= 20 {
                    ShareLink(item: tr("Duel me on Bible verses in HolySteps! Open the Faith tab, tap Scripture Duels, then Find a Duel at the same time as me.") + " " + ShareLinks.text(.duel)) {
                        T("Invite a friend to duel").font(.hs(15, .heavy)).foregroundStyle(Self.ink)
                            .frame(maxWidth: .infinity, minHeight: 52).background(RoundedRectangle(cornerRadius: 14).fill(Self.amber))
                    }
                    Spacer().frame(height: 10)
                    NavigationLink { VerseMemoryView().onAppear { m.cancel() } } label: {
                        outlined("Practice on your own instead", color: HS.text, edge: HS.overlay(0.35))
                    }.buttonStyle(.plain)
                    Spacer().frame(height: 10)
                }
                Button { m.cancel() } label: { outlined("Stop searching", color: warning, edge: warning.opacity(0.6), bold: true) }.buttonStyle(.plain)
            }
        }
    }

    // MARK: Opponent found

    private var found: some View {
        let who = m.opponent.isEmpty ? tr("Your opponent") : m.opponent
        return VStack(spacing: 0) {
            VStack(spacing: 0) {
                T("OPPONENT FOUND").font(.hs(12, .bold)).foregroundStyle(HS.gold)
                T(DuelMode.of(m.modeId).title).font(.hs(13)).foregroundStyle(HS.textSecondary)
                Spacer().frame(height: 10)
                D(who).font(.hs(22, .heavy)).foregroundStyle(HS.text).multilineTextAlignment(.center)
                Spacer().frame(height: 4)
                D(tr("Rating \(m.opponentRating)")).font(.hs(14)).foregroundStyle(HS.textSecondary)
                Spacer().frame(height: 16)
                readyRow(tr("You"), m.iAmReady)
                Spacer().frame(height: 6)
                readyRow(who, m.opponentReady)
            }
            .padding(24).frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 20).fill(HS.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Self.amber.opacity(0.6), lineWidth: 1))
            .padding(.top, 24)
            Spacer().frame(height: 20)
            if !m.iAmReady {
                Button { m.start() } label: {
                    T("Start duel").font(.hs(17, .heavy)).foregroundStyle(Self.ink)
                        .frame(maxWidth: .infinity, minHeight: 56).background(RoundedRectangle(cornerRadius: 14).fill(Self.amber))
                }.buttonStyle(.plain)
                Spacer().frame(height: 6)
                T("The duel begins when you both tap Start.").font(.hs(13)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center)
            } else {
                ProgressView().tint(Self.amber)
                Spacer().frame(height: 10)
                D(m.opponentReady ? tr("Starting the duel…") : tr("Waiting for \(who) to tap Start…"))
                    .font(.hs(15, .semibold)).foregroundStyle(HS.text).multilineTextAlignment(.center)
            }
            Spacer().frame(height: 20)
            Button { m.skip() } label: { outlined("Find someone else", color: HS.text, edge: HS.overlay(0.35)) }.buttonStyle(.plain)
            Spacer().frame(height: 10)
            Button { m.cancel() } label: { outlined("Cancel", color: warning, edge: warning.opacity(0.6), bold: true) }.buttonStyle(.plain)
            Spacer().frame(height: 10)
            Menu {
                ReportBlockButtons(kind: "displayName", refPath: "duelQueue/\(m.opponentUid)", authorUid: m.opponentUid, authorName: who,
                                   excerpt: m.opponent, onReported: { m.notice = $0 }, canBlock: false)
                Button(tr("Block this person"), role: .destructive) { BlockList.shared.block(m.opponentUid, name: who); m.skip() }
            } label: { T("Report or block").font(.hs(13)).foregroundStyle(HS.textMuted).frame(minHeight: 44) }
        }
    }

    private func readyRow(_ who: String, _ ready: Bool) -> some View {
        HStack {
            D(who).font(.hs(15)).foregroundStyle(HS.text).lineLimit(1)
            Spacer()
            T(ready ? "✓ Ready" : "Not ready yet").font(.hs(14, .semibold)).foregroundStyle(ready ? HS.body : HS.textSecondary)
        }
    }

    private func outlined(_ title: String, color: Color, edge: Color, bold: Bool = false) -> some View {
        T(title).font(.hs(15, bold ? .bold : .semibold)).foregroundStyle(color)
            .frame(maxWidth: .infinity, minHeight: 52)
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(edge, lineWidth: 1))
            .contentShape(Rectangle())
    }

    // MARK: Playing

    @ViewBuilder private var playing: some View {
        let i = Int(m.duel?["currentRound"].int ?? 0)
        let me = m.isP1 ? m.duel?["player1Score"].int ?? 0 : m.duel?["player2Score"].int ?? 0
        let them = m.isP1 ? m.duel?["player2Score"].int ?? 0 : m.duel?["player1Score"].int ?? 0
        let opp = m.isP1 ? m.duel?["player2Name"].string ?? "" : m.duel?["player1Name"].string ?? ""
        let total = m.totalRounds
        HStack {
            D(tr("You: \(me)")).font(.hs(15, .bold)).foregroundStyle(HS.body)
            Spacer()
            D(tr("Round \(min(i + 1, total)) of \(total)")).font(.hs(13)).foregroundStyle(HS.textMuted)
            Spacer()
            D("\(opp.isEmpty ? tr("Opponent") : opp): \(them)").font(.hs(15, .bold)).foregroundStyle(warning).lineLimit(1)
        }
        .padding(.bottom, 20)
        if i < m.rounds.count, DuelContent.choiceKinds.contains(m.rounds[i]["kind"].string) {
            DuelChoiceRound(m: m, round: m.rounds[i], index: i, last: i == total - 1, opponent: opp).id("\(m.duelId)-\(i)")
            leaveButton
        } else if i < m.rounds.count, let v = VerseMemory.all.first(where: { $0.id == m.rounds[i]["verseId"].string })
                    ?? DuelContent.verse(m.rounds[i]["verseId"].string).map({ MemoryVerse(id: $0.id, ref: $0.ref, text: $0.en, premium: false) }) {
            let blanks = m.rounds[i]["blankedWords"].array.map(\.string)
            let mine = m.isP1 ? m.rounds[i]["player1Correct"].int : m.rounds[i]["player2Correct"].int
            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    D("\"\(Self.blanked(v.text, blanks))\"").font(.hs(16)).lineSpacing(6).foregroundStyle(HS.text)
                    D("— " + v.ref).font(.hs(12, .semibold)).foregroundStyle(HS.peach)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer().frame(height: 20)
            if answered.contains(i) || mine >= 0 {
                BlanksWaiting(who: opp.isEmpty ? tr("Your opponent") : opp, warning: warning) { confirmLeave = true }.id("wait-\(m.duelId)-\(i)")
            } else {
                ForEach(0..<blanks.count, id: \.self) { k in
                    TextField(tr("Blank \(k + 1)"), text: $answers[k]).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .font(.hs(16)).foregroundStyle(HS.text).padding(14)
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(HS.overlay(0.2), lineWidth: 1))
                        .padding(.bottom, 10)
                }
                Button {
                    let a = answers; answered.insert(i); answers = ["", "", ""]; Task { await m.answer(i, a) }
                } label: {
                    T("Submit").font(.hs(16, .heavy)).foregroundStyle(Self.ink)
                        .frame(maxWidth: .infinity, minHeight: 50).background(RoundedRectangle(cornerRadius: 14).fill(Self.amber))
                }.buttonStyle(.plain)
                leaveButton
            }
        } else {
            ProgressView().tint(Self.amber).frame(maxWidth: .infinity, minHeight: 200)
            leaveButton
        }
        Spacer().frame(height: 24)
    }

    private var leaveButton: some View {
        Button { confirmLeave = true } label: {
            T("Leave duel").font(.hs(15, .semibold)).foregroundStyle(warning).frame(maxWidth: .infinity, minHeight: 48)
        }.buttonStyle(.plain).padding(.top, 12)
    }

    // MARK: The end

    /// The duel ended early: say who left, plainly, with no winner and no rating change.
    private var ended: some View {
        let d = m.duel
        let opp = (m.isP1 ? d?["player2Name"].string ?? "" : d?["player1Name"].string ?? "")
        let who = opp.isEmpty ? tr("Your opponent") : opp
        let iLeft = d?["endedBy"].string == m.uid
        return VStack(spacing: 0) {
            T("🕊️").font(.scaled(56))
            Spacer().frame(height: 14)
            T("Duel ended").font(.hs(22, .heavy)).foregroundStyle(HS.text)
            Spacer().frame(height: 8)
            D(iLeft ? tr("You left the duel.") : tr("\(who) left the duel.")).font(.hs(15)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center)
            Spacer().frame(height: 4)
            T("No winner, and ratings don't change.").font(.hs(13)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center)
            Spacer().frame(height: 28)
            Button { answered = []; m.leave() } label: {
                T("Done").font(.hs(16, .heavy)).foregroundStyle(Self.ink)
                    .frame(maxWidth: .infinity, minHeight: 50).background(RoundedRectangle(cornerRadius: 14).fill(Self.amber))
            }.buttonStyle(.plain)
        }
        .padding(12).padding(.top, 40).frame(maxWidth: .infinity)
    }

    private var result: some View {
        let d = m.duel
        let me = Int(m.isP1 ? d?["player1Score"].int ?? 0 : d?["player2Score"].int ?? 0)
        let them = Int(m.isP1 ? d?["player2Score"].int ?? 0 : d?["player1Score"].int ?? 0)
        let opp = m.isP1 ? d?["player2Name"].string ?? "" : d?["player1Name"].string ?? ""
        let w = d?["winnerUid"].string ?? ""
        let tied = w.isEmpty, won = !tied && w == m.uid
        let delta = m.ratingDelta ?? 0
        return VStack(spacing: 0) {
            T(tied ? "🤝" : won ? "🏆" : "💪").font(.scaled(64))
            Spacer().frame(height: 16)
            T(tied ? "Tied match" : won ? "Victory!" : "Good fight").font(.hs(22, .heavy)).foregroundStyle(HS.text)
            Spacer().frame(height: 8)
            D(tr("You \(me) — \(them) \(opp.isEmpty ? tr("Opponent") : opp)")).font(.hs(14)).foregroundStyle(HS.textMuted)
            Spacer().frame(height: 10)
            D(tr("\(delta >= 0 ? "+" : "")\(delta) rating")).font(.hs(14, .bold)).foregroundStyle(delta >= 0 ? HS.body : warning)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12).fill(delta >= 0 ? HS.body.opacity(0.2) : warning.opacity(0.15)))
            Spacer().frame(height: 28)
            // A win or a tie can be shared as a picture (only this player's own name, never the other player's).
            if won || tied {
                Button {
                    let name = m.isP1 ? d?["player1Name"].string ?? "" : d?["player2Name"].string ?? ""
                    shareInfo = DuelShareInfo(myScore: me, theirScore: them, tied: tied, rating: m.rating, delta: delta,
                                              name: name.trimmingCharacters(in: .whitespacesAndNewlines))
                } label: {
                    T(tied ? "Share the tie" : "Share my win").font(.hs(15, .bold)).foregroundStyle(HS.gold)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.gold, lineWidth: 1))
                }.buttonStyle(.plain)
                Spacer().frame(height: 10)
            }
            Button { answered = []; m.again(name: store.name) } label: {
                T("Duel again").font(.hs(16, .bold)).foregroundStyle(HS.onGold)
                    .frame(maxWidth: .infinity, minHeight: 50).background(GoldSatin(shape: RoundedRectangle(cornerRadius: 14)))
            }.buttonStyle(.plain)
            Spacer().frame(height: 10)
            Button { answered = []; m.leave() } label: {
                T("Done").font(.hs(16, .bold)).foregroundStyle(HS.text)
                    .frame(maxWidth: .infinity, minHeight: 50).background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.gold.opacity(0.45), lineWidth: 1))
            }.buttonStyle(.plain)
        }
        .padding(12).padding(.top, 40).frame(maxWidth: .infinity)
    }

    private func modeCard(_ k: DuelMode) -> some View {
        let on = m.modeId == k.rawValue
        return Button { m.selectMode(k) } label: {
            HStack(spacing: 12) {
                Image(systemName: k.symbol).font(.scaled(22)).foregroundStyle(on ? HS.gold : HS.textSecondary).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    T(k.title).font(.hs(15, .bold)).foregroundStyle(HS.text)
                    T(k.blurb).font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                    T(k.howItGoes).font(.hs(11)).foregroundStyle(HS.textMuted)
                }
                Spacer(minLength: 0)
                if on { Image(systemName: "checkmark.circle").font(.scaled(20)).foregroundStyle(HS.gold) }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(on ? Self.amber.opacity(0.12) : HS.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(on ? Self.amber.opacity(0.8) : HS.overlay(0.12), lineWidth: 1))
        }.buttonStyle(.plain)
        .accessibilityIdentifier("duel-mode-" + k.rawValue)
        .accessibilityAddTraits(on ? .isSelected : [])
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

/// Fill the Gap, after sending: how long the wait has been, and once it's clearly too long, the way out up front.
struct BlanksWaiting: View {
    let who: String
    let warning: Color
    let onLeave: () -> Void
    @State private var started = Date()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let waited = max(0, Int(ctx.date.timeIntervalSince(started)))
            let clock = String(format: "%d:%02d", waited / 60, waited % 60)
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    T("✓ Your answer is in").font(.hs(15, .bold)).foregroundStyle(HS.body)
                    Spacer().frame(height: 12)
                    if waited < 45 {
                        ProgressView().tint(Color(hex: 0xFBBF24))
                        Spacer().frame(height: 10)
                        D(tr("Waiting for \(who)… \(clock)")).font(.hs(14)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center)
                    } else {
                        D(tr("\(who) hasn't answered for \(clock).")).font(.hs(15, .semibold)).foregroundStyle(HS.text).multilineTextAlignment(.center)
                        Spacer().frame(height: 4)
                        T("They may have left. You can keep waiting or end the duel; no one loses rating.")
                            .font(.hs(13)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center)
                        Spacer().frame(height: 14)
                        Button(action: onLeave) {
                            T("End the duel").font(.hs(15, .bold)).foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 50).background(RoundedRectangle(cornerRadius: 14).fill(warning))
                        }.buttonStyle(.plain)
                    }
                }
                .padding(18).frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HS.overlay(0.12), lineWidth: 1))
                if waited < 45 {
                    Button(action: onLeave) {
                        T("Leave duel").font(.hs(15, .semibold)).foregroundStyle(warning).frame(maxWidth: .infinity, minHeight: 48)
                    }.buttonStyle(.plain).padding(.top, 12)
                }
            }
        }
    }
}

/// "Tell me when someone wants a duel" on iPhone: while it's on and the app is open (or refreshing in the background),
/// the duel queue is checked and a local notification says someone is waiting. Same gentleness as Android's
/// DuelAlerts: never at night (10 pm to 7 am), at most one alert every 20 minutes, never for your own search.
@MainActor
enum DuelAlertsLocal {
    static var on: Bool { UserDefaults.hs.bool(forKey: "duelAlertsOn") }

    static func set(_ on: Bool) {
        UserDefaults.hs.set(on, forKey: "duelAlertsOn")
        if on { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in } }
        else { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["duelAlert"]) }
    }

    /// Looks at the queue once: someone else searching right now, and nothing told in the last 20 minutes.
    static func check() async {
        guard on, let uid = AccountStore.shared.uid else { return }
        let d = UserDefaults.hs
        let now = Date()
        let h = Calendar.current.component(.hour, from: now)
        guard h >= 7 && h < 22, now.timeIntervalSince1970 - d.double(forKey: "duelAlertAt") >= 20 * 60 else { return }
        let ms = Firestore.nowMs
        let q = (try? await Firestore.query("duelQueue", filters: [.init(field: "queuedAt", op: "GREATER_THAN", value: .int(ms - DuelModel.fresh))], orderBy: nil, limit: 20)) ?? []
        guard q.contains(where: { $0["uid"].string != uid && !$0["uid"].string.isEmpty && $0["pairedUid"].string.isEmpty
                                  && ($0["duelId"].string.isEmpty || $0["duelId"].string.hasPrefix("~")) }) else { return }
        d.set(now.timeIntervalSince1970, forKey: "duelAlertAt")
        let c = UNMutableNotificationContent()
        c.title = tr("Someone wants a Scripture duel")
        c.body = tr("They're waiting now. Tap to play.")
        c.sound = .default
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "duelAlert", content: c, trigger: nil))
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
            ProgressView(value: done ? 0 : max(0, 1 - elapsed / limit)).tint(!done && elapsed > limit - 5 ? HS.ink(0xEA580C) : HS.gold)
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
                        .background(RoundedRectangle(cornerRadius: 14).fill(done && right ? HS.body.opacity(0.18) : done && picked ? HS.ink(0xEA580C).opacity(0.15) : HS.overlay(0.05)))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(done && right ? HS.body : done && picked ? HS.ink(0xEA580C) : HS.overlay(0.18), lineWidth: 1))
                }.buttonStyle(.plain).disabled(done)
            }
            if done {
                let got = chosen.map { $0 == answer } ?? (mine > 0)
                D(chosen == "" ? tr("Time's up")
                  : got && chosen != nil ? tr("Correct! +{0}").replacingOccurrences(of: "{0}", with: "\(DuelContent.points(correct: true, elapsedMs: took, last: last))")
                  : got ? tr("Correct!") : tr("Not this time"))
                    .font(.hs(15, .bold)).foregroundStyle(got ? HS.body : HS.ink(0xEA580C)).frame(maxWidth: .infinity)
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
