import SwiftUI

/// Android's weekly Leagues (LeaguesScreen.kt, AppViewModel.loadLeague/syncLeagueProgress): each week you're placed
/// with up to 20 people at your tier, ranked by steps plus 1,500 a day for active days. At the week's end the top 3
/// move up and the bottom 3 move down. Same Firestore documents and rules as Android, so both phones share leagues.
enum LeagueTiers {
    static let names = [1: "Cedar of Lebanon", 2: "Olive Tree", 3: "Fig Tree", 4: "Lily of the Field", 5: "Mustard Seed", 6: "Good Soil"]
    static let emoji = [1: "🌲", 2: "🫒", 3: "🍃", 4: "🌸", 5: "🌱", 6: "🌾"]
    static let start = 5, capacity = 20, promote = 3, demote = 3
    static func name(_ t: Int) -> String { names[min(max(t, 1), 6)] ?? "Mustard Seed" }
    /// This week's Monday, as this phone's calendar sees it.
    static func weekStart(_ d: Date = Date()) -> String {
        var c = Calendar(identifier: .gregorian); c.firstWeekday = 2
        return AppStore.dayKey(c.dateInterval(of: .weekOfYear, for: d)?.start ?? d)
    }
}

struct LeagueStanding: Identifiable { let id, name: String; let steps, active: Int; var score: Int { steps + active * 1500 } }

@MainActor
final class LeagueModel: ObservableObject {
    @AppStorage("leagueTier") var tier = LeagueTiers.start
    @AppStorage("leagueId") var leagueId = ""
    @AppStorage("leagueWeek") var week = ""
    @Published var standings: [LeagueStanding] = []
    @Published var loading = true
    @Published var result = ""
    @Published private(set) var sharing = UserDefaults.standard.bool(forKey: "leagueShareHealthSteps")
    var uid: String? { AccountStore.shared.uid }

    func load(name: String) async {
        guard let uid else { loading = false; return }
        guard sharing else { await withdraw(); loading = false; return }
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

    /// League participation is an explicit Health-data sharing choice, separate from Apple Health authorization.
    /// Withdrawing deletes the member row and removes this account from the league's membership list.
    func setSharing(_ enabled: Bool, name: String) async {
        sharing = enabled
        UserDefaults.standard.set(enabled, forKey: "leagueShareHealthSteps")
        if enabled {
            loading = true
            await load(name: name)
        } else {
            await withdraw()
            standings = []
            result = ""
            loading = false
        }
    }

    private func withdraw() async {
        guard let uid, !leagueId.isEmpty else { standings = []; return }
        let id = leagueId
        try? await Firestore.commit([.delete("leagues/\(id)/members/\(uid)")])
        if let league = try? await Firestore.get("leagues/\(id)") {
            let members = league["memberUids"].array.filter { $0.string != uid }
            try? await Firestore.commit([.update("leagues/\(id)", ["memberUids": .array(members)])])
        }
        leagueId = ""
        week = ""
        standings = []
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

    /// This week's steps (Apple Health plus walks logged by hand) and days at half the goal or more, never more than the
    /// rules take for an unsigned phone (15,000 a day for the days gone by).
    func sync(name: String) async {
        guard sharing, let uid, !leagueId.isEmpty else { return }
        let s = StepsModel.shared
        let days = s.stepsByDay.filter { $0.key >= week }
        let steps = days.values.reduce(0, +)
        let goal = max(1, UserDefaults.standard.integer(forKey: "stepGoal") == 0 ? 8000 : UserDefaults.standard.integer(forKey: "stepGoal"))
        let active = min(7, days.values.filter { $0 >= goal / 2 }.count)
        let since = AppStore.date(fromKey: week).map { CycleLogic.days($0, Date()) } ?? 0
        let capped = min(steps, 15_000 * min(since + 2, 8))
        try? await Firestore.commit([.set("leagues/\(leagueId)/members/\(uid)", [
            "displayName": .string(ContentFilter.isClean(name) ? String(name.prefix(100)) : ""), "steps": .int(Int64(capped)), "workouts": .int(Int64(active)), "joinedAt": .int(Firestore.nowMs)])])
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

    /// Others' names show only when they pass the content filter and the person isn't blocked.
    private func shown(_ s: LeagueStanding) -> String {
        s.name.isEmpty || blocks.isBlocked(s.id) || !ContentFilter.isClean(s.name) ? tr("A walker") : s.name
    }

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    T("🏆 WEEKLY LEAGUE").font(.hs(12, .bold)).foregroundStyle(HS.goldText)
                    D("\(LeagueTiers.emoji[m.tier] ?? "🌱") " + tr(LeagueTiers.name(m.tier))).font(.hs(26)).foregroundStyle(HS.text)
                    T("Up to 20 walkers at your level, Monday to Sunday. Steps count, plus 1,500 for each day you reach half your step goal. The top 3 move up and the bottom 3 move down.")
                        .font(.hs(13)).foregroundStyle(HS.textSecondary)
                    if ContentMode.isFaith {
                        T("\"The righteous shall flourish like the palm tree: he shall grow like a cedar in Lebanon.\" Psalm 92:12")
                            .font(.hs(11)).foregroundStyle(HS.textMuted)
                    }
                    if !m.sharing {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 8) {
                                T("Join only when you choose").font(.hs(16, .semibold)).foregroundStyle(HS.text)
                                T("If you join, HolySteps uploads your display name, weekly Apple Health and manual step total, and active-day count. They are shown to up to 19 other people in your weekly league.")
                                    .font(.hs(13)).foregroundStyle(HS.textSecondary)
                                T("This is off by default. Leaving deletes your league contribution and stops all league Health reads and uploads.")
                                    .font(.hs(12)).foregroundStyle(HS.textMuted)
                                GoldButton(title: "Join and share my weekly totals") { Task { await m.setSharing(true, name: store.name) } }
                            }
                        }
                    } else {
                    if !m.result.isEmpty { D(m.result).font(.hs(14, .semibold)).foregroundStyle(HS.gold) }
                    HStack(spacing: 4) {
                        ForEach((1...6).reversed(), id: \.self) { t in
                            D(LeagueTiers.emoji[t] ?? "").font(.scaled(t == m.tier ? 26 : 16)).opacity(t == m.tier ? 1 : 0.45).frame(maxWidth: .infinity)
                        }
                    }
                    if m.loading { ProgressView().frame(maxWidth: .infinity) }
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
                    T("Steps come from Apple Health and manual entries. Each day counts up to 15,000 steps here.").font(.hs(11)).foregroundStyle(HS.textMuted)
                    Button(role: .destructive) { Task { await m.setSharing(false, name: store.name) } } label: {
                        T("Leave league and delete my shared totals").font(.hs(12)).foregroundStyle(.red.opacity(0.85))
                    }
                    }
                }.padding(20)
            }.refreshable { if m.sharing { await m.sync(name: store.name); await m.refresh() } }
        }
        .task { await m.load(name: store.name) }
    }
}
