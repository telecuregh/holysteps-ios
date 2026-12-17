import SwiftUI

/// Android's Reading together (Together.kt ReadingPlans, ReadingGroups screens): friends read the same Bible plan from
/// the same start day, tick off each day, and leave short reflections on it. Up to 50 readers, joined by code. Same
/// Firestore documents and rules as Android.
enum ReadingPlans {
    struct Plan: Identifiable { let id, title, emoji, blurb: String; let days: Int; let books: [String]
        var chapters: [(book: String, ch: Int)] { books.flatMap { b in (1...max(1, ReadingPlans.chapters(b))).map { (b, $0) } } }
    }
    static func chapters(_ book: String) -> Int { Bible.canon.first { $0.name == book }?.chapters ?? 0 }
    private static var ot: [String] { Bible.canon.prefix(39).map(\.name) }
    private static var nt: [String] { Bible.canon.dropFirst(39).map(\.name) }
    static var all: [Plan] { [
        .init(id: "john_21", title: "The Gospel of John", emoji: "✝️", blurb: "One chapter a day for 21 days", days: 21, books: ["John"]),
        .init(id: "mark_16", title: "The Gospel of Mark", emoji: "🦁", blurb: "The fastest Gospel, a chapter a day", days: 16, books: ["Mark"]),
        .init(id: "proverbs_31", title: "Proverbs in a month", emoji: "🦉", blurb: "A chapter of wisdom for each day of the month", days: 31, books: ["Proverbs"]),
        .init(id: "psalms_30", title: "Psalms in 30 days", emoji: "🎶", blurb: "Five psalms a day", days: 30, books: ["Psalms"]),
        .init(id: "romans_16", title: "Romans", emoji: "📜", blurb: "The gospel explained, a chapter a day", days: 16, books: ["Romans"]),
        .init(id: "acts_28", title: "Acts", emoji: "🔥", blurb: "The early church, a chapter a day", days: 28, books: ["Acts"]),
        .init(id: "gospels_30", title: "The four Gospels", emoji: "🕊️", blurb: "Matthew, Mark, Luke and John in 30 days", days: 30, books: ["Matthew", "Mark", "Luke", "John"]),
        .init(id: "nt_90", title: "The New Testament in 90 days", emoji: "📖", blurb: "About three chapters a day", days: 90, books: nt),
        .init(id: "bible_365", title: "The whole Bible in a year", emoji: "🌍", blurb: "About three chapters a day, Genesis to Revelation", days: 365, books: ot + nt),
    ] }
    static func byId(_ id: String) -> Plan? { all.first { $0.id == id } }
    static func readings(_ p: Plan, day: Int) -> [(book: String, ch: Int)] {
        guard (1...p.days).contains(day) else { return [] }
        let a = p.chapters
        return Array(a[((day - 1) * a.count / p.days)..<(day * a.count / p.days)])
    }
    static func label(_ r: [(book: String, ch: Int)]) -> String {
        guard let a = r.first, let b = r.last else { return "" }
        let one = { (c: (book: String, ch: Int)) in "\(c.book == "Psalms" ? "Psalm" : c.book) \(c.ch)" }
        if r.count == 1 { return one(a) }
        return a.book == b.book ? "\(a.book) \(a.ch)–\(b.ch)" : "\(one(a)) – \(one(b))"
    }
    static func dayNumber(start: String) -> Int {
        guard let s = AppStore.date(fromKey: start) else { return 0 }
        let d = CycleLogic.days(s, Date()); return d < 0 ? 0 : d + 1
    }
}

/// Reading groups as sealed groups (CONTRACT 2.1, kind "reading"): the group's name, plan and start day, every reader's
/// name and ticked days, and every reflection are sealed with the group's key, which travels only in the invite.
/// Reflections expire after 90 days. Groups from an earlier version move over the first time a member opens them here.
@MainActor
final class ReadingTogetherModel: ObservableObject {
    @Published private(set) var sealed: [SGGroup] = []
    @Published var waiting: [FSDoc] = []
    @Published var members: [FSDoc] = []
    @Published var notes: [FSDoc] = []
    @Published var loading = true
    @Published var message = ""
    private var noteItems: [String: SGItem] = [:]
    var uid: String? { AccountStore.shared.uid }
    var groups: [FSDoc] { sealed.map(\.doc) }
    static let noteTTL = SGCrypto.days(90)
    static let doneTTL = SGCrypto.days(400)

    private func group(_ d: FSDoc) -> SGGroup? { sealed.first { $0.gid == d.id } }

    func load() async {
        let r = await SG.loadWithMoves(kind: "reading", col: "readingGroups", copy: Self.legacyCopy, mine: { old, uid in
            let notes = (try? await Firestore.query("notes", parent: old.path, filters: [.init(field: "uid", op: "EQUAL", value: .string(uid))], limit: 300)) ?? []
            return notes.map(\.path)
        }, keep: { old, uid, g in
            // This member's own notes stay on the phone and in the sealed group before the plain copies go.
            let notes = (try? await Firestore.query("notes", parent: old.path, filters: [.init(field: "uid", op: "EQUAL", value: .string(uid))], limit: 300)) ?? []
            return await SG.carryOwn(g, channel: ["note"], own: notes.map { n in
                (payload: ["from": uid, "name": n["name"].string, "day": n["day"].int, "text": n["text"].string, "ot": n["createdAt"].int],
                 archive: LegacyArchive.Entry(kind: "readingNote", path: n.path, group: old["name"].string, text: n["text"].string,
                                              at: n["createdAt"].int, ref: String(n["day"].int)))
            }, ttl: Self.noteTTL)
        })
        sealed = r.groups; waiting = r.waiting
        loading = false
    }

    private static func legacyCopy(_ old: FSDoc, _ uid: String) async -> SG.LegacyCopy {
        let mems = (try? await Firestore.query("members", parent: old.path, limit: 60)) ?? []
        let notes = (try? await Firestore.query("notes", parent: old.path, limit: 300)) ?? []
        let me = mems.first { $0.id == uid }
        var c = SG.LegacyCopy(meta: ["name": old["name"].string, "planId": old["planId"].string, "startDate": old["startDate"].string],
                              kind: "reading", prefix: "READ", gate: 1, card: ["name": me?["displayName"].string ?? ""])
        for m in mems where m.id == uid {
            c.states.append((labels: ["done", m.id], payload: ["done": m["done"].array.map { $0.int }], ttl: doneTTL))
        }
        for n in notes {
            c.items.append((channel: ["note"],
                            payload: ["from": n["uid"].string, "name": n["name"].string, "day": n["day"].int, "text": n["text"].string, "ot": n["createdAt"].int],
                            ttl: noteTTL))
        }
        return c
    }

    func create(_ plan: ReadingPlans.Plan, name: String, displayName: String) async {
        let n = String((name.trimmingCharacters(in: .whitespaces).isEmpty ? plan.title : name).prefix(240))
        if let why = ContentFilter.problem(n) ?? ContentFilter.problem(displayName) { message = why; return }
        do {
            let g = try await SG.create(kind: "reading", prefix: "READ", gate: 1,
                                        meta: ["name": n, "planId": plan.id, "startDate": AppStore.dayKey()],
                                        card: ["name": String(displayName.prefix(160))])
            try? await SG.setState(g, labels: ["done", g.ownerUid], payload: ["done": [Int]()], ttl: Self.doneTTL)
        } catch FSError.denied { message = tr("Starting a reading group needs a plan."); return }
        catch { message = error.togetherText(tr("Couldn't start the group. Check your connection and try again.")); return }
        await load()
    }

    func join(_ code: String, displayName: String) async {
        if let why = ContentFilter.problem(displayName) { message = why; return }
        switch await SG.join(code, card: ["name": String(displayName.prefix(160))]) {
        case .joined: break
        case .full: message = tr("Joining a reading group needs a plan."); return
        case .notFound: message = tr("That code wasn't found. Check it and try again."); return
        case .inviteGone: message = tr(SG.inviteGoneText); return
        case .failed(let why): message = why; return
        case .notSealed:
            // An invite from an earlier version: join the old group; it moves to a sealed group on load.
            guard let uid = await AccountStore.shared.ensureUid() else { message = AccountStore.shared.notConnectedMessage; return }
            guard let inv = await InviteCode.resolve(code), inv.type == "readingGroup" else { message = tr("That code wasn't found. Check it and try again."); return }
            do { try await Firestore.commit([.update("readingGroups/\(inv.target)", ["joinCode": .string(InviteCode.clean(code))], unions: ["memberUids": [.string(uid)]])]) }
            catch FSError.denied { message = tr("Joining a reading group needs a plan."); return }
            catch { message = error.togetherText(tr("Couldn't join. Check your connection and try again."), denied: TogetherText.codeRefused); return }
        }
        await load()
    }

    func open(_ d: FSDoc, day: Int) async {
        guard let g0 = group(d) else { return }
        let g = await SG.refresh(g0.gid) ?? g0
        if let i = sealed.firstIndex(where: { $0.gid == g.gid }) { sealed[i] = g }
        let cards = await SG.cards(g)
        let states = await SG.states(g)
        members = g.memberUids.map { u in
            let done = states[SG.stateId(g, ["done", u])]?["done"]?.array ?? []
            return FSDoc(path: "\(g.path)/members/\(u)", fields: ["displayName": .string(cards[u]?["name"]?.string ?? ""), "done": .array(done)])
        }
        // One channel for all notes (CONTRACT: ch = tag("note")); the day is inside the box.
        let items = (await SG.items(g, channel: ["note"], limit: 500)).filter { $0["day"].int == Int64(day) }
        noteItems = Dictionary(uniqueKeysWithValues: items.map { ($0.path, $0) })
        notes = items.map { it in
            FSDoc(path: it.path, fields: ["uid": .string(it.from), "name": .string(cards[it.from]?["name"]?.string ?? it["name"].string),
                                          "day": .int(it["day"].int), "text": .string(it["text"].string), "createdAt": .int(it.time)])
        }
    }

    func myDone(_ g: FSDoc) -> [Int] { members.first { $0.id == uid }?["done"].array.map { Int($0.int) } ?? [] }

    func toggle(_ d: FSDoc, day: Int, displayName: String, days: Int) async {
        guard let uid, let g = group(d) else { return }
        var set = Set(myDone(d)); if set.contains(day) { set.remove(day) } else { set.insert(day) }
        let clean = set.filter { (1...days).contains($0) }.sorted()
        try? await SG.setState(g, labels: ["done", uid], payload: ["done": clean], ttl: Self.doneTTL)
        await open(d, day: day)
    }

    @discardableResult
    func note(_ d: FSDoc, day: Int, text: String, displayName: String) async -> Bool {
        guard let uid, let g = group(d) else { return false }
        let t = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000)); guard !t.isEmpty else { return false }
        if let why = ContentFilter.problem(t) ?? ContentFilter.problem(displayName) { message = why; return false }
        var ok = true
        do {
            try await SG.post(g, channel: ["note"], payload: ["from": uid, "name": String(displayName.prefix(160)), "day": day, "text": t], ttl: Self.noteTTL)
            message = ""
        } catch { message = tr("Couldn't post your reflection."); ok = false }
        await open(d, day: day)
        return ok
    }

    func deleteNote(_ d: FSDoc, _ n: FSDoc, day: Int) async {
        if let g = group(d), let it = noteItems[n.path] { try? await SG.delete(g, it) }
        await open(d, day: day)
    }

    func leave(_ d: FSDoc) async {
        guard let g = group(d) else { return }
        try? await SG.leave(g)
        await load()
    }
}

struct ReadingTogetherView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var m = ReadingTogetherModel()
    @State private var picking = false
    @State private var joining = false
    /// Filled in when this screen was opened from an invite link (JoinInviteView).
    @State private var code = InviteInbox.take("READ")

    var body: some View { TeenGuard(screen: "ReadingTogetherView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    T("📖 READING TOGETHER").font(.hs(12, .bold)).foregroundStyle(HS.goldText)
                    T("Read the Bible with friends").font(.hs(24)).foregroundStyle(HS.text)
                    T("Pick a plan, invite friends with a code, and read the same chapters each day. Tick off your day and share a short reflection.")
                        .font(.hs(13)).foregroundStyle(HS.textSecondary)
                    if m.loading { ProgressView().frame(maxWidth: .infinity) }
                    ForEach(m.waiting) { g in
                        SGWaitingCard(name: g["name"].string)
                    }
                    ForEach(m.groups) { g in
                        let p = ReadingPlans.byId(g["planId"].string)
                        NavigationLink { ReadingGroupView(m: m, group: g).environmentObject(store) } label: {
                            GlassCard {
                                HStack {
                                    D(p?.emoji ?? "📖").font(.scaled(26))
                                    VStack(alignment: .leading) {
                                        D(g["name"].string).font(.hs(15, .bold)).foregroundStyle(HS.text)
                                        D(tr("Day \(min(ReadingPlans.dayNumber(start: g["startDate"].string), p?.days ?? 1)) of \(p?.days ?? 0) · \(g["memberUids"].array.count) readers"))
                                            .font(.hs(12)).foregroundStyle(HS.textMuted)
                                    }
                                    Spacer(); Image(systemName: "chevron.right").foregroundStyle(HS.textMuted)
                                }
                            }
                        }.buttonStyle(.plain)
                    }
                    HStack {
                        Button(tr("Join with code")) { joining = true }.buttonStyle(.bordered)
                        ScanQRButton(label: "Scan") { c in Task { await m.join(c, displayName: store.name) } }
                        GoldButton(title: "Start a reading group") { picking = true }
                    }
                    if !m.message.isEmpty { D(m.message).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                }.padding(20)
            }.refreshable { await m.load() }
        }
        .task { await m.load() }
        .alert(tr("Join a reading group"), isPresented: $joining) {
            TextField("READ-…", text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled()
            Button(tr("Join")) { let c = code; code = ""; Task { await m.join(c, displayName: store.name) } }
            Button(tr("Cancel"), role: .cancel) { code = "" }
        }
        .sheet(isPresented: $picking) {
            NavigationStack {
                List(ReadingPlans.all) { p in
                    Button { picking = false; Task { await m.create(p, name: "", displayName: store.name) } } label: {
                        HStack { D(p.emoji); VStack(alignment: .leading) { T(p.title).font(.hs(15, .semibold)); T(p.blurb).font(.hs(12)).foregroundStyle(.secondary) } }
                    }
                }
                .navigationTitle(tr("Pick a plan"))
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel")) { picking = false } } }
            }
        }
    }
}

private struct ReadingGroupView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject var m: ReadingTogetherModel
    let group: FSDoc
    @Environment(\.dismiss) private var dismiss
    @State private var day = 1
    @State private var text = ""
    @State private var read: (String, Int)?
    @ObservedObject private var blocks = BlockList.shared

    var body: some View {
        let plan = ReadingPlans.byId(group["planId"].string)
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    D(group["name"].string).font(.hs(24)).foregroundStyle(HS.text)
                    HStack {
                        D(group["inviteCode"].string).font(.system(.callout, design: .monospaced)).foregroundStyle(HS.text).textSelection(.enabled)
                        ShareLink(item: group["inviteCode"].string, message: Text(tr("Read the Bible with me on HolySteps. Open Faith, then Reading together, tap \"Join with code\" and enter it.") + "\n" + ShareLinks.text(.invite))) { Image(systemName: "square.and.arrow.up") }
                        ShowQRButton(code: group["inviteCode"].string, label: "QR")
                    }
                    if let plan {
                        Stepper(tr("Day \(day) of \(plan.days)"), value: $day, in: 1...plan.days).font(.hs(14, .semibold))
                        let r = ReadingPlans.readings(plan, day: day)
                        GlassCard {
                            VStack(alignment: .leading, spacing: 8) {
                                D(ReadingPlans.label(r)).font(.hs(17, .bold)).foregroundStyle(HS.text)
                                if let f = r.first { GoldButton(title: "Read it") { read = (f.book, f.ch) } }
                                let done = m.myDone(group).contains(day)
                                Button(done ? tr("✓ Done for today") : tr("Mark this day done")) { Task { await m.toggle(group, day: day, displayName: store.name, days: plan.days) } }
                                    .buttonStyle(.bordered).tint(done ? HS.goldButton : .accentColor)
                            }
                        }
                        T("Readers").font(.hs(13, .bold)).foregroundStyle(HS.textMuted)
                        ForEach(m.members.filter { !blocks.isBlocked($0.id) }) { mem in
                            let n = mem["done"].array.count
                            HStack { D(mem.id == m.uid ? tr("You") : mem["displayName"].string).font(.hs(14)).foregroundStyle(HS.text); Spacer()
                                D(tr("\(n) of \(plan.days) days")).font(.hs(12)).foregroundStyle(HS.textMuted) }
                        }
                        T("Reflections on this day").font(.hs(13, .bold)).foregroundStyle(HS.textMuted)
                        TextField(tr("What stood out to you?"), text: $text, axis: .vertical).lineLimit(2...5).textFieldStyle(.roundedBorder)
                        Button(tr("Share")) { let t = text; Task { if await m.note(group, day: day, text: t, displayName: store.name) { text = "" } } }.buttonStyle(.bordered)
                        if !m.message.isEmpty { D(m.message).font(.hs(12)).foregroundStyle(HS.gold) }
                        ForEach(m.notes.filter { !blocks.isBlocked($0["uid"].string) }) { n in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack { D(n["name"].string).font(.hs(12, .bold)).foregroundStyle(HS.textSecondary); Spacer()
                                    if n["uid"].string == m.uid || group["ownerUid"].string == m.uid { Button(tr("Delete")) { Task { await m.deleteNote(group, n, day: day) } }.font(.hs(11)) }
                                    if n["uid"].string != m.uid {
                                        Menu {
                                            ReportBlockButtons(kind: "readingNote", refPath: "readingGroups/\(group.id)/notes/\(n.id)", authorUid: n["uid"].string,
                                                               authorName: n["name"].string, excerpt: n["text"].string, onReported: { m.message = $0 })
                                        } label: { Image(systemName: "ellipsis").font(.scaled(12)).foregroundStyle(HS.textMuted).frame(width: 28, height: 28) }
                                        .accessibilityLabel(tr("More"))
                                    }
                                }
                                D(n["text"].string).font(.hs(13)).foregroundStyle(HS.text)
                            }.padding(10).background(RoundedRectangle(cornerRadius: 10).fill(HS.text.opacity(0.04)))
                        }
                    }
                    if group["ownerUid"].string != m.uid { Button(tr("Leave this group"), role: .destructive) { Task { await m.leave(group); dismiss() } }.font(.hs(12)) }
                }.padding(20)
            }
        }
        .task {
            day = max(1, min(ReadingPlans.dayNumber(start: group["startDate"].string), plan?.days ?? 1))
            await m.open(group, day: day)
        }
        .onChange(of: day) { _, d in Task { await m.open(group, day: d) } }
        .sheet(item: Binding(get: { read.map { ReadRef(book: $0.0, ch: $0.1) } }, set: { read = $0.map { ($0.book, $0.ch) } })) { r in
            NavigationStack { BibleReaderView(startBook: r.book, startCh: r.ch) }
        }
    }
}

private struct ReadRef: Identifiable { let book: String; let ch: Int; var id: String { "\(book)\(ch)" } }
