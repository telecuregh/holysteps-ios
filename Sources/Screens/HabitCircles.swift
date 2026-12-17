import SwiftUI

/// Habit circles and friend streaks, live from Firestore (`habitCircles`), the same circles as Android.
/// Up to 20 people share one daily habit; the group streak grows on days most of the circle (60%, never fewer
/// than two) checks in. Where the phone can see the habit happen (steps, prayer, reading, a workout) the
/// check-in is verified ✓. A friend streak (two people, pray or read) is free; other circles need a plan,
/// and your own custom habit comes with Complete.
enum HabitProof: String, CaseIterable {
    case MANUAL, STEP_GOAL, PRAYER, WORKOUT, SCRIPTURE, CHECKIN, SANCTUARY, PRAY_AND_MOVE, PRAY_OR_READ
    var needs: String {
        switch self {
        case .MANUAL: "Check in when you've done it"
        case .STEP_GOAL: "Reach your daily step goal"
        case .PRAYER: "Log a prayer in HolySteps"
        case .WORKOUT: "Finish a guided workout or walk"
        case .SCRIPTURE: "Read today's word or devotional"
        case .CHECKIN: "Do your daily check-in with a gratitude"
        case .SANCTUARY: "Finish a Sanctuary session"
        case .PRAY_AND_MOVE: "Log a prayer and move (workout, walk, or 2,000+ steps)"
        case .PRAY_OR_READ: "Pray or read the Bible in HolySteps"
        }
    }
    /// What to say happened — "Sarah {didIt} ✓" — so a member's row reads as a real sentence, not a bare check.
    var didIt: String {
        switch self {
        case .MANUAL: "checked in"
        case .STEP_GOAL: "hit their step goal"
        case .PRAYER: "prayed"
        case .WORKOUT: "finished a workout"
        case .SCRIPTURE: "read the Bible"
        case .CHECKIN: "gave thanks"
        case .SANCTUARY: "finished a Sanctuary session"
        case .PRAY_AND_MOVE: "prayed and moved"
        case .PRAY_OR_READ: "prayed or read"
        }
    }
    /// The one thing itself, for "Hasn't done today's {thing} yet".
    var thing: String {
        switch self {
        case .MANUAL: "habit"
        case .STEP_GOAL: "steps"
        case .PRAYER: "prayer"
        case .WORKOUT: "workout"
        case .SCRIPTURE: "Bible reading"
        case .CHECKIN: "gratitude check-in"
        case .SANCTUARY: "Sanctuary session"
        case .PRAY_AND_MOVE: "prayer and movement"
        case .PRAY_OR_READ: "prayer or reading"
        }
    }
}

struct HabitTemplate: Identifiable {
    let id, title, emoji, habit: String
    let days: Int
    let proof: HabitProof
    let blurb: String
    var premium = false

    static let friendStreak = HabitTemplate(id: "friend_streak", title: "Two by Two", emoji: "🔥", habit: "Pray or read the Bible every day, both of you",
                                            days: 0, proof: .PRAY_OR_READ, blurb: "Keep a streak alive together. It only grows on days you both show up.")
    static let all = [
        // One single, unmistakable thing a day — just pray — for a circle that doesn't want a combined habit.
        HabitTemplate(id: "daily_prayer", title: "Daily Prayer", emoji: "🕊️", habit: "Pray every day", days: 30, proof: .PRAYER, blurb: "Just that: log one prayer a day, together."),
        HabitTemplate(id: "morning_prayer_move", title: "30 Days of Morning Prayer & Movement", emoji: "🌅", habit: "Pray, then move for 10+ minutes", days: 30, proof: .PRAY_AND_MOVE, blurb: "Start every day with God and your body, together."),
        HabitTemplate(id: "step_squad", title: "Step Goal Squad", emoji: "👟", habit: "Hit your daily step goal", days: 30, proof: .STEP_GOAL, blurb: "Everyone walks, everyone counts, verified by your step counter."),
        HabitTemplate(id: "daily_word", title: "Daily Word Together", emoji: "📖", habit: "Read today's Scripture", days: 21, proof: .SCRIPTURE, blurb: "One passage a day, read side by side."),
        HabitTemplate(id: "move_every_day", title: "Move Every Day", emoji: "💪", habit: "Finish any workout or walk", days: 30, proof: .WORKOUT, blurb: "Any guided workout or prayer walk counts."),
        HabitTemplate(id: "gratitude_circle", title: "Gratitude Circle", emoji: "🙏", habit: "Check in with one gratitude", days: 21, proof: .CHECKIN, blurb: "Name one good gift every day."),
        HabitTemplate(id: "evening_peace", title: "Evening Peace", emoji: "🌙", habit: "Finish a Sanctuary session", days: 14, proof: .SANCTUARY, blurb: "Wind down together with guided audio."),
        HabitTemplate(id: "custom", title: "Your own habit", emoji: "✨", habit: "", days: 30, proof: .MANUAL, blurb: "Name any daily habit and invite your people.", premium: true),
    ]

    /// The templates to offer. With faith on, all of them (Two by Two first). Without it (Faith in Fitness below Full
    /// in Fitness › Together, or Wellness mode), the prayer, Scripture and Sanctuary circles are hidden and the rest
    /// carry no faith words (Android habitTemplatesFor). Circles people already have are untouched.
    static func offered(faith: Bool) -> [HabitTemplate] {
        if faith { return [friendStreak] + all }
        return all.filter { !FitnessWords.faithCircleTemplates.contains($0.id) }.map { t in
            switch t.id {
            case "move_every_day": return HabitTemplate(id: t.id, title: t.title, emoji: t.emoji, habit: t.habit, days: t.days, proof: t.proof,
                                                        blurb: "Any guided workout or walk counts.", premium: t.premium)
            case "gratitude_circle": return HabitTemplate(id: t.id, title: t.title, emoji: "🌼", habit: t.habit, days: t.days, proof: t.proof,
                                                          blurb: t.blurb, premium: t.premium)
            default: return t
            }
        }
    }
}

struct HabitCircle: Identifiable, Equatable {
    let id: String
    var name, templateId, habit, emoji, proof, startDate, inviteCode, ownerUid: String
    var days: Int
    var memberUids: [String]
    init(_ d: FSDoc) {
        id = d.id; name = d["name"].string; templateId = d["templateId"].string; habit = d["habit"].string
        emoji = d["emoji"].string; proof = d["proof"].string; startDate = d["startDate"].string
        inviteCode = d["inviteCode"].string; ownerUid = d["ownerUid"].string; days = Int(d["days"].int)
        memberUids = d["memberUids"].array.map(\.string)
        legacyId = d["legacy"].map["id"]?.string ?? ""
    }
    /// The old (pre-encryption) circle this sealed one moved from, if any.
    var legacyId = ""
    var proofType: HabitProof { HabitProof(rawValue: proof) ?? .MANUAL }
    var isFriendStreak: Bool { templateId == "friend_streak" }
}

struct HabitCheckin: Hashable { let uid, name, date: String; let verified: Bool; let note: String; var path = "" }
struct HabitCheer: Hashable { let fromUid, fromName, toUid, emoji, date: String }

enum InviteCode {
    static func make(_ prefix: String) -> String {
        let a = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return prefix + "-" + String((0..<10).map { _ in a.randomElement()! })
    }
    /// Accepts a bare code or an invite link: https://holysteps.org/join#c=CODE (what every QR code holds now: the
    /// code after "#" never reaches a server, InviteLinks), the older https://holysteps.org/join?c=CODE and
    /// holysteps://join?c=CODE, or the oldest https://holysteps.org/join/CODE.
    static func clean(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let c = InviteLinks.code(inLink: t) { return c.uppercased() }
        if let r = t.range(of: "/", options: .backwards) { t = String(t[r.upperBound...]) }
        if let q = t.range(of: "code=") { t = String(t[q.upperBound...]) }
        return t.uppercased()
    }
    /// The v2 invite (CONTRACT.md 2.2): {v: 2, type, targetId, createdAt, exp ≤ 30 days} and no creator uid. The rules
    /// let only the target's holder publish it, and only the code the target already stores as its inviteCode, so the
    /// target is written first. Old invites (with createdBy) still resolve below.
    static func register(_ code: String, type: String, target: String) async throws {
        let now = Firestore.nowMs
        try await Firestore.commit([.set("inviteCodes/\(code)", ["v": .int(2), "type": .string(type), "targetId": .string(target),
                                                                  "createdAt": .int(now), "exp": .timestamp(Firestore.expMs(SGCrypto.days(30), from: now))],
                                         mustNotExist: true)])
    }
    static func resolve(_ code: String) async -> (type: String, target: String)? {
        let c = clean(code)
        // Same shape as Android's InviteLinks (letters, digits and dashes), so a pasted value can't change the request.
        guard c.range(of: "^[A-Z0-9-]{4,40}$", options: .regularExpression) != nil, let d = try? await Firestore.get("inviteCodes/\(c)") else { return nil }
        // The group id is used in a document path: only a plain id is accepted.
        let target = d["targetId"].string
        guard target.range(of: "^[A-Za-z0-9_-]{1,128}$", options: .regularExpression) != nil else { return nil }
        return (d["type"].string, target)
    }
    /// The join link for a code, so any phone camera that scans the QR code opens HolySteps straight to joining. The
    /// code goes after "#" (InviteLinks): it is a secret, and a browser never sends that part to the server.
    /// [kind] is only for codes without a prefix (safety circle, shared baby log).
    /// Every share and QR code made from here also carries My Faith Family's `ft` token at the end of the fragment
    /// (TREE-CONTRACT 3.1), except for teens, Kids Mode, a shared baby log, or with the switch off.
    static func link(_ code: String, kind: String? = nil) -> URL {
        FaithFamilyLinks.invite(InviteLinks.url(code: code, kind: kind), via: FaithFamilyLinks.via(code: code, kind: kind))
    }
}

enum CircleMath {
    static func threshold(_ members: Int) -> Int { members <= 1 ? 1 : min(members, max(2, Int((Double(members) * 0.6).rounded(.up)))) }
    static func shift(_ day: String, _ n: Int) -> String {
        guard let d = AppStore.date(fromKey: day) else { return day }
        return AppStore.dayKey(Calendar.current.date(byAdding: .day, value: n, to: d) ?? d)
    }
    static func streak(_ c: [HabitCheckin], members: Int, today: String) -> Int {
        let by = Dictionary(grouping: c, by: \.date).mapValues { Set($0.map(\.uid)).count }
        let need = threshold(members)
        var day = (by[today] ?? 0) >= need ? today : shift(today, -1)
        var n = 0
        while (by[day] ?? 0) >= need { n += 1; day = shift(day, -1) }
        return n
    }
    static func dayNumber(_ start: String, _ today: String) -> Int? {
        guard let a = AppStore.date(fromKey: start), let b = AppStore.date(fromKey: today), today >= start else { return nil }
        return (Calendar.current.dateComponents([.day], from: a, to: b).day ?? 0) + 1
    }

    /// Whether the phone saw today's habit happen (nil: the app can't tell, so it's on your honor).
    @MainActor static func proofMet(_ p: HabitProof) -> Bool? {
        let today = AppStore.dayKey()
        let log = ActivityLog.shared
        let prayerSlots = (UserDefaults.hs.dictionary(forKey: "prayerLog") as? [String: [Bool]])?[today] ?? []
        let prayed = prayerSlots.contains(true)
        // Android's habitProofMet checks `checkIns.any { it.date == today && it.gratitude.isNotBlank() }` — the
        // Gratitude Circle is verified by today's daily check-in having a real gratitude line, now that CheckIn
        // carries that field (see Coach.swift). Also accept the Prayer Log's own "Gratitude" slot (index 1 of
        // Morning/Gratitude/Intercession/Evening — see FaithView.prayerLog): a member who gave thanks there
        // genuinely did the habit even if they never opened the separate daily check-in sheet, and counting
        // either is strictly more lenient than Android, never a false negative it wouldn't also have.
        let gratitudeNote = !(CheckInStore.shared.today?.gratitude ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let gratitudeToggle = prayerSlots.indices.contains(1) && prayerSlots[1]
        // Android's habitProofMet ORs in devotionalReadToday for SCRIPTURE and PRAY_OR_READ too — a finished
        // devotional (DevotionalView/DevotionalState, a real daily-reading feature) is just as much "read today's
        // word" as a Bible verse, so it must count here or "Daily Word Together" and friend streaks would stay
        // stuck on "not seen yet" for anyone who only ever does their devotional.
        let read = (UserDefaults.hs.stringArray(forKey: "readDays") ?? []).contains(today) || log.did(.verse, on: today) || DevotionalState.shared.readToday
        let steps = StepsModel.shared.stepsByDay[today] ?? 0
        let goal = max(1, UserDefaults.hs.integer(forKey: "stepGoal") > 0 ? UserDefaults.hs.integer(forKey: "stepGoal") : 8000)
        let moved = log.did(.workoutSet, on: today) || log.did(.walk, on: today)
        switch p {
        case .MANUAL: return nil
        case .STEP_GOAL: return steps >= goal
        case .PRAYER: return prayed
        case .WORKOUT: return moved
        case .SCRIPTURE: return read
        case .CHECKIN: return gratitudeNote || gratitudeToggle
        case .SANCTUARY: return log.did(.prayerAudio, on: today) || log.did(.sleepStory, on: today)
        case .PRAY_AND_MOVE: return prayed && (moved || steps >= 2000)
        case .PRAY_OR_READ: return prayed || read
        }
    }

    /// 0–100 progress toward today's proof, where that's meaningful (Android's habitProgressPercent) — nil when
    /// there's nothing partial to show (MANUAL, or anything already a plain done/not-done).
    @MainActor static func progress(_ p: HabitProof) -> Int? {
        guard p == .STEP_GOAL else { return nil }
        let today = AppStore.dayKey()
        let steps = StepsModel.shared.stepsByDay[today] ?? 0
        let goal = max(1, UserDefaults.hs.integer(forKey: "stepGoal") > 0 ? UserDefaults.hs.integer(forKey: "stepGoal") : 8000)
        return min(100, Int((Double(steps) / Double(goal) * 100).rounded()))
    }

    /// Where tapping "do it now" should take the member — Android's habitProofRoute, in iOS's own tabs/features.
    /// nil means there's no single screen for it (MANUAL is honor-only; CHECKIN opens a sheet instead, see below).
    static func openProof(_ p: HabitProof) {
        switch p {
        case .STEP_GOAL, .WORKOUT: TabRouter.shared.open(tab: 2)
        case .PRAYER, .PRAY_AND_MOVE, .PRAY_OR_READ: TabRouter.shared.open(tab: 1, faith: 1)
        case .SCRIPTURE: TabRouter.shared.open(tab: 1, faith: 2)
        case .SANCTUARY: TabRouter.shared.quick = .feature("Audio Sanctuary")
        case .CHECKIN, .MANUAL: break
        }
    }

    /// Matches Android's per-proof button text ("Open today's steps", "Go to prayer", …).
    static func openLabel(_ p: HabitProof) -> String {
        switch p {
        case .STEP_GOAL: "Open today's steps"
        case .PRAYER, .PRAY_AND_MOVE, .PRAY_OR_READ: "Go to prayer"
        case .WORKOUT: "Open today's workout"
        case .SCRIPTURE: "Read today's word"
        case .CHECKIN: "Check in now"
        case .SANCTUARY: "Open a session"
        case .MANUAL: "Do it now"
        }
    }
}

/// Habit circles and friend streaks as sealed groups (CONTRACT 2.1, kind "habit"): the name, the habit, members' names,
/// check-ins (with their notes) and cheers are sealed with the circle's key, which travels only in the invite.
/// Check-ins expire 30 days after the circle ends (at most 400 days), cheers after 7 days. Circles from an earlier
/// version move over the first time a member opens them here.
@MainActor
final class CirclesModel: ObservableObject {
    static let shared = CirclesModel()
    @Published private(set) var circles: [HabitCircle] = []
    @Published private(set) var waiting: [FSDoc] = []
    @Published private(set) var loading = true
    @Published var message: String?
    private var groups: [String: SGGroup] = [:]
    private var checkinItems: [String: SGItem] = [:]

    var uid: String? { AccountStore.shared.uid }
    static let cheerTTL = SGCrypto.days(7)

    static func checkinTTL(_ c: HabitCircle) -> TimeInterval {
        let left = c.days > 0 ? max(0, c.days - (CircleMath.dayNumber(c.startDate, AppStore.dayKey()) ?? 0)) : 365
        return SGCrypto.days(Double(min(400, left + 30)))
    }

    func load() async {
        let r = await SG.loadWithMoves(kind: "habit", col: "habitCircles", copy: Self.legacyCopy, mine: { old, uid in
            let mine = (try? await Firestore.query("checkins", parent: old.path, filters: [.init(field: "uid", op: "EQUAL", value: .string(uid))], limit: 500)) ?? []
            let cheers = (try? await Firestore.query("cheers", parent: old.path, filters: [.init(field: "fromUid", op: "EQUAL", value: .string(uid))], limit: 500)) ?? []
            return mine.map(\.path) + cheers.map(\.path)
        })
        groups = Dictionary(uniqueKeysWithValues: r.groups.map { ($0.gid, $0) })
        circles = r.groups.map { HabitCircle($0.doc) }.sorted { $0.name < $1.name }
        waiting = r.waiting
        loading = false
    }

    private static func legacyCopy(_ old: FSDoc, _ uid: String) async -> SG.LegacyCopy {
        let mems = (try? await Firestore.query("members", parent: old.path, limit: 25)) ?? []
        let since = CircleMath.shift(AppStore.dayKey(), -120)
        let cks = (try? await Firestore.query("checkins", parent: old.path, filters: [.init(field: "date", op: "GREATER_THAN_OR_EQUAL", value: .string(since))], limit: 3000)) ?? []
        let me = mems.first { $0.id == uid }
        var meta: [String: Any] = [:]
        for k in ["name", "templateId", "habit", "emoji", "proof", "startDate"] { meta[k] = old[k].string }
        meta["days"] = old["days"].int
        let prefix = old["templateId"].string == "friend_streak" ? "FRIEND" : "HABIT"
        var c = SG.LegacyCopy(meta: meta, kind: "habit", prefix: prefix, gate: 0,
                              card: ["name": me?["displayName"].string ?? "", "figure": me?["figure"].int ?? 0])
        let circle = HabitCircle(FSDoc(path: old.path, fields: old.fields))
        for d in cks {
            c.items.append((channel: ["checkin"], payload: ["from": d["uid"].string, "name": d["name"].string, "date": d["date"].string,
                                                            "verified": d["verified"].bool, "note": d["note"].string, "ot": d["createdAt"].int],
                            ttl: checkinTTL(circle)))
        }
        return c
    }

    private var creating = false

    func create(_ t: HabitTemplate, name: String, habit: String, displayName: String) async -> HabitCircle? {
        guard let uid = await AccountStore.shared.ensureUid() else { message = AccountStore.shared.notConnectedMessage; return nil }
        // A friend streak still waiting for its friend keeps its code: hand that one back instead of a new streak
        // (and a new code) on every tap, as Android does.
        if t.id == "friend_streak", let waiting = circles.first(where: { $0.isFriendStreak && $0.ownerUid == uid && $0.memberUids.count < 2 }) {
            return waiting
        }
        if let why = ContentFilter.problem(name) ?? ContentFilter.problem(habit) ?? ContentFilter.problem(displayName) { message = why; return nil }
        guard !creating else { return nil }
        creating = true
        defer { creating = false }
        let meta: [String: Any] = [
            "name": String((name.isEmpty ? tr(t.title) : name).prefix(240)), "templateId": t.id,
            "habit": String((habit.isEmpty ? tr(t.habit) : habit).prefix(320)), "emoji": t.emoji,
            "proof": t.proof.rawValue, "days": t.days, "startDate": AppStore.dayKey(),
        ]
        let g: SGGroup
        do {
            g = try await SG.create(kind: "habit", prefix: t.id == "friend_streak" ? "FRIEND" : "HABIT", gate: 0, meta: meta,
                                    card: ["name": member(displayName), "figure": Int.random(in: 0...7)])
        } catch { message = error.wallText; return nil }
        await load()
        return circles.first { $0.id == g.gid }
    }

    private func member(_ n: String) -> String { String((n.isEmpty ? tr("A friend") : n).prefix(160)) }

    func join(code: String, displayName: String) async -> Bool {
        if let why = ContentFilter.problem(displayName) { message = why; return false }
        switch await SG.join(code, card: ["name": member(displayName), "figure": Int.random(in: 0...7)]) {
        case .joined: break
        case .full: message = tr("That circle is full, or joining it needs a plan."); return false
        case .notFound: message = tr("That code wasn't found. Check it and try again."); return false
        case .inviteGone: message = tr(SG.inviteGoneText); return false
        case .failed(let why): message = why; return false
        case .notSealed:
            // An invite from an earlier version: join the old circle; it moves to a sealed circle on load.
            guard let uid = await AccountStore.shared.ensureUid() else { return false }
            guard let inv = await InviteCode.resolve(code), inv.type == "habitCircle" else { message = tr("That code wasn't found. Check it and try again."); return false }
            do { try await Firestore.commit([.update("habitCircles/\(inv.target)", ["joinCode": .string(InviteCode.clean(code))], unions: ["memberUids": [.string(uid)]])]) }
            catch FSError.denied { message = tr("That circle is full, or joining it needs a plan."); return false }
            catch { message = error.wallText; return false }
        }
        await load()
        return true
    }

    func leave(_ c: HabitCircle) async {
        guard let g = groups[c.id] else { return }
        do { try await SG.leave(g) } catch { message = error.wallText }
        await load()
    }

    /// Cancels a friend streak from either side (Android's cancelFriendStreak). The one who sent the invite ends it for
    /// both: the friend is taken off (which makes a new key and a new code, so the old link can't join), then they
    /// leave. The one who joined just leaves.
    func endFriendStreak(_ c: HabitCircle) async {
        guard let uid, let g = groups[c.id] else { return }
        guard c.ownerUid == uid else { await leave(c); if message == nil { message = tr("Two by Two ended.") }; return }
        do {
            if let friend = c.memberUids.first(where: { $0 != uid }) { try await SG.remove(friend, from: g) }
            if let fresh = await SG.refresh(g.gid) { try await SG.leave(fresh) } else { try await SG.leave(g) }
            message = tr(c.memberUids.count < 2 ? "Invite canceled. That code no longer works." : "Two by Two ended.")
        } catch { message = tr("Couldn't cancel right now. Check your connection and try again.") }
        await load()
    }

    // Detail

    func members(_ c: HabitCircle) async -> [String: String] {
        guard let g0 = groups[c.id] else { return [:] }
        let g = await SG.refresh(g0.gid) ?? g0
        groups[c.id] = g
        return (await SG.cards(g)).mapValues { $0["name"]?.string ?? "" }
    }

    func checkins(_ c: HabitCircle) async -> [HabitCheckin] {
        guard let g = groups[c.id] else { return [] }
        let since = CircleMath.shift(AppStore.dayKey(), -120)
        let items = await SG.items(g, channel: ["checkin"], limit: 1000)
        for it in items { checkinItems[it.path] = it }
        return items.filter { $0["date"].string >= since }.map {
            HabitCheckin(uid: $0.from, name: $0["name"].string, date: $0["date"].string, verified: $0["verified"].bool, note: $0["note"].string, path: $0.path)
        }
    }

    func cheers(_ c: HabitCircle) async -> [HabitCheer] {
        guard let g = groups[c.id] else { return [] }
        let today = AppStore.dayKey()
        return await SG.items(g, channel: ["cheer"], limit: 400).filter { $0["date"].string == today }.map {
            HabitCheer(fromUid: $0.from, fromName: $0["fromName"].string, toUid: $0["to"].string, emoji: $0["emoji"].string, date: today)
        }
    }

    func checkIn(_ c: HabitCircle, name: String, note: String) async -> Bool {
        guard let uid, let g = groups[c.id] else { return false }
        if let why = ContentFilter.problem(note) ?? ContentFilter.problem(name) { message = why; return false }
        let today = AppStore.dayKey()
        let verified = CircleMath.proofMet(c.proofType) == true
        // One check-in a day: the id is an opaque tag of the day and the member, so a second one is refused.
        let id = g.tag("ci", today, uid)
        guard let w = SG.itemWrite(g, channel: ["checkin"], payload: ["from": uid, "name": member(name), "date": today, "verified": verified,
                                                                      "note": String(note.prefix(600))], ttl: Self.checkinTTL(c), id: id) else { return false }
        do { try await Firestore.commit([w.write]); return true }
        catch { AuthorTokens.forget(w.path); message = error.wallText; return false }
    }

    /// Takes back today's check-in: deletes it (with this phone's author token), so the circle sees it gone too.
    func undoCheckIn(_ c: HabitCircle) async -> Bool {
        guard let uid, let g = groups[c.id] else { return false }
        let path = "\(g.path)/items/\(g.tag("ci", AppStore.dayKey(), uid))"
        let item = checkinItems[path] ?? SGItem(id: (path as NSString).lastPathComponent, at: 0,
                                                ah: AuthorTokens.token(for: path).map(SGCrypto.authorHash) ?? "", payload: [:], path: path)
        do { try await SG.delete(g, item); return true } catch { message = error.wallText; return false }
    }

    func cheer(_ c: HabitCircle, to: String, emoji: String, name: String) async {
        guard let uid, to != uid, let g = groups[c.id] else { return }
        let today = AppStore.dayKey()
        if let w = SG.itemWrite(g, channel: ["cheer"], payload: ["from": uid, "fromName": member(name), "to": to, "emoji": emoji, "date": today],
                                ttl: Self.cheerTTL, id: g.tag("cheer", today, uid, to), withToken: false) {
            try? await Firestore.commit([w.write])
        }
    }
}

struct CirclesView: View {
    /// Faith wording and faith templates (Fitness › Together passes Faith in Fitness; elsewhere the whole-app mode).
    var faith = ContentMode.isFaith
    @EnvironmentObject var store: AppStore
    @ObservedObject private var model = CirclesModel.shared
    @ObservedObject private var account = AccountStore.shared
    @State private var creating = false
    @State private var joining = false
    /// Filled in when this screen was opened from an invite link (JoinInviteView).
    @State private var code = InviteInbox.take("HABIT")
    @State private var paywall: Feature?

    var body: some View { TeenGuard(screen: "CirclesView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        VStack(spacing: 10) {
            if let m = model.message { D(m).font(.hs(12)).foregroundStyle(HS.gold).padding(.horizontal, 20).onTapGesture { model.message = nil } }
            if model.loading { ProgressView().tint(HS.gold).padding(20) }
            ForEach(model.waiting) { w in SGWaitingCard(name: w["name"].string).padding(.horizontal, 20) }
            ForEach(model.circles) { c in
                NavigationLink { CircleDetailView(circle: c) } label: {
                    GlassCard {
                        HStack(spacing: 12) {
                            Text(c.emoji.isEmpty ? "✨" : c.emoji).font(.scaled(26))
                            VStack(alignment: .leading, spacing: 2) {
                                D(c.name).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                                D(tr(c.memberUids.count == 1 ? "1 member" : "{0} members").replacingOccurrences(of: "{0}", with: "\(c.memberUids.count)"))
                                    .font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.scaled(12)).foregroundStyle(HS.textSubtle)
                        }
                    }
                }
                .buttonStyle(.plain).padding(.horizontal, 20)
            }
            if !model.loading && model.circles.isEmpty {
                T("Start a circle with friends, or join one with a code someone shared with you.").font(.hs(13)).foregroundStyle(HS.textMuted)
                    .multilineTextAlignment(.center).padding(.horizontal, 30).padding(.vertical, 8)
            }
            row("plus.circle", "Start a circle", "Pick a habit and invite your people") { creating = true }
            row("ticket", "Join with a code", "Paste the code or link a friend sent") { joining = true }
            ScanQRButton(label: "Scan a circle's QR code") { c in Task { _ = await model.join(code: c, displayName: store.name) } }
                .frame(maxWidth: .infinity).padding(.top, 4)
        }
        .task { await model.load() }
        .refreshable { await model.load() }
        .sheet(isPresented: $creating) { NewCircleSheet(faith: faith) }
        .sheet(item: $paywall) { PlansView(feature: $0) }
        .alert(tr("Join with a code"), isPresented: $joining) {
            TextField(tr("Code"), text: $code).textInputAutocapitalization(.characters)
            Button(tr("Join")) { let c = code; code = ""; Task { _ = await model.join(code: c, displayName: store.name) } }
            Button(tr("Cancel"), role: .cancel) { code = "" }
        }
    }

    private func row(_ symbol: String, _ title: String, _ sub: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            GlassCard {
                HStack(spacing: 12) {
                    IconBadge(symbol: symbol, size: 32, tint: 0x9D7FEA)
                    VStack(alignment: .leading, spacing: 2) {
                        T(title).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                        T(sub).font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.scaled(12)).foregroundStyle(HS.textSubtle)
                }
            }
        }
        .buttonStyle(.plain).padding(.horizontal, 20)
    }
}

extension Feature: Identifiable { var id: String { rawValue } }

private struct NewCircleSheet: View {
    var faith = ContentMode.isFaith
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var model = CirclesModel.shared
    @ObservedObject private var account = AccountStore.shared
    @State private var pick: HabitTemplate?
    @State private var name = ""
    @State private var habit = ""
    @State private var busy = false
    @State private var made: HabitCircle?
    @State private var paywall: Feature?

    var body: some View {
        HSSheet(title: "Start a circle") {
            VStack(alignment: .leading, spacing: 12) {
                if let made {
                    T("Your circle is ready. Send the invite to your people.").font(.hs(14)).foregroundStyle(HS.text)
                    D(made.inviteCode).font(.hs(22, .semibold).monospaced()).foregroundStyle(HS.gold)
                    ShareLink(item: InviteCode.link(made.inviteCode), message: Text(tr("Join my HolySteps circle: {0}").replacingOccurrences(of: "{0}", with: made.name))) {
                        T("Share invite").font(.hs(15, .semibold)).foregroundStyle(HS.onGold).frame(maxWidth: .infinity).padding(.vertical, 13).background(GoldSatin(shape: Capsule()))
                    }
                    ShowQRButton(code: made.inviteCode).frame(maxWidth: .infinity)
                } else if let t = pick {
                    D(t.emoji + " " + tr(t.title)).font(.hs(17, .semibold)).foregroundStyle(HS.text)
                    T(t.blurb).font(.hs(13)).foregroundStyle(HS.textMuted)
                    TextField(tr("Circle name"), text: $name).padding(10).background(RoundedRectangle(cornerRadius: 10).fill(HS.cardFill))
                    if t.id == "custom" {
                        TextField(tr("The daily habit"), text: $habit).padding(10).background(RoundedRectangle(cornerRadius: 10).fill(HS.cardFill))
                    }
                    T(t.proof.needs).font(.hs(12)).foregroundStyle(HS.textSecondary)
                    GoldButton(title: "Create") {
                        guard !busy else { return }
                        busy = true
                        Task { made = await model.create(t, name: name, habit: habit, displayName: store.name); busy = false }
                    }
                    .disabled(busy || (t.id == "custom" && habit.trimmingCharacters(in: .whitespaces).isEmpty))
                    if let m = model.message { D(m).font(.hs(12)).foregroundStyle(HS.gold) }
                } else {
                    ForEach(HabitTemplate.offered(faith: faith)) { t in
                        Button { choose(t) } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Text(t.emoji).font(.scaled(24))
                                VStack(alignment: .leading, spacing: 2) {
                                    T(t.title).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                    T(t.blurb).font(.hs(12)).foregroundStyle(HS.textMuted)
                                }
                                Spacer()
                                if locked(t) { Image(systemName: "lock.fill").foregroundStyle(HS.gold) }
                            }
                            .padding(10).background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                        }.buttonStyle(.plain)
                    }
                }
            }
            .padding(24)
        }
        .sheet(item: $paywall) { PlansView(feature: $0) }
    }

    private func locked(_ t: HabitTemplate) -> Bool {
        if t.id == "friend_streak" { return false }
        if t.premium { return !account.canUse(.habitTemplates) }
        return !account.hasAnyPlan
    }
    private func choose(_ t: HabitTemplate) {
        if locked(t) { paywall = t.premium ? .habitTemplates : .createGroup } else { pick = t }
    }
}

struct CircleDetailView: View {
    let circle: HabitCircle
    @EnvironmentObject var store: AppStore
    @ObservedObject private var model = CirclesModel.shared
    @Environment(\.dismiss) private var dismiss
    @State private var names: [String: String] = [:]
    @State private var checkins: [HabitCheckin] = []
    @State private var cheers: [HabitCheer] = []
    @State private var note = ""
    @State private var confirmLeave = false
    @State private var checkInSheet = false
    @ObservedObject private var blocks = BlockList.shared

    private var today: String { AppStore.dayKey() }
    private var me: String { model.uid ?? "" }

    var body: some View { TeenGuard(screen: "CircleDetailView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    D((circle.emoji.isEmpty ? "" : circle.emoji + " ") + circle.name).font(.hs(24, .semibold)).foregroundStyle(HS.text).padding(.top, 58)
                    D(circle.habit).font(.hs(14)).foregroundStyle(HS.textSecondary)
                    HStack(spacing: 10) {
                        stat("\(CircleMath.streak(checkins, members: circle.memberUids.count, today: today))", "Group streak")
                        if let n = CircleMath.dayNumber(circle.startDate, today), circle.days > 0 {
                            stat("\(min(n, circle.days))/\(circle.days)", "Day")
                        }
                        stat("\(Set(checkins.filter { $0.date == today }.map(\.uid)).count)/\(circle.memberUids.count)", "Today")
                    }
                    GlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            if checkins.contains(where: { $0.uid == me && $0.date == today }) {
                                HStack {
                                    T("You checked in today ✓").font(.hs(15, .semibold)).foregroundStyle(HS.body)
                                    Spacer()
                                    Button { Task { if await model.undoCheckIn(circle) { await reload() } } } label: {
                                        T("Undo").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                                    }
                                    .buttonStyle(.plain)
                                }
                            } else {
                                let proof = circle.proofType
                                let met = CircleMath.proofMet(proof)
                                T("YOUR PART TODAY").font(.hs(11, .bold)).foregroundStyle(HS.gold)
                                T(proof.needs).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                                if let pct = CircleMath.progress(proof) {
                                    ProgressView(value: Double(pct), total: 100).tint(HS.body)
                                    T("\(pct)% done").font(.hs(12)).foregroundStyle(HS.textSecondary)
                                }
                                if met == true {
                                    // Already done today — one tap logs it, nothing to go and do.
                                    GoldButton(title: "Check in · verified ✓") { Task { if await model.checkIn(circle, name: store.name, note: note) { note = ""; await reload() } } }
                                } else {
                                    if met == false {
                                        T("Not seen yet today.").font(.hs(12)).foregroundStyle(HS.textMuted)
                                    }
                                    // See what the habit actually is and go do it — tapping opens the real screen
                                    // (or the daily check-in sheet for Gratitude Circle), the same action a circle-
                                    // mate already did, rather than a disconnected honor-system toggle.
                                    if proof == .CHECKIN {
                                        GoldButton(title: CircleMath.openLabel(proof)) { checkInSheet = true }
                                    } else if proof != .MANUAL {
                                        GoldButton(title: CircleMath.openLabel(proof)) { dismiss(); CircleMath.openProof(proof) }
                                    }
                                    if proof != .MANUAL { T("You'll be checked in automatically once it's done.").font(.hs(11)).foregroundStyle(HS.textMuted) }
                                    TextField(tr("A note for the circle (optional)"), text: $note).padding(10).background(RoundedRectangle(cornerRadius: 10).fill(HS.cardFill))
                                    if proof == .MANUAL {
                                        GoldButton(title: "Check in") { Task { if await model.checkIn(circle, name: store.name, note: note) { note = ""; await reload() } } }
                                    } else {
                                        Button { Task { if await model.checkIn(circle, name: store.name, note: note) { note = ""; await reload() } } } label: {
                                            T("I did it outside the app").font(.hs(13, .semibold)).foregroundStyle(HS.text)
                                        }
                                        .buttonStyle(.plain).frame(maxWidth: .infinity).padding(.vertical, 4)
                                    }
                                }
                            }
                        }
                    }
                    // Both of you are doing the same habit (one template = one proof type for the whole circle), so
                    // what's different per member is only whether — and that they really did — today's one thing.
                    if let m = model.message { D(m).font(.hs(12)).foregroundStyle(HS.gold).onTapGesture { model.message = nil } }
                    SectionHeader(title: "Today").padding(.horizontal, -20)
                    ForEach(circle.memberUids.filter { !blocks.isBlocked($0) }, id: \.self) { uid in
                        let done = checkins.first { $0.uid == uid && $0.date == today }
                        let display = names[uid].flatMap { $0.isEmpty ? nil : $0 } ?? tr("A friend")
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                AvatarView(uid: uid, fallback: display.prefix(1).uppercased(), size: 28)
                                D(display).font(.hs(14)).foregroundStyle(HS.text)
                                if uid == circle.ownerUid { T("Leader").font(.hs(10)).foregroundStyle(HS.gold) }
                                Spacer()
                                let got = cheers.filter { $0.toUid == uid }.map(\.emoji).joined()
                                if !got.isEmpty { Text(got).font(.scaled(13)) }
                                if uid != me {
                                    Menu { ForEach(["👏", "🔥", "🙏", "💪", "❤️"], id: \.self) { e in Button(e) { Task { await model.cheer(circle, to: uid, emoji: e, name: store.name); await reload() } } } }
                                    label: { T("Cheer").font(.hs(12, .semibold)).foregroundStyle(HS.peach) }
                                    Menu {
                                        ReportBlockButtons(kind: "habitNote", refPath: reportPath(uid, done),
                                                           authorUid: uid, authorName: display, excerpt: [display, done?.note ?? ""].filter { !$0.isEmpty }.joined(separator: ": "),
                                                           onReported: { model.message = $0 })
                                    } label: { Image(systemName: "ellipsis").font(.scaled(12)).foregroundStyle(HS.textMuted).frame(width: 28, height: 28) }
                                    .accessibilityLabel(tr("More"))
                                }
                            }
                            // Say what they actually did, not just a checkmark — "Sarah prayed today ✓", not "✓".
                            if let done {
                                let who = uid == me ? tr("You") : (names[uid].flatMap { $0.isEmpty ? nil : $0 } ?? tr("They"))
                                D(tr("{0} {1}").replacingOccurrences(of: "{0}", with: who).replacingOccurrences(of: "{1}", with: tr(circle.proofType.didIt)) + (done.verified ? " ✓" : " ✔︎"))
                                    .font(.hs(12)).foregroundStyle(HS.body)
                            } else {
                                D(tr("Hasn't done today's {0} yet").replacingOccurrences(of: "{0}", with: tr(circle.proofType.thing)))
                                    .font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                        }
                        .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                        if let n = done?.note, !n.isEmpty { D("“\(n)”").font(.hs(12)).foregroundStyle(HS.textMuted).padding(.leading, 12) }
                    }
                    ShareLink(item: InviteCode.link(circle.inviteCode), message: Text(tr("Join my HolySteps circle: {0}").replacingOccurrences(of: "{0}", with: circle.name))) {
                        HStack { Image(systemName: "square.and.arrow.up"); D(tr("Invite (code {0})").replacingOccurrences(of: "{0}", with: circle.inviteCode)).font(.hs(14, .semibold)) }
                            .foregroundStyle(HS.gold)
                    }
                    ShowQRButton(code: circle.inviteCode)
                    Button(role: .destructive) { confirmLeave = true } label: { T("Leave circle").font(.hs(13)).foregroundStyle(.red.opacity(0.8)) }
                    Spacer().frame(height: 60)
                }
                .padding(.horizontal, 20)
            }
            .refreshable { await reload() }
        }
        .toolbar(.hidden, for: .navigationBar)
        .hsBackButton()
        .task { await reload() }
        .confirmationDialog(tr("Leave this circle?"), isPresented: $confirmLeave, titleVisibility: .visible) {
            Button(tr("Leave"), role: .destructive) { Task { await model.leave(circle); dismiss() } }
        }
        .sheet(isPresented: $checkInSheet, onDismiss: { Task { await reload() } }) { CheckInSheet() }
    }

    /// What a report about a member points at: today's check-in (with its note) when there is one, else their member entry.
    private func reportPath(_ uid: String, _ done: HabitCheckin?) -> String {
        if let done, !done.path.isEmpty { return done.path }
        return "sg/\(circle.id)/members/\(uid)"
    }

    private func stat(_ v: String, _ label: String) -> some View {
        VStack(spacing: 2) { D(v).font(.hs(20, .semibold)).foregroundStyle(HS.gold); T(label).font(.hs(11)).foregroundStyle(HS.textMuted) }
            .frame(maxWidth: .infinity).padding(.vertical, 10).background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
    }

    private func reload() async {
        async let n = model.members(circle)
        async let c = model.checkins(circle)
        async let h = model.cheers(circle)
        names = await n; checkins = await c; cheers = await h
    }
}
