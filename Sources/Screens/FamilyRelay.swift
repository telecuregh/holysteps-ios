import SwiftUI

/// Family Faith Relay, live from Firestore (`familyRelays`), shared with Android. The family passes one baton a day:
/// whoever holds it prays, reads the Bible and walks a little, then passes it on, and the family streak grows.
/// Starting a relay comes with the Faith plan; joining takes any plan (firestore.rules).
struct FamilyRelay: Identifiable {
    let id: String
    var name, inviteCode, createdBy, lastBatonPassDate: String
    var memberUids, memberNames: [String]
    var currentHolderIndex, streakDays: Int
    init(_ d: FSDoc) {
        id = d.id; name = d["name"].string; inviteCode = d["inviteCode"].string; createdBy = d["createdBy"].string
        lastBatonPassDate = d["lastBatonPassDate"].string
        memberUids = d["memberUids"].array.map(\.string); memberNames = d["memberNames"].array.map(\.string)
        currentHolderIndex = Int(d["currentHolderIndex"].int); streakDays = Int(d["streakDays"].int)
    }
    var holderUid: String { memberUids.isEmpty ? "" : memberUids[((currentHolderIndex % memberUids.count) + memberUids.count) % memberUids.count] }
    func name(_ uid: String) -> String {
        guard let i = memberUids.firstIndex(of: uid), i < memberNames.count, !memberNames[i].isEmpty else { return tr("A family member") }
        return memberNames[i]
    }
    /// The streak still stands if the baton moved today or yesterday.
    var liveStreak: Int {
        let today = AppStore.dayKey()
        return lastBatonPassDate == today || lastBatonPassDate == CircleMath.shift(today, -1) ? streakDays : 0
    }
}

struct BatonPass: Identifiable { let id, name: String; let steps: Int64; let at: Int64 }

/// Family relays as sealed groups (CONTRACT 2.1, kind "family"): the family's name, members' names, the baton and
/// streak, and the baton log are sealed with the family's key, which travels only in the invite. Log entries expire
/// after 30 days. Relays from an earlier version move over the first time a member opens them here.
@MainActor
final class RelayModel: ObservableObject {
    static let shared = RelayModel()
    @Published private(set) var relays: [FamilyRelay] = []
    @Published private(set) var waiting: [FSDoc] = []
    @Published private(set) var log: [BatonPass] = []
    @Published private(set) var loading = true
    @Published var message: String?
    private var groups: [String: SGGroup] = [:]
    var uid: String? { AccountStore.shared.uid }
    static let logTTL = SGCrypto.days(30)
    static let batonTTL = SGCrypto.days(400)

    func load() async {
        let r = await SG.loadWithMoves(kind: "family", col: "familyRelays", copy: Self.legacyCopy, mine: { old, uid in
            let mine = (try? await Firestore.query("batonLog", parent: old.path, filters: [.init(field: "uid", op: "EQUAL", value: .string(uid))], limit: 300)) ?? []
            return mine.map(\.path)
        })
        waiting = r.waiting
        var out: [FamilyRelay] = []
        for g0 in r.groups.prefix(5) {
            let g = await SG.refresh(g0.gid) ?? g0
            groups[g.gid] = g
            let cards = await SG.cards(g)
            let baton = (await SG.states(g))[SG.stateId(g, ["baton"])] ?? [:]
            var f = g.doc.fields
            f["memberNames"] = .array(g.memberUids.map { .string(cards[$0]?["name"]?.string ?? "") })
            for k in ["currentHolderIndex", "streakDays", "lastBatonPassAt"] { f[k] = .int(baton[k]?.int ?? 0) }
            f["lastBatonPassDate"] = .string(baton["lastBatonPassDate"]?.string ?? "")
            out.append(FamilyRelay(FSDoc(path: g.path, fields: f)))
        }
        relays = out
        if let r = relays.first, let g = groups[r.id] {
            let cards = r.memberUids.reduce(into: [String: String]()) { $0[$1] = r.name($1) }
            log = await SG.items(g, channel: ["baton"], limit: 14).map {
                BatonPass(id: $0.id, name: cards[$0.from] ?? $0["displayName"].string, steps: $0["stepsContributed"].int, at: $0.time)
            }
        } else { log = [] }
        loading = false
    }

    private static func legacyCopy(_ old: FSDoc, _ uid: String) async -> SG.LegacyCopy {
        let uids = old["memberUids"].array.map(\.string), names = old["memberNames"].array.map(\.string)
        let mine = uids.firstIndex(of: uid).flatMap { names.indices.contains($0) ? names[$0] : nil } ?? ""
        var c = SG.LegacyCopy(meta: ["name": old["name"].string], kind: "family", prefix: "RELAY", gate: 2, card: ["name": mine])
        c.states.append((labels: ["baton"], payload: ["currentHolderIndex": old["currentHolderIndex"].int, "streakDays": old["streakDays"].int,
                                                      "lastBatonPassAt": old["lastBatonPassAt"].int, "lastBatonPassDate": old["lastBatonPassDate"].string],
                         ttl: batonTTL))
        let entries = (try? await Firestore.query("batonLog", parent: old.path, orderBy: "passedAt", limit: 30)) ?? []
        for e in entries {
            c.items.append((channel: ["baton"], payload: ["from": e["uid"].string, "displayName": e["displayName"].string,
                                                          "stepsContributed": e["stepsContributed"].int, "faithComplete": e["faithComplete"].bool,
                                                          "ot": e["passedAt"].int], ttl: logTTL))
        }
        return c
    }

    func create(name: String, me: String) async {
        if let why = ContentFilter.problem(name) ?? ContentFilter.problem(me) { message = why; return }
        do {
            let g = try await SG.create(kind: "family", prefix: "RELAY", gate: 2, meta: ["name": String((name.isEmpty ? tr("Our family") : name).prefix(100))],
                                        card: ["name": String((me.isEmpty ? tr("A family member") : me).prefix(100))])
            try? await SG.setState(g, labels: ["baton"], payload: ["currentHolderIndex": 0, "streakDays": 0, "lastBatonPassAt": 0, "lastBatonPassDate": ""],
                                   ttl: Self.batonTTL)
        } catch { message = error.wallText }
        await load()
    }

    func join(code: String, me: String) async {
        if let why = ContentFilter.problem(me) { message = why; return }
        switch await SG.join(code, card: ["name": String((me.isEmpty ? tr("A family member") : me).prefix(100))]) {
        case .joined: break
        case .full, .notFound: message = tr("That code wasn't found. Check it and try again.")
        case .inviteGone: message = tr(SG.inviteGoneText)
        case .failed(let why): message = why
        case .notSealed:
            guard let uid = await AccountStore.shared.ensureUid() else { return }
            guard let inv = await InviteCode.resolve(code), inv.type == "familyRelay" else { message = tr("That code wasn't found. Check it and try again."); return }
            do {
                try await Firestore.commit([.update("familyRelays/\(inv.target)", ["joinCode": .string(InviteCode.clean(code))],
                                                    unions: ["memberUids": [.string(uid)], "memberNames": [.string("")]])])
            } catch { message = error.wallText }
        }
        await load()
    }

    static var checklist: [(String, Bool)] {
        let today = AppStore.dayKey()
        let prayed = ((UserDefaults.hs.dictionary(forKey: "prayerLog") as? [String: [Bool]])?[today] ?? []).contains(true)
        // Same gap as the Habit Circles Gratitude/Scripture proofs had: a finished devotional (or the Bible's own
        // verse-read log) is just as much "read today's word" as readDays, or a family member who only ever does
        // their devotional could never pass the baton.
        let read = (UserDefaults.hs.stringArray(forKey: "readDays") ?? []).contains(today)
            || ActivityLog.shared.did(.verse, on: today) || DevotionalState.shared.readToday
        let steps = StepsModel.shared.stepsByDay[today] ?? 0
        return [("Pray today", prayed), ("Read the Bible today", read), ("Walk a few steps", steps > 0)]
    }

    func pass(_ r: FamilyRelay, me: String) async {
        guard let uid, let g = groups[r.id] else { return }
        guard Self.checklist.allSatisfy(\.1) else { message = tr("Finish today's prayer, Bible reading and a few steps first."); return }
        let today = AppStore.dayKey()
        let consecutive = r.lastBatonPassDate.isEmpty || r.lastBatonPassDate == today || r.lastBatonPassDate == CircleMath.shift(today, -1)
        let streak = consecutive ? r.streakDays + 1 : 1
        let now = Firestore.nowMs
        guard let entry = SG.itemWrite(g, channel: ["baton"], payload: ["from": uid, "displayName": String(me.prefix(100)),
                                                                       "stepsContributed": StepsModel.shared.stepsByDay[today] ?? 0, "faithComplete": true],
                                       ttl: Self.logTTL),
              let baton = SG.stateWrite(g, labels: ["baton"], payload: ["currentHolderIndex": (r.currentHolderIndex + 1) % max(1, r.memberUids.count),
                                                                         "streakDays": streak, "lastBatonPassAt": now, "lastBatonPassDate": today],
                                        ttl: Self.batonTTL) else { return }
        do {
            try await Firestore.commit([entry.write, baton])
            Points.award(15)
        } catch { AuthorTokens.forget(entry.path); message = error.wallText }
        await load()
    }

    func leave(_ r: FamilyRelay) async {
        guard let g = groups[r.id] else { return }
        do { try await SG.leave(g) } catch { message = error.wallText }
        await load()
    }
}

/// Android's FamilyRelayScreen.
struct FamilyRelayView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var model = RelayModel.shared
    @ObservedObject private var account = AccountStore.shared
    @State private var name = ""
    @State private var creating = false
    @State private var joining = false
    @State private var confirmLeave = false
    /// Passing the baton goes to the whole family (and its log can't be taken back), so it asks first.
    @State private var confirmPass = false
    @State private var paywall = false
    /// Filled in when this screen was opened from an invite link (JoinInviteView).
    @State private var code = InviteInbox.take("RELAY")
    private static let orange = Color(hex: 0xFB923C)

    var body: some View { TeenGuard(screen: "FamilyRelayView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        ZStack { HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Image(systemName: "flame").font(.scaled(11, weight: .semibold)).accessibilityHidden(true)
                            T("FAMILY FAITH RELAY").font(.hs(12, .bold))
                        }
                        .foregroundStyle(HS.gold)
                        T("One baton, passed daily").font(.hs(18, .bold)).foregroundStyle(HS.text)
                    }
                    .padding(.horizontal, 20).padding(.top, 58).padding(.bottom, 4)
                    if let m = model.message { D(m).font(.hs(12)).foregroundStyle(HS.gold).padding(.horizontal, 20).padding(.top, 10).onTapGesture { model.message = nil } }
                    if model.loading { ProgressView().tint(Self.orange).frame(maxWidth: .infinity).padding(30) }
                    else if let r = model.relays.first { relay(r) }
                    else if let w = model.waiting.first { SGWaitingCard(name: w["name"].string).padding(.horizontal, 20) }
                    else { empty }
                    Spacer().frame(height: 100)
                }
            }
            .refreshable { await model.load() }
        }
        .toolbar(.hidden, for: .navigationBar)
        .hsBackButton()
        .task { await model.load() }
        .onAppear { if !code.isEmpty { joining = true } }
        .alert(tr("Join a relay"), isPresented: $joining) {
            TextField(tr("Code"), text: $code).textInputAutocapitalization(.characters)
            Button(tr("Join")) { let c = code; code = ""; Task { await model.join(code: c, me: store.name) } }
            Button(tr("Cancel"), role: .cancel) { code = "" }
        }
        .alert(tr("Start a relay"), isPresented: $creating) {
            TextField(tr("Our Family"), text: $name)
            Button(tr("Create")) { let n = name; name = ""; Task { await model.create(name: n, me: store.name) } }
            Button(tr("Cancel"), role: .cancel) { name = "" }
        } message: { T("Family name (optional)") }
        .alert(tr("Leave this relay?"), isPresented: $confirmLeave) {
            Button(tr("Leave"), role: .destructive) { if let r = model.relays.first { Task { await model.leave(r) } } }
            Button(tr("Stay"), role: .cancel) {}
        } message: { T("The baton keeps going with the rest of your family. You can join again with the code.") }
        .sheet(isPresented: $paywall) { PlansView(feature: .familyRelay) }
    }

    private var empty: some View {
        let can = account.canUse(.familyRelay)
        return VStack(spacing: 0) {
            Image(systemName: "flame").font(.scaled(40, weight: .light)).foregroundStyle(HS.gold).accessibilityHidden(true)
            Spacer().frame(height: 12)
            T("No relay yet").font(.hs(16, .semibold)).foregroundStyle(HS.text)
            Spacer().frame(height: 6)
            T("Start a relay for your household, or join one with an invite code.").font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
            Spacer().frame(height: 20)
            HStack(spacing: 10) {
                Button { joining = true } label: {
                    T("Join with code").font(.hs(14, .semibold)).foregroundStyle(HS.text).padding(.horizontal, 18).padding(.vertical, 11)
                        .background(Capsule().fill(HS.cardFill))
                }.buttonStyle(.plain)
                Button { if can { creating = true } else { paywall = true } } label: {
                    D(can ? tr("Start a relay") : tr("Start a relay") + "  " + Feature.familyRelay.lockLabel).font(.hs(14, .semibold))
                        .foregroundStyle(can ? .white : HS.textMuted).padding(.horizontal, 18).padding(.vertical, 11)
                        .background(Capsule().fill(can ? Self.orange : HS.cardFill))
                }.buttonStyle(.plain)
            }
            if !can {
                T("Joining with a code is free. Starting a relay needs a paid plan.").font(.hs(12)).foregroundStyle(HS.textSubtle)
                    .multilineTextAlignment(.center).padding(.top, 10)
            }
            ScanQRButton(label: "Scan a relay QR code") { c in Task { await model.join(code: c, me: store.name) } }.padding(.top, 14)
        }
        .frame(maxWidth: .infinity).padding(32).padding(.top, 20)
    }

    private func relay(_ r: FamilyRelay) -> some View {
        let myTurn = r.holderUid == model.uid && r.lastBatonPassDate != AppStore.dayKey()
        let checks = RelayModel.checklist
        let ready = checks.allSatisfy(\.1)
        let holder = r.memberUids.isEmpty ? 0 : ((r.currentHolderIndex % r.memberUids.count) + r.memberUids.count) % r.memberUids.count
        return VStack(alignment: .leading, spacing: 0) {
            GlassCard(glow: HS.cycle) {
                VStack(spacing: 2) {
                    HStack(spacing: 8) {
                        Image(systemName: "flame").font(.scaled(24, weight: .light)).foregroundStyle(HS.gold).accessibilityHidden(true)
                        D("\(r.liveStreak)").font(.hs(36, .light)).foregroundStyle(HS.text).monospacedDigit()
                    }
                    T("day streak").font(.hs(13, .semibold)).foregroundStyle(HS.peach)
                }.frame(maxWidth: .infinity)
            }
            .padding(.top, 12)
            // Invite: share the link, show the QR code, or send the code.
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    D(tr("Invite code") + ": " + r.inviteCode).font(.hs(12)).foregroundStyle(HS.textMuted)
                    Spacer()
                    ShowQRButton(code: r.inviteCode, label: "Show QR")
                }
                ShareLink(item: InviteCode.link(r.inviteCode), message: Text(tr("Join our family's HolySteps relay: {0}").replacingOccurrences(of: "{0}", with: r.name))) {
                    T("Share invite").font(.hs(13, .semibold)).foregroundStyle(HS.faith)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
            .padding(.top, 12)

            if myTurn {
                GlassCard(glow: HS.goldButton) {
                    VStack(alignment: .leading, spacing: 0) {
                        T("It's your turn with the baton 🕯️").font(.hs(15, .bold)).foregroundStyle(HS.text)
                        Spacer().frame(height: 4)
                        // A live checklist, so it's clear what's left before the baton can go on.
                        T(ready ? "Prayer, Bible reading, and steps are done — pass it on!" : "Finish these today to pass it on:")
                            .font(.hs(12)).foregroundStyle(HS.textMuted)
                        Spacer().frame(height: 6)
                        ForEach(checks, id: \.0) { item, done in
                            D((done ? "✅  " : "⬜  ") + tr(item)).font(.hs(13)).foregroundStyle(done ? HS.text : HS.textMuted).padding(.vertical, 3)
                        }
                        Spacer().frame(height: 12)
                        Button { confirmPass = true } label: {
                            T("Pass the Baton").font(.hs(15, .bold)).foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(RoundedRectangle(cornerRadius: 12).fill(ready ? Self.orange : Color(hex: 0x2D2140)))
                        }.buttonStyle(.plain)
                        .alert(tr("Pass the baton?"), isPresented: $confirmPass) {
                            Button(tr("Pass it on")) { Task { await model.pass(r, me: store.name) } }
                            Button(tr("Cancel"), role: .cancel) {}
                        } message: {
                            Text(tr("The next person in your family gets it, and everyone sees it in the relay. This can't be undone."))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 16)
            }

            T("Baton order").font(.hs(12, .semibold)).foregroundStyle(HS.textMuted).padding(.top, 16).padding(.bottom, 8)
            ForEach(Array(r.memberUids.enumerated()), id: \.offset) { i, uid in
                let holding = i == holder
                HStack(spacing: 10) {
                    T(holding ? "🕯️" : "👤").font(.scaled(16))
                    D(i < r.memberNames.count && !r.memberNames[i].isEmpty ? r.memberNames[i] : tr("Member")).font(.hs(13, .semibold)).foregroundStyle(HS.text)
                    Spacer()
                    if holding { T("Holding").font(.hs(11, .bold)).foregroundStyle(HS.readable(0xFB923C)) }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12).fill(holding ? Self.orange.opacity(0.15) : HS.cardFill))
                .padding(.vertical, 4)
            }

            T("Recent passes").font(.hs(12, .semibold)).foregroundStyle(HS.textMuted).padding(.top, 16).padding(.bottom, 8)
            ForEach(model.log) { p in
                HStack(spacing: 8) {
                    T("•").font(.hs(12)).foregroundStyle(HS.textSubtle)
                    D(tr("\(p.name) passed it on")).font(.hs(12)).foregroundStyle(HS.textSecondary)
                    Spacer()
                    D(Date(timeIntervalSince1970: Double(p.at) / 1000).formatted(.dateTime.month(.abbreviated).day().hour().minute().locale(I18n.shared.locale)))
                        .font(.hs(10)).foregroundStyle(HS.textSubtle)
                }
                .padding(.vertical, 3)
            }
            if r.createdBy != model.uid && model.uid != nil {
                Button { confirmLeave = true } label: { T("Leave this relay").font(.hs(13)).foregroundStyle(HS.textMuted).frame(minHeight: 48) }
                    .buttonStyle(.plain).padding(.top, 12)
            }
        }
        .padding(.horizontal, 20)
    }
}
