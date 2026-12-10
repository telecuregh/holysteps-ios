import SwiftUI

/// Android's weekly Leagues (LeaguesScreen.kt, AppViewModel.loadLeague/syncLeagueProgress): each week you're placed
/// with up to 20 people at your tier, ranked by steps plus 1,500 a day for active days. At the week's end the top 3
/// move up and the bottom 3 move down. Same Firestore documents and rules as Android, so both phones share leagues.
enum LeagueTiers {
    /// Tier names and emoji follow Faith in Fitness: plants from Scripture at Full, plain tiers otherwise (the tier
    /// number is what's stored and shared; only the name changes).
    static var names: [Int: String] { FitnessFaith.faithFull ? FitnessWords.leagueFaithNames : FitnessWords.leagueNames }
    static var emoji: [Int: String] { FitnessFaith.faithFull ? FitnessWords.leagueFaithEmoji : FitnessWords.leagueEmoji }
    static let start = 5, capacity = 20, promote = 3, demote = 3
    static func name(_ t: Int) -> String { FitnessWords.leagueTier(t, faith: FitnessFaith.faithFull) }
    /// This week's Monday, as this phone's calendar sees it.
    static func weekStart(_ d: Date = Date()) -> String {
        var c = Calendar(identifier: .gregorian); c.firstWeekday = 2
        return AppStore.dayKey(c.dateInterval(of: .weekOfYear, for: d)?.start ?? d)
    }
}

struct LeagueStanding: Identifiable { let id, name: String; let steps, active: Int; var score: Int { steps + active * 1500 } }

/// Leagues are opt-in (owner decision D4): weekly steps shown to strangers are health data, so nobody is placed in a
/// league until they choose to join, and they show as an automatic nickname ("Walker 4821") unless they choose to
/// show their name. Owner rule (Dec 8): nobody loses league standing. On iPhone a league was only ever joined by
/// opening Leagues, so everyone already in one was playing: they keep their place and level, shown only as their
/// nickname, until they answer "Keep competing in leagues?" on the Leagues screen.
@MainActor
enum LeagueOptIn {
    static let key = "leagueOptIn", showNameKey = "leagueShowName", nickKey = "leagueNickname", askKey = "leagueKeepAsk"
    private static let cleanedKey = "leagueAutoJoinCleared_v1"

    static var on: Bool { UserDefaults.standard.bool(forKey: key) }
    /// An earlier player who hasn't answered "Keep competing in leagues?" yet.
    static var asking: Bool { UserDefaults.standard.bool(forKey: askKey) }
    /// In a league right now: joined, or an earlier player who hasn't answered yet.
    static var inLeague: Bool { on || asking }
    /// Their name shows only once they have joined themselves; until then, the nickname.
    static var showName: Bool { on && UserDefaults.standard.bool(forKey: showNameKey) }

    /// This person's nickname, drawn once (a random four-digit number) and kept on the phone.
    static var nickname: String {
        let d = UserDefaults.standard
        if let n = d.string(forKey: nickKey), LeagueNames.isNickname(n) { return n }
        let n = LeagueNames.nickname(Int.random(in: 1000...9999))
        d.set(n, forKey: nickKey)
        return n
    }

    /// The name others see in the league.
    static func shownName(_ name: String) -> String {
        LeagueNames.shown(showName: showName, name: name, nickname: nickname, clean: ContentFilter.isClean(name))
    }

    /// Joins: the account's choice is written first (users/{uid}.leagueOptIn, which firestore.rules can require before
    /// a league is found or joined), then leagues work as before.
    static func join() async {
        UserDefaults.standard.set(true, forKey: key)
        UserDefaults.standard.set(false, forKey: askKey)
        if let uid = await AccountStore.shared.ensureUid() {
            // Older rules don't take the field yet: joining still works there without it.
            try? await Firestore.commit([.merge("users/\(uid)", ["leagueOptIn": .bool(true)])])
        }
    }

    /// Leaves: the choice is written, this week's row (name and steps) is deleted and this account is taken off the
    /// league's member list (the rules allow removing only yourself). Nothing more is sent until they join again.
    static func leave() async {
        UserDefaults.standard.set(false, forKey: key)
        UserDefaults.standard.set(false, forKey: askKey)
        _ = await optOut()
    }

    /// Writes the opt-out and takes this account out of its league. True when the league part is done (or there is none).
    private static func optOut() async -> Bool {
        let d = UserDefaults.standard
        guard let uid = AccountStore.shared.uid else { return false }
        try? await Firestore.commit([.merge("users/\(uid)", ["leagueOptIn": .bool(false)])])
        let id = d.string(forKey: "leagueId") ?? ""
        guard !id.isEmpty else { return true }
        do { try await Firestore.commit([.delete("leagues/\(id)/members/\(uid)")]) } catch { return false }
        // Older rules don't let a member take themselves off the list; the row (name and steps) is gone either way.
        try? await Firestore.commit([.removeFromArray("leagues/\(id)", field: "memberUids", values: [.string(uid)])])
        d.set("", forKey: "leagueId"); d.set("", forKey: "leagueWeek")
        return true
    }

    /// Once, after this update, for someone who hasn't joined: an earlier player (already in a league, which on
    /// iPhone only happened by opening Leagues) keeps their place and is asked; anyone else is opted out
    /// (users/{uid}.leagueOptIn = false; owner decision D4, firestore.rules LEAGUE_OPT_IN).
    static func clearAutoJoinIfNeeded() async {
        let d = UserDefaults.standard
        guard !d.bool(forKey: cleanedKey), !on, AccountStore.shared.uid != nil else { return }
        if !(d.string(forKey: "leagueId") ?? "").isEmpty {
            d.set(true, forKey: askKey)
            d.set(true, forKey: cleanedKey)
            return
        }
        if await optOut() { d.set(true, forKey: cleanedKey) }   // otherwise tried again next launch
    }
}

@MainActor
final class LeagueModel: ObservableObject {
    @AppStorage("leagueTier") var tier = LeagueTiers.start
    @AppStorage("leagueId") var leagueId = ""
    @AppStorage("leagueWeek") var week = ""
    @Published var standings: [LeagueStanding] = []
    @Published var loading = true
    @Published var result = ""
    var uid: String? { AccountStore.shared.uid }

    func load(name: String) async {
        // Nothing is sent, and no league is joined, until the person opts in (an earlier player keeps theirs meanwhile).
        guard LeagueOptIn.inLeague, let uid else { loading = false; return }
        await TrustReporter.reportIfDue()
        let now = LeagueTiers.weekStart()
        if !week.isEmpty, week != now, !leagueId.isEmpty {
            let rows = (try? await Firestore.query("members", parent: "leagues/\(leagueId)", limit: 30)) ?? []
            let ranked = rows.sorted { $0["steps"].int + $0["workouts"].int * 1500 > $1["steps"].int + $1["workouts"].int * 1500 }
            if let r = ranked.firstIndex(where: { $0.id == uid }) {
                if r < LeagueTiers.promote && tier > 1 { tier -= 1; result = tr("Promoted to \(tr(LeagueTiers.name(tier)))! Keep it up.") }
                else if ranked.count > LeagueTiers.demote && r >= ranked.count - LeagueTiers.demote && tier < 6 {
                    tier += 1; result = tr("Moved to \(tr(LeagueTiers.name(tier))) this week. Every step still counts.")
                }
            }
        }
        if week != now || leagueId.isEmpty { leagueId = await findOrCreate(uid: uid, week: now); week = now }
        await sync(name: name)
        await refresh()
    }

    private func findOrCreate(uid: String, week: String) async -> String {
        let docs = (try? await Firestore.query("leagues", filters: [.init(field: "tier", op: "EQUAL", value: .int(Int64(tier))),
                                                                     .init(field: "weekStart", op: "EQUAL", value: .string(week))],
                                               orderBy: "createdAt", limit: 15)) ?? []
        for d in docs {
            let m = d["memberUids"].array.map(\.string)
            if m.contains(uid) { return d.id }
            if m.count < LeagueTiers.capacity,
               (try? await Firestore.commit([.update("leagues/\(d.id)", [:], unions: ["memberUids": [.string(uid)]])])) != nil { return d.id }
        }
        let id = Firestore.newId()
        do {
            try await Firestore.commit([.set("leagues/\(id)", ["tier": .int(Int64(tier)), "weekStart": .string(week),
                                                               "memberUids": .array([.string(uid)]), "createdAt": .int(Firestore.nowMs)], mustNotExist: true)])
            return id
        } catch { return "" }
    }

    /// This week's steps (Apple Health plus walks logged by hand) and days at half the goal or more, never more than
    /// the rules take from this phone (StepTrust: the server's allowance for this account, 35,000 a day while it
    /// vouches for it; otherwise the open allowance), signed when the server gave this phone a key. Shown as the
    /// nickname unless the person chose to show their name.
    func sync(name: String) async {
        guard LeagueOptIn.inLeague, let uid, !leagueId.isEmpty else { return }
        let s = StepsModel.shared
        let days = s.stepsByDay.filter { $0.key >= week }
        let steps = days.values.reduce(0, +)
        let goal = max(1, UserDefaults.standard.integer(forKey: "stepGoal") == 0 ? 8000 : UserDefaults.standard.integer(forKey: "stepGoal"))
        let active = min(7, days.values.filter { $0 >= goal / 2 }.count)
        let shown = LeagueOptIn.shownName(name)
        let id = leagueId, wk = week, now = TrustState.nowMs
        try? await StepWrites.send { allowance, sign in
            let capped = StepTrust.clip(steps, allowance: allowance, startYmd: wk, maxDays: StepTrust.weekDays, nowMs: now)
            var row: [String: FSValue] = ["displayName": .string(shown), "steps": .int(Int64(capped)), "workouts": .int(Int64(active)),
                                          "joinedAt": .int(Firestore.nowMs)]
            if let sign { row["sig"] = .string(sign(StepTrust.leaguePayload(leagueId: id, steps: capped, workouts: active))) }
            return [.set("leagues/\(id)/members/\(uid)", row)]
        }
    }

    func refresh() async {
        guard !leagueId.isEmpty else { loading = false; return }
        let rows = (try? await Firestore.query("members", parent: "leagues/\(leagueId)", limit: 30)) ?? []
        standings = rows.map { LeagueStanding(id: $0.id, name: $0["displayName"].string, steps: Int($0["steps"].int), active: Int($0["workouts"].int)) }
            .sorted { $0.score > $1.score }
        loading = false
    }
}

struct LeaguesView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var m = LeagueModel()
    @ObservedObject private var blocks = BlockList.shared
    @State private var note = ""
    @AppStorage(LeagueOptIn.key) private var optedIn = false
    @AppStorage(LeagueOptIn.showNameKey) private var showName = false
    @AppStorage(LeagueOptIn.askKey) private var asking = false
    @State private var confirmLeave = false

    /// Others' names show only when they pass the content filter and the person isn't blocked. Automatic nicknames
    /// ("Walker 4821") are shown in the reader's language.
    private func shown(_ s: LeagueStanding) -> String {
        if s.name.isEmpty || blocks.isBlocked(s.id) || !ContentFilter.isClean(s.name) { return tr("A walker") }
        return LeagueNames.isNickname(s.name) ? tr("Walker {0}").replacingOccurrences(of: "{0}", with: String(s.name.suffix(4))) : s.name
    }

    private var myNickname: String {
        tr("Walker {0}").replacingOccurrences(of: "{0}", with: String(LeagueOptIn.nickname.suffix(4)))
    }

    /// Before joining: what a league shares, and with whom. Nothing is sent until "Join leagues".
    private var optInCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            T("Leagues are off until you join").font(.hs(16, .bold)).foregroundStyle(HS.text)
            T("When you join, your steps and active days for the week are shown to up to 20 other walkers at your level. Nothing else about you is shared.")
                .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
            D(tr("You show as {0}, a nickname, unless you choose to show your name.").replacingOccurrences(of: "{0}", with: myNickname))
                .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
            Toggle(isOn: $showName) { T("Show my name instead").font(.hs(14)).foregroundStyle(HS.text) }.tint(HS.goldButton)
            GoldButton(title: "Join leagues") {
                optedIn = true
                Task { m.loading = true; await LeagueOptIn.join(); await m.load(name: store.name) }
            }
            T("You can leave at any time. Leaving removes your name and steps from the league.").font(.hs(11)).foregroundStyle(HS.textMuted)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
    }

    /// "Keep competing in leagues?" for someone who was already playing: their place and level stay meanwhile.
    private var keepCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            T("Keep competing in leagues?").font(.hs(16, .bold)).foregroundStyle(HS.text)
            D(tr("Leagues now ask first. Your place and level are kept, and until you choose, others see you only as {0}. If you keep competing, your weekly steps and active days keep showing to the members of your league. If you leave, your name and steps are removed.")
                .replacingOccurrences(of: "{0}", with: myNickname))
                .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
            GoldButton(title: "Keep competing") {
                optedIn = true; asking = false
                Task { await LeagueOptIn.join(); await m.load(name: store.name) }
            }
            Button { confirmLeave = true } label: {
                T("Leave leagues").font(.hs(14)).foregroundStyle(HS.textMuted).frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            .buttonStyle(.plain)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
    }

    var body: some View { TeenGuard(screen: "LeaguesView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    T("🏆 WEEKLY LEAGUE").font(.hs(12, .bold)).foregroundStyle(HS.goldText)
                    D("\(LeagueTiers.emoji[m.tier] ?? "🌱") " + tr(LeagueTiers.name(m.tier))).font(.hs(26)).foregroundStyle(HS.text)
                    T("Up to 20 walkers at your level, Monday to Sunday. Steps count, plus 1,500 for each day you reach half your step goal. The top 3 move up and the bottom 3 move down.")
                        .font(.hs(13)).foregroundStyle(HS.textSecondary)
                    if FitnessFaith.faithFull {   // Faith in Fitness: the league's verse only at Full
                        T("\"The righteous shall flourish like the palm tree: he shall grow like a cedar in Lebanon.\" Psalm 92:12")
                            .font(.hs(11)).foregroundStyle(HS.textMuted)
                    }
                    if !m.result.isEmpty { D(m.result).font(.hs(14, .semibold)).foregroundStyle(HS.gold) }
                    HStack(spacing: 4) {
                        ForEach((1...6).reversed(), id: \.self) { t in
                            D(LeagueTiers.emoji[t] ?? "").font(.scaled(t == m.tier ? 26 : 16)).opacity(t == m.tier ? 1 : 0.45).frame(maxWidth: .infinity)
                        }
                    }
                    if asking && !optedIn { keepCard }
                    if !optedIn && !asking { optInCard }
                    else if m.loading { ProgressView().frame(maxWidth: .infinity) }
                    else if AccountStore.shared.uid == nil { T("Leagues open in a moment.").task { _ = await AccountStore.shared.ensureUid() }.font(.hs(13)).foregroundStyle(HS.textMuted) }
                    else if m.standings.isEmpty {
                        T("Finding your league…\nCome back in a moment.").font(.hs(14)).foregroundStyle(HS.textMuted)
                            .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(32)
                    }
                    ForEach(Array(m.standings.enumerated()), id: \.element.id) { i, s in
                        let me = s.id == m.uid
                        let zone: UInt32 = i < LeagueTiers.promote ? 0x10B981 : (m.standings.count > LeagueTiers.demote && i >= m.standings.count - LeagueTiers.demote ? 0xF43F5E : 0xA8A29E)
                        HStack {
                            D("\(i + 1)").font(.hs(14, .bold)).foregroundStyle(HS.readable(zone)).frame(width: 26)
                            D(me ? tr("You") : shown(s)).font(.hs(14, me ? .bold : .regular)).foregroundStyle(HS.text)
                            Spacer()
                            VStack(alignment: .trailing) {
                                D(s.steps.formatted() + " " + tr("steps")).font(.hs(13)).foregroundStyle(HS.textSecondary)
                                D(tr("\(s.active) active days")).font(.hs(10)).foregroundStyle(HS.textMuted)
                            }
                        }
                        .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(me ? HS.goldEdge.opacity(0.15) : HS.text.opacity(0.04)))
                        // Long-press a walker to report their name or block them (their name is hidden on this phone).
                        .contextMenu {
                            if !me {
                                ReportBlockButtons(kind: "displayName", refPath: "leagues/\(m.leagueId)/members/\(s.id)", authorUid: s.id,
                                                   authorName: shown(s), excerpt: s.name, onReported: { note = $0 })
                            }
                        }
                    }
                    if !note.isEmpty { D(note).font(.hs(12)).foregroundStyle(HS.gold) }
                    T("Top \(LeagueTiers.promote) move up, bottom \(LeagueTiers.demote) move down when the week resets Monday.").font(.hs(12)).foregroundStyle(HS.textMuted)
                    D(tr("Steps come from Apple Health. Each day counts up to {0} steps here.")
                        .replacingOccurrences(of: "{0}", with: TrustState.allowance(best: true).formatted()))
                        .font(.hs(11)).foregroundStyle(HS.textMuted)
                    if optedIn {
                        D(showName ? tr("Others see your name.") : tr("Others see you as {0}.").replacingOccurrences(of: "{0}", with: myNickname))
                            .font(.hs(12)).foregroundStyle(HS.textMuted)
                        Toggle(isOn: Binding(get: { showName }, set: { v in showName = v; Task { await m.sync(name: store.name); await m.refresh() } })) {
                            T("Show my name instead").font(.hs(13)).foregroundStyle(HS.text)
                        }
                        .tint(HS.goldButton)
                        Button { confirmLeave = true } label: { T("Leave leagues").font(.hs(13)).foregroundStyle(HS.textMuted) }
                            .buttonStyle(.plain)
                    }
                }.padding(20)
            }.refreshable { if optedIn || asking { await m.sync(name: store.name); await m.refresh() } }
        }
        .task { await LeagueOptIn.clearAutoJoinIfNeeded(); await m.load(name: store.name) }
        .confirmationDialog(tr("Leave leagues?"), isPresented: $confirmLeave, titleVisibility: .visible) {
            Button(tr("Leave"), role: .destructive) { asking = false; Task { await LeagueOptIn.leave(); m.standings = []; m.loading = false } }
            Button(tr("Cancel"), role: .cancel) {}
        } message: { T("Your name and steps are removed from this week's league, and nothing more is sent until you join again.") }
    }
}
