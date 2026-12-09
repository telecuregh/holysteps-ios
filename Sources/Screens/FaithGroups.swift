import SwiftUI
import HealthKit

/// Android's Groups (FaithLeaguesScreen.kt): a family, small group or church of up to 100, joined by code. The week is
/// counted together: days prayed, acts of service, devotionals and verses. Each member's own numbers stay private
/// unless they choose to show them. The creator can set a walking goal the group does together. Same Firestore
/// documents and rules as Android.
enum GroupKind: String, CaseIterable { case FAMILY, SMALL_GROUP, CHURCH
    var label: String { switch self { case .FAMILY: "Family"; case .SMALL_GROUP: "Small Group"; case .CHURCH: "Church" } }
    var emoji: String { switch self { case .FAMILY: "👪"; case .SMALL_GROUP: "🤝"; case .CHURCH: "⛪" } }
}

enum HealthSteps {
    /// Steps from Apple Health since the start of a day (dayKey), plus walks logged by hand.
    static func since(_ key: String) async -> Int {
        guard let from = AppStore.date(fromKey: key) else { return 0 }
        var total = 0
        if HKHealthStore.isHealthDataAvailable(), let t = HKQuantityType.quantityType(forIdentifier: .stepCount) {
            let store = HKHealthStore()
            total = await withCheckedContinuation { (c: CheckedContinuation<Int, Never>) in
                store.execute(HKStatisticsQuery(quantityType: t, quantitySamplePredicate: HKQuery.predicateForSamples(withStart: from, end: Date()),
                                                options: .cumulativeSum) { _, s, _ in c.resume(returning: Int(s?.sumQuantity()?.doubleValue(for: .count()) ?? 0)) })
            }
        }
        let manual = (UserDefaults.standard.dictionary(forKey: "manualSteps") as? [String: Int] ?? [:]).filter { $0.key >= key }.values.reduce(0, +)
        return total + manual
    }
}

struct GroupStat: Identifiable { let id, name: String; let service, prayer, devotional, verse: Int; let shared: Bool
    var score: Int { service * 3 + prayer + devotional + verse } }

@MainActor
final class FaithGroupsModel: ObservableObject {
    @Published var groups: [FSDoc] = []
    @Published var stats: [GroupStat] = []
    @Published var mission: [(name: String, steps: Int, shared: Bool, me: Bool)] = []
    @Published var loading = true
    @Published var message = ""
    @AppStorage("groupsShareMine") var shareMine = false
    /// The separate yes to sending this person's numbers to their groups at all (ShareConsent). nil: not asked yet.
    @AppStorage(ShareConsent.groupsKey) var shareConsent: Bool?
    var uid: String? { AccountStore.shared.uid }
    var mayShare: Bool { ShareConsent.groupsAllowed(stored: shareConsent) }

    func load() async {
        guard let uid else { loading = false; return }
        if let found = try? await Firestore.query("faithLeagues", filters: [.init(field: "memberUids", op: "ARRAY_CONTAINS", value: .string(uid))], limit: 50) {
            groups = found
            // In a group: its mission steps and prayer counts are shared with it (StepSharing, FIXPLAN S15).
            GroupMembership.set(!found.isEmpty)
        } else { groups = [] }
        loading = false
    }

    func create(name: String, kind: GroupKind) async {
        guard let uid = await AccountStore.shared.ensureUid() else { message = AccountStore.shared.notConnectedMessage; return }
        let n = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60)); guard !n.isEmpty else { return }
        if let why = ContentFilter.problem(n) { message = why; return }
        let id = Firestore.newId(), code = InviteCode.make("FAITH")
        do {
            try await Firestore.commit([.set("faithLeagues/\(id)", [
                "name": .string(n), "type": .string(kind.rawValue), "memberUids": .array([.string(uid)]), "inviteCode": .string(code),
                "createdBy": .string(uid), "weekStart": .string(LeagueTiers.weekStart()), "mvpUid": .string(""), "createdAt": .int(Firestore.nowMs),
                "missionName": .string(""), "missionKm": .int(0), "missionWhy": .string(""), "missionStart": .string("")], mustNotExist: true)])
            try await InviteCode.register(code, type: "faithLeague", target: id, uid: uid)
        } catch FSError.denied { message = tr("Starting a group needs a plan."); return }
        catch { message = error.togetherText(tr("Couldn't create the group. Check your connection and try again.")); return }
        await load()
    }

    func join(_ code: String) async {
        guard let uid = await AccountStore.shared.ensureUid() else { message = AccountStore.shared.notConnectedMessage; return }
        guard let inv = await InviteCode.resolve(code), inv.type == "faithLeague" else { message = tr("That code wasn't found. Check it and try again."); return }
        do { try await Firestore.commit([.update("faithLeagues/\(inv.target)", ["joinCode": .string(InviteCode.clean(code))], unions: ["memberUids": [.string(uid)]])]) }
        catch FSError.denied { message = tr("Joining a group needs a plan."); return }
        catch { message = error.togetherText(tr("Couldn't join. Check your connection and try again."), denied: TogetherText.codeRefused); return }
        await load()
    }

    /// "Stop sending my numbers": the separate yes is withdrawn and this person's rows are taken out of every group.
    func stopSharing() async {
        shareConsent = false
        guard let uid else { return }
        for g in groups {
            try? await Firestore.commit([.delete("faithLeagues/\(g.id)/weeklyStats/\(uid)")])
            try? await Firestore.commit([.delete("faithLeagues/\(g.id)/missionSteps/\(uid)")])
        }
        objectWillChange.send()
    }

    func leave(_ g: FSDoc) async {
        guard let uid else { return }
        try? await Firestore.commit([.delete("faithLeagues/\(g.id)/weeklyStats/\(uid)")])
        try? await Firestore.commit([.delete("faithLeagues/\(g.id)/missionSteps/\(uid)")])
        do { try await Firestore.commit([.update("faithLeagues/\(g.id)", ["memberUids": .array(g["memberUids"].array.filter { $0.string != uid })])]) }
        catch { message = error.togetherText(tr("Couldn't leave. Check your connection and try again."), denied: tr("Couldn't leave this group.")) }
        await load()
    }

    /// This week's own counts, from what was done on this phone since Monday. Only counts are sent, never content.
    /// Mirrors Android's syncFaithLeagueProgress for devotional and verse, which aren't the simple ActivityLog
    /// day-counts this used to compute (see the comments below).
    static func myWeek() -> (prayer: Int, devotional: Int, verse: Int, service: Int) {
        let w = LeagueTiers.weekStart(), log = ActivityLog.shared.days.filter { $0.key >= w }
        let prayed = Set((UserDefaults.standard.dictionary(forKey: "prayerLog") as? [String: [Bool]] ?? [:]).filter { $0.key >= w && $0.value.contains(true) }.keys)
            .union(log.filter { $0.value.contains("prayerAudio") }.keys).count
        // Android hardcodes this to 0 too, with its own comment: there's no accurate way to measure a devotional
        // completion across the week, so this is an honest 0 rather than a guess from an unrelated ActivityLog key.
        let dev = 0
        // Android's "verseCount" is actually the week's summed Bible-quiz score (0–3 correct per day, from
        // BibleQuiz.weekCorrect), not a count of verse-read/quiz-played days — a confusing field name, but this
        // is what the group leaderboard on both apps is built from.
        let verse = QuizLog.shared.log.filter { $0.key >= w }.values.reduce(0, +)
        let service = UserDefaults.standard.string(forKey: "serviceWeek") == w ? UserDefaults.standard.integer(forKey: "serviceActs") : 0
        return (min(prayed, 7), dev, min(verse, 300), min(service, 300))
    }
    static func logService() {
        let w = LeagueTiers.weekStart()
        let n = UserDefaults.standard.string(forKey: "serviceWeek") == w ? UserDefaults.standard.integer(forKey: "serviceActs") : 0
        guard !servedToday else { return }   // one act of service a day
        UserDefaults.standard.set(w, forKey: "serviceWeek"); UserDefaults.standard.set(n + 1, forKey: "serviceActs")
        UserDefaults.standard.set(AppStore.dayKey(), forKey: "serviceLastDay")
    }
    /// Whether today's act of service is already logged (one a day; it can be taken back today).
    static var servedToday: Bool { UserDefaults.standard.string(forKey: "serviceLastDay") == AppStore.dayKey() }
    /// Takes back today's act of service. The group's copy follows on the next open (it is written from these numbers).
    static func undoService() {
        guard servedToday else { return }
        let w = LeagueTiers.weekStart()
        let n = UserDefaults.standard.string(forKey: "serviceWeek") == w ? UserDefaults.standard.integer(forKey: "serviceActs") : 0
        UserDefaults.standard.set(w, forKey: "serviceWeek"); UserDefaults.standard.set(max(0, n - 1), forKey: "serviceActs")
        UserDefaults.standard.removeObject(forKey: "serviceLastDay")
    }

    func open(_ g: FSDoc, name rawName: String) async {
        guard let uid else { return }
        // Names that wouldn't pass the content filter aren't shown to the group.
        let name = ContentFilter.isClean(rawName) ? rawName : ""
        let now = LeagueTiers.weekStart()
        let rows = (try? await Firestore.query("weeklyStats", parent: "faithLeagues/\(g.id)", limit: 120)) ?? []
        if g["weekStart"].string != now {
            let mvp = rows.max { ($0["serviceActs"].int * 3 + $0["prayerCount"].int) < ($1["serviceActs"].int * 3 + $1["prayerCount"].int) }?.id ?? ""
            try? await Firestore.commit([.update("faithLeagues/\(g.id)", ["weekStart": .string(now), "mvpUid": .string(mvp)])])
        }
        let w = Self.myWeek()
        // Nothing of this person's goes to the group without their separate yes (ShareConsent): the group's numbers
        // are only read.
        if mayShare {
        try? await Firestore.commit([.set("faithLeagues/\(g.id)/weeklyStats/\(uid)", [
            "displayName": .string(String(name.prefix(100))), "serviceActs": .int(Int64(w.service)), "prayerCount": .int(Int64(w.prayer)),
            "devotionalCount": .int(Int64(w.devotional)), "verseCount": .int(Int64(w.verse)), "shared": .bool(shareMine)])])
        }
        let fresh = (try? await Firestore.query("weeklyStats", parent: "faithLeagues/\(g.id)", limit: 120)) ?? []
        stats = fresh.map { GroupStat(id: $0.id, name: $0["displayName"].string, service: Int($0["serviceActs"].int), prayer: Int($0["prayerCount"].int),
                                      devotional: Int($0["devotionalCount"].int), verse: Int($0["verseCount"].int), shared: $0["shared"].bool) }
        let start = g["missionStart"].string
        if !start.isEmpty && mayShare {
            let steps = await HealthSteps.since(start)
            await TrustReporter.reportIfDue()
            // Never more than the rules take from this phone (StepTrust), signed when the server gave it a key.
            let gid = g.id, shown = String(name.prefix(100)), share = shareMine, now = TrustState.nowMs
            try? await StepWrites.send { allowance, sign in
                let capped = StepTrust.clip(steps, allowance: allowance, startYmd: start, maxDays: StepTrust.missionDays, nowMs: now)
                var row: [String: FSValue] = ["displayName": .string(shown), "steps": .int(Int64(capped)), "start": .string(start), "shared": .bool(share)]
                if let sign { row["sig"] = .string(sign(StepTrust.missionPayload(groupId: gid, start: start, steps: capped))) }
                return [.set("faithLeagues/\(gid)/missionSteps/\(uid)", row)]
            }
            let ms = (try? await Firestore.query("missionSteps", parent: "faithLeagues/\(g.id)", limit: 120)) ?? []
            mission = ms.filter { $0["start"].string == start }.map { ($0["displayName"].string, Int($0["steps"].int), $0["shared"].bool, $0.id == uid) }
        } else if !start.isEmpty {
            let ms = (try? await Firestore.query("missionSteps", parent: "faithLeagues/\(g.id)", limit: 120)) ?? []
            mission = ms.filter { $0["start"].string == start }.map { ($0["displayName"].string, Int($0["steps"].int), $0["shared"].bool, $0.id == uid) }
        } else { mission = [] }
    }

    func setMission(_ g: FSDoc, name: String, km: Int, why: String) async {
        let n = String(name.prefix(60)), w = String(why.prefix(200))
        if let problem = ContentFilter.problem(n) ?? ContentFilter.problem(w) { message = problem; return }
        let fields: [String: FSValue] = n.isEmpty ? ["missionName": .string(""), "missionKm": .int(0), "missionWhy": .string(""), "missionStart": .string("")]
            : ["missionName": .string(n), "missionKm": .int(Int64(max(1, min(km, 100_000)))), "missionWhy": .string(w), "missionStart": .string(AppStore.dayKey())]
        do { try await Firestore.commit([.update("faithLeagues/\(g.id)", fields)]) } catch { message = tr("Couldn't save the goal.") }
        await load()
    }
}

struct FaithGroupsView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var m = FaithGroupsModel()
    @State private var joining = false
    @State private var creating = false
    /// Filled in when this screen was opened from an invite link (JoinInviteView).
    @State private var code = InviteInbox.take("FAITH")
    @State private var name = ""
    @State private var kind = GroupKind.SMALL_GROUP

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    T("👥 GROUPS").font(.hs(12, .bold)).foregroundStyle(HS.goldText)
                    T("Grow together").font(.hs(24)).foregroundStyle(HS.text)
                    T("Your family, small group or church, together each week: days of prayer, acts of service, devotionals and verses. Your own numbers stay private unless you choose to show them.")
                        .font(.hs(13)).foregroundStyle(HS.textSecondary)
                    if m.loading { ProgressView().frame(maxWidth: .infinity) }
                    else if m.groups.isEmpty { T("No groups yet").font(.hs(15, .semibold)).foregroundStyle(HS.textMuted) }
                    ForEach(m.groups) { g in
                        NavigationLink { GroupDetailView(m: m, group: g).environmentObject(store) } label: {
                            GlassCard {
                                HStack {
                                    D(GroupKind(rawValue: g["type"].string)?.emoji ?? "👥").font(.scaled(26))
                                    VStack(alignment: .leading) {
                                        D(g["name"].string).font(.hs(15, .bold)).foregroundStyle(HS.text)
                                        D(tr("\(g["memberUids"].array.count) members")).font(.hs(12)).foregroundStyle(HS.textMuted)
                                    }
                                    Spacer(); T("Open ›").font(.hs(12)).foregroundStyle(HS.textMuted)
                                }
                            }
                        }.buttonStyle(.plain)
                    }
                    HStack {
                        Button(tr("Join with code")) { joining = true }.buttonStyle(.bordered)
                        ScanQRButton(label: "Scan") { c in Task { await m.join(c) } }
                        GoldButton(title: "Create a group") { creating = true }
                    }
                    if !m.message.isEmpty { D(m.message).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                }.padding(20)
            }.refreshable { await m.load() }
        }
        .task { await m.load() }
        .alert(tr("Join a group"), isPresented: $joining) {
            TextField("FAITH-…", text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled()
            Button(tr("Join")) { let c = code; code = ""; Task { await m.join(c) } }
            Button(tr("Cancel"), role: .cancel) { code = "" }
        }
        .sheet(isPresented: $creating) {
            NavigationStack {
                Form {
                    TextField(tr("Like: Morning Walkers"), text: $name)
                    Picker(tr("Kind"), selection: $kind) { ForEach(GroupKind.allCases, id: \.self) { k in Text("\(k.emoji) \(tr(k.label))").tag(k) } }
                }
                .navigationTitle(tr("Create a group"))
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button(tr("Create")) { let n = name; name = ""; creating = false; Task { await m.create(name: n, kind: kind) } } }
                    ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel")) { creating = false } }
                }
            }.presentationDetents([.medium])
        }
    }
}

private struct GroupDetailView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject var m: FaithGroupsModel
    let group: FSDoc
    @Environment(\.dismiss) private var dismiss
    @State private var leaving = false
    @State private var goal = false
    @State private var gName = ""
    @State private var gKm = "50"
    @State private var gWhy = ""
    /// Redraws when the separate yes changes (the model's own copy doesn't announce it).
    @AppStorage(ShareConsent.groupsKey) private var consentFlag: Bool?

    private var isOwner: Bool { group["createdBy"].string == m.uid }

    /// The separate yes before anything of this person's goes to their groups (ShareConsent; the consent screen
    /// promises it). Until then the group's numbers are only read.
    private var consentCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            T("Share your numbers with your groups?").font(.hs(15, .bold)).foregroundStyle(HS.text)
            T("If you say yes, members of your groups can see your name, your days of prayer, acts of service, devotionals and quiz score each week, and your steps toward a group walking goal. They come from your health and activity on this phone.")
                .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
            T(m.shareConsent == false ? "You said not now. Nothing of yours is sent to your groups." : "Nothing of yours is sent until you say yes. You can change this here at any time.")
                .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
            GoldButton(title: "Yes, share with my groups") { m.shareConsent = true; Task { await m.open(group, name: store.name) } }
            if m.shareConsent == nil {
                Button { m.shareConsent = false; m.objectWillChange.send() } label: {
                    T("Not now").font(.hs(14)).foregroundStyle(HS.textMuted).frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
    }

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    D(group["name"].string).font(.hs(24)).foregroundStyle(HS.text)
                    if !m.mayShare { consentCard }
                    HStack {
                        D(group["inviteCode"].string).font(.system(.callout, design: .monospaced)).foregroundStyle(HS.text).textSelection(.enabled)
                        ShareLink(item: group["inviteCode"].string, message: Text(tr("Join my HolySteps group. Open Faith, then Groups, tap \"Join with code\" and enter it.") + "\n" + ShareLinks.text(.invite))) { Image(systemName: "square.and.arrow.up") }
                        ShowQRButton(code: group["inviteCode"].string, label: "QR")
                    }
                    GlassCard {
                        VStack(alignment: .leading, spacing: 8) {
                            T("🙏 Together this week").font(.hs(15, .bold)).foregroundStyle(HS.text)
                            HStack {
                                stat(m.stats.reduce(0) { $0 + $1.prayer }, "days of prayer")
                                stat(m.stats.reduce(0) { $0 + $1.service }, "acts of service")
                                stat(group["memberUids"].array.count, "members")
                            }
                            T("Pray, read, or log an act of service and it adds to the group's week.").font(.hs(11)).foregroundStyle(HS.textMuted)
                            if FaithGroupsModel.servedToday {
                                // The group's numbers are rewritten from this phone's, so taking it back here fixes them there too.
                                Button(tr("Undo today's act of service")) { FaithGroupsModel.undoService(); Task { await m.open(group, name: store.name) } }.buttonStyle(.bordered)
                            } else {
                                Button(tr("+ I did an act of service")) { FaithGroupsModel.logService(); Task { await m.open(group, name: store.name) } }.buttonStyle(.bordered)
                            }
                        }
                    }
                    if m.mayShare {
                        Toggle(tr("Show my numbers to my groups"), isOn: Binding(get: { m.shareMine }, set: { m.shareMine = $0; Task { await m.open(group, name: store.name) } }))
                            .font(.hs(13))
                        Button { Task { await m.stopSharing(); await m.open(group, name: store.name) } } label: {
                            T("Stop sending my numbers to my groups").font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                        .buttonStyle(.plain)
                    }
                    let mvp = group["mvpUid"].string
                    ForEach(m.stats.sorted { $0.score > $1.score }) { s in
                        HStack {
                            D(s.id == m.uid ? tr("You") : s.name).font(.hs(14, s.id == m.uid ? .bold : .regular)).foregroundStyle(HS.text)
                            if s.id == mvp { D("⭐") }
                            Spacer()
                            if s.id == m.uid { D(tr("\(s.prayer) days prayed · \(s.service) acts of service")).font(.hs(11)).foregroundStyle(HS.textMuted) }
                            else if s.shared { D(tr("\(s.prayer) days prayed · \(s.service) acts of service")).font(.hs(11)).foregroundStyle(HS.textMuted) }
                            else if s.score > 0 { T("✓ active this week").font(.hs(11)).foregroundStyle(HS.gold) }
                        }.padding(10).background(RoundedRectangle(cornerRadius: 10).fill(HS.text.opacity(0.04)))
                    }
                    let mName = group["missionName"].string
                    if !mName.isEmpty {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 6) {
                                T("🚶 Walking now").font(.hs(12, .bold)).foregroundStyle(HS.gold)
                                D(mName).font(.hs(16, .bold)).foregroundStyle(HS.text)
                                if !group["missionWhy"].string.isEmpty { D(group["missionWhy"].string).font(.hs(12)).foregroundStyle(HS.textSecondary) }
                                let km = Double(m.mission.reduce(0) { $0 + $1.steps }) * BibleWalk.strideKm, goalKm = Double(max(1, group["missionKm"].int))
                                ProgressView(value: min(1, km / goalKm)).tint(HS.goldButton)
                                D(tr("\(String(format: "%.1f", km)) of \(Int(goalKm)) km together")).font(.hs(12)).foregroundStyle(HS.textMuted)
                                AppleHealthBadge(text: "Steps from Apple Health")
                                if isOwner { Button(tr("End this walking goal")) { Task { await m.setMission(group, name: "", km: 0, why: ""); dismiss() } }.font(.hs(12)) }
                            }
                        }
                    } else if isOwner {
                        Button(tr("Set a walking goal for the group")) { goal = true }.buttonStyle(.bordered)
                    }
                    if !isOwner { Button(tr("Leave this group"), role: .destructive) { leaving = true }.font(.hs(13)) }
                }.padding(20)
            }.refreshable { await m.open(group, name: store.name) }
        }
        .task { await m.open(group, name: store.name) }
        .alert(tr("Leave this group?"), isPresented: $leaving) {
            Button(tr("Leave"), role: .destructive) { Task { await m.leave(group); dismiss() } }
            Button(tr("Stay"), role: .cancel) {}
        } message: { T("Your steps are taken out of the group's goal. You can join again with the code.") }
        .alert(tr("A walking goal"), isPresented: $goal) {
            TextField(tr("Like: Walk to Jerusalem"), text: $gName)
            TextField(tr("Kilometers"), text: $gKm).keyboardType(.numberPad)
            TextField(tr("Why (optional)"), text: $gWhy)
            Button(tr("Start")) { Task { await m.setMission(group, name: gName, km: Int(gKm) ?? 50, why: gWhy); dismiss() } }
            Button(tr("Cancel"), role: .cancel) {}
        } message: { T("Everyone's steps from today count toward it.") }
    }

    private func stat(_ n: Int, _ label: String) -> some View {
        VStack { D("\(n)").font(.hs(22, .bold)).foregroundStyle(HS.text); T(label).font(.hs(10)).foregroundStyle(HS.textMuted) }.frame(maxWidth: .infinity)
    }
}
