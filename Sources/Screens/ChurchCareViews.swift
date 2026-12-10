import SwiftUI

/// The church care side of one church (Android's ChurchCareScreens.kt and the church-care part of AppViewModel):
/// everything is read from and written to the church's sealed group (CONTRACT 2.1, kind "church"); the server sees
/// only opaque ids and ciphertext. Only the plain member rows' join times are read from `churches/{id}/members`.
@MainActor
final class ChurchCareModel: ObservableObject {
    let church: Church
    @Published private(set) var members: [ChurchMemberState] = []
    @Published private(set) var care: [ChurchCareDoc] = []
    @Published private(set) var buddies: [CareBuddyDoc] = []
    @Published private(set) var ready = false
    @Published var message: String?
    @Published private(set) var pastor: [(day: String, answer: Int)] = PastorCare.parse(UserDefaults.standard.string(forKey: PastorCare.storeKey))
    private var touched = false

    init(church: Church) { self.church = church }

    var uid: String { AccountStore.shared.uid ?? "" }
    private var group: SGGroup? { ChurchModel.shared.sealed[church.id] }
    var mine: ChurchMemberState? { members.first { $0.uid == uid } }
    var myCare: ChurchCareDoc? { care.first { $0.uid == uid } }
    static var today: String { AppStore.dayKey() }

    func load(name: String) async {
        guard let g = group, !uid.isEmpty else { ready = false; return }
        async let rowsQ = Firestore.query("members", parent: "churches/\(church.id)", limit: 300)
        async let cardsQ = SG.cards(g)
        async let statesQ = SG.states(g)
        let rows = (try? await rowsQ) ?? [], cards = await cardsQ, states = await statesQ
        var byUid: [String: ChurchMemberState] = [:]
        for r in rows where church.memberUids.contains(r.id) {
            byUid[r.id] = ChurchMemberState(uid: r.id, name: cards[r.id]?["name"]?.string ?? "", joinedAt: r["joinedAt"].int)
        }
        var careList: [ChurchCareDoc] = [], pairs: [CareBuddyDoc] = []
        for (sid, p) in states {
            if p["t"]?.string == "buddy" { pairs.append(CareBuddyDoc(id: sid, p)); continue }
            let u = (p["from"]?.string).flatMap { $0.isEmpty ? nil : $0 } ?? p["uid"]?.string ?? ""
            guard !u.isEmpty else { continue }
            if sid == g.tag("member", u), var m = byUid[u] {
                m.sermonId = p["sermonId"]?.string ?? ""; m.sermonDays = Int(p["sermonDays"]?.int ?? 0); m.path = Int(p["path"]?.int ?? 0)
                byUid[u] = m
            } else if sid == g.tag("care", u) {
                var c = ChurchCareDoc(p); c.uid = u; careList.append(c)
            }
        }
        members = byUid.values.sorted { $0.name.lowercased() < $1.name.lowercased() }
        care = careList
        buddies = pairs.filter { church.adminUids.contains(uid) || $0.has(uid) }
        ready = true
        // Opening the church is "being here": the last day only, nothing about what was done.
        if !touched, var c = myCare, c.optIn, c.lastActive != Self.today {
            touched = true
            c.lastActive = Self.today
            if (try? await write(labels: ["care", uid], c.payload, days: ChurchQuiet.ttlDays)) != nil { replaceCare(c) }
        }
    }

    private func write(labels: [String], _ payload: [String: Any], days: Double) async throws {
        guard let g = group, let w = SG.stateWrite(g, labels: labels, payload: payload, ttl: SGCrypto.days(days)) else { throw SGError.noKey }
        try await Firestore.commit([w])
    }
    private func replaceCare(_ c: ChurchCareDoc) { care.removeAll { $0.uid == c.uid }; care.append(c) }
    private func replaceMine(_ m: ChurchMemberState) { members.removeAll { $0.uid == m.uid }; members.append(m); members.sort { $0.name.lowercased() < $1.name.lowercased() } }
    private func memberPayload(_ m: ChurchMemberState) -> [String: Any] {
        ["from": uid, "uid": uid, "sermonId": m.sermonId, "sermonDays": min(max(m.sermonDays, 0), 31), "path": min(max(m.path, 0), 7)]
    }

    /// Ticks off (or un-ticks) a day of a sermon's week. A new sermon starts a new week.
    func markSermonDay(_ sermonId: String, day: Int, done: Bool) async {
        guard var m = mine else { return }
        let start = m.sermonId == sermonId ? m.sermonDays : 0
        m.sermonId = sermonId
        m.sermonDays = done ? SundayToWeek.withDone(start, day) : SundayToWeek.withoutDone(start, day)
        do {
            try await write(labels: ["member", uid], memberPayload(m), days: 400); replaceMine(m)
            if done && SundayToWeek.doneCount(m.sermonDays) == SundayToWeek.days { message = tr("You lived Sunday's sermon all week") }
        } catch { message = tr("Couldn't save that. Check your connection.") }
    }

    /// A new member ticks off (or un-ticks) one of their first steps.
    func setNewcomerStep(_ bit: Int, on: Bool) async {
        guard var m = mine else { return }
        m.path = on ? m.path | bit : m.path & ~bit
        do { try await write(labels: ["member", uid], memberPayload(m), days: 400); replaceMine(m) }
        catch { message = tr("Couldn't save that. Check your connection.") }
    }

    /// "Check on me if I go quiet": on or off.
    func setCheckOnMe(_ on: Bool, name: String) async {
        var c = myCare ?? ChurchCareDoc(uid: uid)
        c.uid = uid; c.optIn = on; c.lastActive = Self.today
        c.name = mine?.name.isEmpty == false ? mine!.name : name
        do { try await write(labels: ["care", uid], c.payload, days: ChurchQuiet.ttlDays); replaceCare(c) }
        catch { message = tr("Couldn't change that right now. Check your connection.") }
    }

    /// A leader reached out to someone who had gone quiet.
    func markCareChecked(_ memberUid: String) async {
        guard var c = care.first(where: { $0.uid == memberUid }) else { return }
        c.checkedAt = Self.today; c.checkedBy = uid
        do { try await write(labels: ["care", memberUid], c.payload, days: ChurchQuiet.ttlDays); replaceCare(c) }
        catch { message = tr("Couldn't save that right now.") }
    }

    /// A leader pairs two members as care buddies for twelve weeks.
    func pair(_ a: String, _ b: String) async -> Bool {
        guard a != b, let g = group else { return false }
        let names = Dictionary(uniqueKeysWithValues: members.map { ($0.uid, $0.name) })
        let id = g.tag("buddy", UUID().uuidString)
        let doc = CareBuddyDoc(id: id, aUid: a, aName: names[a].flatMap { $0.isEmpty ? nil : $0 } ?? "Member",
                               bUid: b, bName: names[b].flatMap { $0.isEmpty ? nil : $0 } ?? "Member", startDate: Self.today, createdBy: uid)
        do {
            guard let w = SG.stateWrite(g, id: id, payload: doc.payload, ttl: SGCrypto.days(CareBuddies.ttlDays)) else { throw SGError.noKey }
            try await Firestore.commit([w]); buddies.append(doc); return true
        } catch { message = tr("Couldn't pair them. Check your connection."); return false }
    }

    func markBuddyTalked(_ b: CareBuddyDoc) async {
        guard let g = group else { return }
        var n = b
        n.callWeeks = CareBuddies.markTalked(b, today: Self.today); n.lastCall = Self.today
        do {
            guard let w = SG.stateWrite(g, id: b.id, payload: n.payload, ttl: SGCrypto.days(CareBuddies.ttlDays)) else { throw SGError.noKey }
            try await Firestore.commit([w])
            buddies = buddies.map { $0.id == b.id ? n : $0 }
            message = tr("Thank you for checking in")
        } catch { message = tr("Couldn't save that right now.") }
    }

    func endBuddies(_ b: CareBuddyDoc) async {
        guard let g = group else { return }
        do { try await Firestore.commit([.delete("\(g.path)/state/\(b.id)")]); buddies.removeAll { $0.id == b.id } }
        catch { message = tr("Couldn't end it right now.") }
    }

    /// A leader's private weekly check-in, on this phone only.
    func savePastorCheckIn(_ answer: Int) {
        let raw = PastorCare.add(UserDefaults.standard.string(forKey: PastorCare.storeKey), day: Self.today, answer: answer)
        UserDefaults.standard.set(raw, forKey: PastorCare.storeKey)
        pastor = PastorCare.parse(raw)
    }
}

// MARK: - Sections (shown on ChurchHomeView, which Teen Mode hides)

private struct CareLabel: View {
    let text: String
    var body: some View {
        T(text).textCase(.uppercase).font(.hs(11, .semibold)).tracking(0.6).foregroundStyle(HS.textSubtle)
            .accessibilityAddTraits(.isHeader).padding(.top, 14)
    }
}

private struct CareButton: View {
    let title: String
    var filled = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            T(title).font(.hs(13, .bold)).foregroundStyle(filled ? HS.onGold : HS.gold)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background { if filled { GoldSatin(shape: Capsule()) } else { Capsule().strokeBorder(HS.gold.opacity(0.6), lineWidth: 1) } }
        }
        .buttonStyle(.plain)
    }
}

/// Sunday's sermon as five short moments through the week, Monday to Friday. Leaders also see how many did each day
/// (totals only, never who).
struct SermonWeekSection: View {
    @ObservedObject var model: ChurchCareModel
    let sermon: ChurchSermon
    let leader: Bool
    @State private var open: Int?

    var body: some View {
        let today = ChurchCareModel.today
        let sinceSunday = ChurchDays.isDay(sermon.date) ? ChurchDays.between(sermon.date, today) : 99
        if (0...6).contains(sinceSunday), let mine = model.mine {
            let day = SundayToWeek.dayIndex(sermonDate: sermon.date, today: today)
            let moments = SundayToWeek.moments(title: sermon.title, passages: sermon.passages, outline: sermon.outline)
            let bits = mine.sermonId == sermon.id ? mine.sermonDays : 0
            let shown = min(max(open ?? max(day, 0), 0), moments.count - 1)
            let m = moments[shown]
            VStack(alignment: .leading, spacing: 8) {
                CareLabel(text: "Sunday, all week")
                GlassCard(glow: HS.goldButton) {
                    VStack(alignment: .leading, spacing: 10) {
                        D(day < 0 ? tr("Starts Monday")
                              : tr("{0} · {1} of {2} done").replacingOccurrences(of: "{0}", with: tr(SundayToWeek.dayName(day)))
                                .replacingOccurrences(of: "{1}", with: "\(SundayToWeek.doneCount(bits))").replacingOccurrences(of: "{2}", with: "\(SundayToWeek.days)"))
                            .font(.hs(11, .bold)).tracking(1).foregroundStyle(HS.gold)
                        D(sermon.title).font(.hs(16, .bold)).foregroundStyle(HS.text).lineLimit(2)
                        HStack(spacing: 6) {
                            ForEach(moments, id: \.day) { mo in
                                let done = SundayToWeek.isDone(bits, mo.day)
                                let reachable = day < 0 || mo.day <= day
                                Button { open = mo.day } label: {
                                    Group {
                                        if done { Image(systemName: "checkmark").font(.scaled(12, weight: .bold)) }
                                        else { D(String(tr(SundayToWeek.dayName(mo.day)).prefix(3))).font(.hs(12, .semibold)) }
                                    }
                                    .foregroundStyle(done ? HS.onGold : HS.text)
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(done ? AnyShapeStyle(HS.goldFill) : shown == mo.day ? AnyShapeStyle(HS.gold.opacity(0.3)) : AnyShapeStyle(HS.overlay(0.08))))
                                }
                                .buttonStyle(.plain).disabled(!reachable)
                                .accessibilityLabel(tr(SundayToWeek.dayName(mo.day)) + (done ? ", " + tr("done") : ""))
                            }
                        }
                        T(m.title).font(.hs(15, .bold)).foregroundStyle(HS.text)
                        if !m.passage.isEmpty { D(m.passage).font(.hs(12, .semibold)).foregroundStyle(HS.gold) }
                        T(m.body).font(.hs(14)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                        let done = SundayToWeek.isDone(bits, m.day)
                        if day >= 0 && m.day <= day {
                            CareButton(title: done ? "Done (tap to undo)" : "I did this", filled: !done) {
                                Task { await model.markSermonDay(sermon.id, day: m.day, done: !done) }
                            }
                        } else {
                            D(tr("Opens on {0}.").replacingOccurrences(of: "{0}", with: tr(SundayToWeek.dayName(m.day)))).font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                        if leader { totals }
                    }
                }
            }
        }
    }

    @ViewBuilder private var totals: some View {
        let t = SundayToWeek.totals(model.members, sermonId: sermon.id)
        let n = max(model.members.count, 1)
        T("Your church this week (totals only)").font(.hs(11)).foregroundStyle(HS.textSubtle).padding(.top, 4)
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(0..<SundayToWeek.days, id: \.self) { d in
                let pct = min(max(t[d] * 100 / n, 0), 100)
                VStack(spacing: 3) {
                    D("\(pct)%").font(.hs(11)).foregroundStyle(HS.textMuted)
                    RoundedRectangle(cornerRadius: 4).fill(HS.gold.opacity(0.75)).frame(height: CGFloat(4 + pct * 32 / 100))
                    D(String(tr(SundayToWeek.dayName(d)).prefix(3))).font(.hs(11)).foregroundStyle(HS.textSubtle)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(height: 64, alignment: .bottom)
    }
}

/// Looking after each other: check on me, my care buddy, a new member's first six months, and the leaders' tools.
struct ChurchCareSection: View {
    @ObservedObject var model: ChurchCareModel
    let leader: Bool
    let name: String
    @State private var pairing = false
    @State private var confirmTalk: CareBuddyDoc?
    @State private var confirmReach: ChurchCareDoc?
    @State private var ending: CareBuddyDoc?

    var body: some View {
        let today = ChurchCareModel.today
        let now = Firestore.nowMs
        VStack(alignment: .leading, spacing: 10) {
            CareLabel(text: "Looking after each other")
            GlassCard(glow: HS.goldButton) {
                Toggle(isOn: Binding(get: { model.myCare?.optIn == true }, set: { on in Task { await model.setCheckOnMe(on, name: name) } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        T("Check on me if I go quiet").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                        T("If you haven't opened HolySteps for two weeks, a leader gets a gentle nudge to reach out. They see only that you've been quiet, nothing else.")
                            .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(HS.goldButton)
            }

            ForEach(model.buddies.filter { $0.has(model.uid) && !CareBuddies.isOver($0, today: today) }, id: \.id) { b in
                GlassCard(glow: HS.goldButton) {
                    VStack(alignment: .leading, spacing: 6) {
                        D(tr("YOUR CARE BUDDY · WEEK {0} OF {1}").replacingOccurrences(of: "{0}", with: "\(CareBuddies.week(b, today: today) + 1)")
                            .replacingOccurrences(of: "{1}", with: "\(CareBuddies.weeks)")).font(.hs(11, .bold)).tracking(1).foregroundStyle(HS.gold)
                        D(b.otherName(model.uid).isEmpty ? tr("Member") : b.otherName(model.uid)).font(.hs(18, .bold)).foregroundStyle(HS.text)
                        let talked = CareBuddies.talkedThisWeek(b, today: today)
                        T(talked ? "You've talked this week. Thank you." : "Give them a call or a visit this week, even ten minutes.")
                            .font(.hs(13)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                        if !talked { CareButton(title: "We talked this week") { confirmTalk = b } }
                        D(tr("{0} of {1} weeks so far").replacingOccurrences(of: "{0}", with: "\(CareBuddies.weeksTalked(b))")
                            .replacingOccurrences(of: "{1}", with: "\(CareBuddies.weeks)")).font(.hs(11)).foregroundStyle(HS.textSubtle)
                    }
                }
            }

            if let mine = model.mine, NewcomerPath.isNew(mine, nowMs: now) {
                GlassCard(glow: HS.goldButton) {
                    VStack(alignment: .leading, spacing: 8) {
                        T("YOUR FIRST SIX MONTHS").font(.hs(11, .bold)).tracking(1).foregroundStyle(HS.gold)
                        T("People who find their place early tend to stay. Three steps:").font(.hs(13)).foregroundStyle(HS.textMuted)
                        ForEach(NewcomerPath.steps, id: \.bit) { st in
                            let done = mine.path & st.bit != 0
                            Button { Task { await model.setNewcomerStep(st.bit, on: !done) } } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: done ? "checkmark.square.fill" : "square").font(.scaled(18)).foregroundStyle(HS.gold)
                                    VStack(alignment: .leading, spacing: 2) {
                                        T(st.title).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                        T(st.hint).font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(done ? [.isSelected] : [])
                        }
                    }
                }
            }

            if leader { leaderCard(today: today, now: now) }
        }
        .sheet(isPresented: $pairing) { PairBuddiesSheet(model: model) }
        .confirmationDialog(tr("Did you talk this week?"), isPresented: Binding(get: { confirmTalk != nil }, set: { if !$0 { confirmTalk = nil } }), titleVisibility: .visible) {
            Button(tr("Yes, we talked")) { if let b = confirmTalk { Task { await model.markBuddyTalked(b) } }; confirmTalk = nil }
            Button(tr("Cancel"), role: .cancel) { confirmTalk = nil }
        } message: { T("This marks the week as done for both of you, and it can't be undone.") }
        .confirmationDialog(tr("Did you reach out to them?"), isPresented: Binding(get: { confirmReach != nil }, set: { if !$0 { confirmReach = nil } }), titleVisibility: .visible) {
            Button(tr("Yes, I did")) { if let c = confirmReach { Task { await model.markCareChecked(c.uid) } }; confirmReach = nil }
            Button(tr("Cancel"), role: .cancel) { confirmReach = nil }
        } message: { T("They'll leave this list for the other leaders too, and it can't be undone.") }
        .confirmationDialog(tr("End this pairing?"), isPresented: Binding(get: { ending != nil }, set: { if !$0 { ending = nil } }), titleVisibility: .visible) {
            Button(tr("End it"), role: .destructive) { if let b = ending { Task { await model.endBuddies(b) } }; ending = nil }
            Button(tr("Cancel"), role: .cancel) { ending = nil }
        } message: { T("They stop seeing each other as care buddies in the app.") }
    }

    @ViewBuilder private func leaderCard(today: String, now: Int64) -> some View {
        GlassCard(glow: HS.goldButton) {
            VStack(alignment: .leading, spacing: 8) {
                T("For leaders").font(.hs(15, .bold)).foregroundStyle(HS.text)
                T("Might appreciate a call").font(.hs(11)).foregroundStyle(HS.textSubtle)
                let quiet = ChurchQuiet.list(model.care, today: today)
                if quiet.isEmpty { T("Nobody who asked to be checked on has gone quiet.").font(.hs(13)).foregroundStyle(HS.textMuted) }
                ForEach(quiet, id: \.uid) { c in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            D(c.name.isEmpty ? tr("Member") : c.name).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                            D(tr("Quiet for {0} days").replacingOccurrences(of: "{0}", with: "\(ChurchQuiet.daysQuiet(c, today: today))")).font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                        Spacer()
                        Button { confirmReach = c } label: { T("I reached out").font(.hs(12, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44) }
                    }
                }

                let s = NewcomerPath.summary(model.members, nowMs: now)
                T("New members").font(.hs(11)).foregroundStyle(HS.textSubtle).padding(.top, 6)
                D(s.new == 0 ? tr("Nobody joined in the last six months.")
                             : tr("{0} of {1} new members are on track").replacingOccurrences(of: "{0}", with: "\(s.onTrack)").replacingOccurrences(of: "{1}", with: "\(s.new)"))
                    .font(.hs(14, .semibold)).foregroundStyle(HS.text)
                if s.new > 0 {
                    T("On track: in a group by two weeks, a walking partner by a month, serving by two months.").font(.hs(12)).foregroundStyle(HS.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                let running = model.buddies.filter { !CareBuddies.isOver($0, today: today) }
                D(tr("Care buddies ({0})").replacingOccurrences(of: "{0}", with: "\(running.count)")).font(.hs(11)).foregroundStyle(HS.textSubtle).padding(.top, 6)
                ForEach(running, id: \.id) { b in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            D("\(b.aName) & \(b.bName)").font(.hs(13)).foregroundStyle(HS.text).lineLimit(1)
                            let w = CareBuddies.weeksTalked(b)
                            D(tr(w == 1 ? "Week {0} · talked {1} week" : "Week {0} · talked {1} weeks")
                                .replacingOccurrences(of: "{0}", with: "\(CareBuddies.week(b, today: today) + 1)").replacingOccurrences(of: "{1}", with: "\(w)"))
                                .font(.hs(11)).foregroundStyle(HS.textMuted)
                        }
                        Spacer()
                        Button { ending = b } label: { T("End").font(.hs(12)).foregroundStyle(HS.textMuted).frame(minWidth: 44, minHeight: 44) }
                    }
                }
                CareButton(title: "Pair two people", filled: false) { pairing = true }
            }
        }
    }
}

/// The leader's "pair two people" picker: two members who aren't in a running pairing.
private struct PairBuddiesSheet: View {
    @ObservedObject var model: ChurchCareModel
    @Environment(\.dismiss) private var dismiss
    @State private var picked: [String] = []

    var body: some View {
        let people = CareBuddies.unpaired(model.members, model.buddies, today: ChurchCareModel.today)
        HSSheet(title: "Pair two people") {
            VStack(alignment: .leading, spacing: 10) {
                T("For twelve weeks they call or visit each other once a week. Choose two people who aren't paired yet.")
                    .font(.hs(13)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                if people.isEmpty { T("Everyone is already paired.").font(.hs(13)).foregroundStyle(HS.textMuted) }
                if people.count == 1 { T("Only one person isn't paired yet. Pair them once someone else joins.").font(.hs(13)).foregroundStyle(HS.textMuted) }
                ForEach(people, id: \.uid) { m in
                    let on = picked.contains(m.uid)
                    Button {
                        if on { picked.removeAll { $0 == m.uid } } else if picked.count < 2 { picked.append(m.uid) }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: on ? "checkmark.square.fill" : "square").foregroundStyle(HS.gold)
                            D(m.name.isEmpty ? tr("Member") : m.name).font(.hs(14)).foregroundStyle(HS.text)
                            Spacer()
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                GoldButton(title: "Pair them") {
                    guard picked.count == 2 else { return }
                    let a = picked[0], b = picked[1]
                    Task { if await model.pair(a, b) { dismiss() } }
                }
                .disabled(picked.count != 2).opacity(picked.count == 2 ? 1 : 0.5)
            }
            .padding(24)
        }
    }
}

/// For you, leader: a private weekly check-in kept only on this phone (Android's PastorCareSection).
struct PastorCareSection: View {
    @ObservedObject var model: ChurchCareModel

    var body: some View {
        let today = ChurchCareModel.today
        let week = PastorCare.weekStart(today)
        let answered = PastorCare.answeredThisWeek(model.pastor, weekStart: week)
        VStack(alignment: .leading, spacing: 8) {
            CareLabel(text: "For you, leader")
            GlassCard(glow: HS.goldButton) {
                VStack(alignment: .leading, spacing: 8) {
                    Label { T("Only on your phone. Nobody else sees this.").font(.hs(11)) } icon: { Image(systemName: "lock") }
                        .foregroundStyle(HS.textSubtle)
                    if !answered {
                        T(PastorCare.question(weekStart: week)).font(.hs(16, .bold)).foregroundStyle(HS.text)
                        ForEach(PastorCare.answers.indices, id: \.self) { i in
                            CareButton(title: PastorCare.answers[i], filled: false) { model.savePastorCheckIn(i) }
                        }
                    } else {
                        T("Thank you for checking in this week.").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                        if PastorCare.runningLow(model.pastor) {
                            T("You've said \"running on empty\" most weeks lately. Shepherds need shepherding too: who could you call today? If it ever feels like too much, please reach out to someone you trust or a counselor.")
                                .font(.hs(13)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }
}
