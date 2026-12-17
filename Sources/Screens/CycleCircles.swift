import SwiftUI
import CryptoKit

/// Android's Cycle Circles (CycleCirclesScreen.kt): small private support groups (up to 12) joined by invite code, with
/// the same Firestore documents and rules. Posts that mention suicide or self-harm are flagged for the moderator and
/// show crisis help to everyone right away; the circle's moderator can hide or delete posts, and anyone can report one.
enum CircleSafety {
    static let rules = "Circle rules: be kind, keep others' stories private, and share experiences, not medical advice. Members aren't doctors and moderators aren't online all the time, so for anything urgent call your doctor, and in a crisis call your local emergency number or reach out to a crisis line where you live. Don't post names, phone numbers, addresses or photos that could identify anyone."
    static let crisis = "If you or someone here is thinking about suicide or self-harm, or is in danger, call your local emergency number now, or reach out to a crisis line where you live."
    /// The one shared crisis list (CrisisWords), the same as the Testimony Wall, the chats and Android.
    static func needsFlag(_ text: String) -> Bool { CrisisWords.matches(text) }
}

/// [authorUid] is empty on a post made without a name: such a post carries only a per-circle [pseudonym].
/// Sealed circles (Dec 9 2026): the author, name and text are inside the box only members can open; [item] is the
/// sealed document (nil for a legacy post).
struct CirclePost: Identifiable, Equatable {
    let id, authorUid, authorName, text: String; let at: Int64; let flagged, hidden: Bool
    var pseudonym = ""
    var item: SGItem? = nil
    var shownName: String { !pseudonym.isEmpty ? pseudonym : authorName }
}

/// The name this person posts under, without a name, in one circle: "Member" and four characters made from an HMAC of
/// the circle id with a random key that never leaves this phone's Keychain. The same in one circle every time, different
/// in every circle, and nothing on the post (no account id) leads back to the person. Same shape as Android.
enum CirclePseudonym {
    private static let keyName = "circlePseudonymKey"
    private static var key: SymmetricKey {
        if let b = Keychain.get(keyName), let d = Data(base64Encoded: b), d.count == 32 { return SymmetricKey(data: d) }
        let fresh = SymmetricKey(size: .bits256)
        Keychain.set(fresh.withUnsafeBytes { Data($0) }.base64EncodedString(), for: keyName)
        return fresh
    }
    static func forCircle(_ circleId: String) -> String {
        let mac = HMAC<SHA256>.authenticationCode(for: Data("holysteps-circle-pseudonym|\(circleId)".utf8), using: key)
        let alphabet = Array("ABCDEFGHJKMNPQRSTVWXYZ23456789")
        let tag = Array(mac).prefix(4).map { String(alphabet[Int($0) % alphabet.count]) }.joined()
        return "Member \(tag)"
    }
}

/// Cycle Circles as sealed groups (CONTRACT 2.1, kind "cycle"): the circle's name, the members' names and every post
/// are sealed with the circle's key, which travels only in the invite. HolySteps and Google see member ids and
/// ciphertext. Posts expire after 90 days. A circle made by an earlier version moves over the first time a member
/// opens it here (SG.move); that member's own old posts are then deleted from the old circle.
@MainActor
final class CycleCirclesModel: ObservableObject {
    @Published var groups: [SGGroup] = []
    /// Circles from an earlier version that are waiting for a member with the new version to let this phone in.
    @Published var waiting: [FSDoc] = []
    @Published var posts: [CirclePost] = []
    @Published var names: [String: String] = [:]
    @Published var loading = true
    @Published var message = ""
    var uid: String? { AccountStore.shared.uid }
    var circles: [FSDoc] { groups.map(\.doc) }
    static let postTTL = SGCrypto.days(90)
    static let maxMembers = 12

    func group(_ id: String) -> SGGroup? { groups.first { $0.gid == id } }

    func load() async {
        guard let uid = await AccountStore.shared.ensureUid() else { loading = false; return }
        var found = await SG.mine(kind: "cycle")
        var wait: [FSDoc] = []
        let legacy = (try? await Firestore.query("cycleCircles", filters: [.init(field: "memberUids", op: "ARRAY_CONTAINS", value: .string(uid))], limit: 50)) ?? []
        for old in legacy {
            if let moved = UserDefaults.hs.string(forKey: "sgMoved.cycleCircles.\(old.id)"), found.contains(where: { $0.gid == moved }) { continue }
            switch await SG.move(col: "cycleCircles", legacyId: old.id, copy: { await Self.legacyCopy(old, uid: uid) }) {
            case .moved(let g):
                UserDefaults.hs.set(g.gid, forKey: "sgMoved.cycleCircles.\(old.id)")
                if !found.contains(where: { $0.gid == g.gid }) { found.append(g) }
                await deleteMyLegacyPosts(old.id, uid: uid)
            case .waiting: wait.append(old)
            case .failed: break
            }
        }
        groups = found
        waiting = wait
        loading = false
    }

    /// What an earlier version's circle becomes: its name, this member's card and its posts (original times kept).
    private static func legacyCopy(_ old: FSDoc, uid: String) async -> SG.LegacyCopy {
        let docs = (try? await Firestore.query("posts", parent: old.path, orderBy: "createdAt", limit: 300)) ?? []
        let names = old["memberNames"].array.map(\.string), uids = old["memberUids"].array.map(\.string)
        let mine = uids.firstIndex(of: uid).flatMap { names.indices.contains($0) ? names[$0] : nil } ?? ""
        var c = SG.LegacyCopy(meta: ["name": old["name"].string], kind: "cycle", prefix: "CIRCLE", gate: 1, card: ["name": mine])
        for d in docs where !d["hidden"].bool {
            var p: [String: Any] = ["text": d["text"].string, "flagged": d["flagged"].bool, "ot": d["createdAt"].int]
            if d["pseudonym"].string.isEmpty { p["from"] = d["authorUid"].string; p["name"] = d["authorName"].string }
            else { p["pseudonym"] = d["pseudonym"].string }
            c.items.append((channel: ["post"], payload: p, ttl: postTTL))
        }
        return c
    }

    /// This member's own posts in the old circle (named, or without a name through postOwners): deleted once copied.
    private func deleteMyLegacyPosts(_ circle: String, uid: String) async {
        let doneKey = "sgLegacyCleared.cycleCircles.\(circle)"
        guard !UserDefaults.hs.bool(forKey: doneKey) else { return }
        let docs = (try? await Firestore.query("posts", parent: "cycleCircles/\(circle)", limit: 300)) ?? []
        var ok = true
        for d in docs {
            if d["authorUid"].string == uid {
                if (try? await Firestore.commit([.delete(d.path)])) == nil { ok = false }
            } else if !d["pseudonym"].string.isEmpty, let owner = try? await Firestore.get("cycleCircles/\(circle)/postOwners/\(d.id)"), owner["uid"].string == uid {
                if (try? await Firestore.commit([.delete(d.path), .delete(owner.path)])) == nil { ok = false }
            }
        }
        if ok { UserDefaults.hs.set(true, forKey: doneKey) }
    }

    func create(name: String, displayName: String) async -> Bool {
        let n = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        guard !n.isEmpty else { return false }
        if let why = ContentFilter.problem(n) ?? ContentFilter.problem(displayName) { message = why; return false }
        do { _ = try await SG.create(kind: "cycle", prefix: "CIRCLE", gate: 1, meta: ["name": n], card: ["name": String(displayName.prefix(100))]) }
        catch { message = error.togetherText(tr("Couldn't start the circle. Check your connection and try again.")); return false }
        await load(); return true
    }

    func join(code: String, displayName: String) async {
        if let why = ContentFilter.problem(displayName) { message = why; return }
        switch await SG.join(code, card: ["name": String(displayName.prefix(100))]) {
        case .joined(let g):
            if g.memberUids.count > Self.maxMembers { try? await SG.leave(g); message = tr("That circle is full (12 members), or joining it needs a plan."); return }
        case .full: message = tr("That circle is full (12 members), or joining it needs a plan."); return
        case .notFound: message = tr("That code wasn't found. Check it and try again."); return
        case .inviteGone: message = tr(SG.inviteGoneText); return
        case .failed(let why): message = why; return
        case .notSealed: await joinLegacy(code: code, displayName: displayName)
        }
        await load()
    }

    /// An invite from an earlier version: join the old circle (it moves to a sealed circle on the next load).
    private func joinLegacy(code: String, displayName: String) async {
        guard let uid = await AccountStore.shared.ensureUid() else { message = AccountStore.shared.notConnectedMessage; return }
        guard let inv = await InviteCode.resolve(code), inv.type == "cycleCircle" else { message = tr("That code wasn't found. Check it and try again."); return }
        do {
            try await Firestore.commit([.update("cycleCircles/\(inv.target)", ["joinCode": .string(InviteCode.clean(code))],
                                                unions: ["memberUids": [.string(uid)], "memberNames": [.string("")]])])
        } catch FSError.denied { message = tr("That circle is full (12 members), or joining it needs a plan.") }
        catch { message = error.togetherText(tr("Couldn't join. Check your connection and try again."), denied: TogetherText.codeRefused) }
    }

    func loadPosts(_ circle: String) async {
        guard let g = group(circle) else { posts = []; return }
        let fresh = await SG.refresh(circle) ?? g
        if let i = groups.firstIndex(where: { $0.gid == circle }) { groups[i] = fresh }
        let cards = await SG.cards(fresh)
        names = cards.compactMapValues { $0["name"]?.string }
        posts = await SG.items(fresh, channel: ["post"]).map { it in
            CirclePost(id: it.id, authorUid: it.from, authorName: it.from.isEmpty ? "" : (names[it.from] ?? it["name"].string),
                       text: it["text"].string, at: it.time, flagged: it["flagged"].bool, hidden: false,
                       pseudonym: it["pseudonym"].string, item: it)
        }
    }

    func post(_ circle: String, text: String, name: String, anonymous: Bool) async -> Bool {
        guard let uid, let g = group(circle) else { return false }
        let t = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(600))
        guard !t.isEmpty else { return false }
        if let why = ContentFilter.problem(t) ?? (anonymous ? nil : ContentFilter.problem(name)) { message = why; return false }
        // Without a name: only this circle's pseudonym, even inside the sealed box. The author token on this phone
        // (AuthorTokens) is what lets the author delete it; nothing records who wrote it.
        let payload: [String: Any] = anonymous
            ? ["pseudonym": CirclePseudonym.forCircle(circle), "text": t, "flagged": CircleSafety.needsFlag(t)]
            : ["from": uid, "name": String(name.prefix(100)), "text": t, "flagged": CircleSafety.needsFlag(t)]
        do { try await SG.post(g, channel: ["post"], payload: payload, ttl: Self.postTTL) }
        catch { message = error.togetherText(tr("Couldn't post. Check your connection and try again."), denied: tr("Couldn't post in this circle.")); return false }
        await loadPosts(circle); return true
    }

    /// The moderator's "Hide" removes the post for everyone (sealed posts can't be changed, only deleted).
    func moderate(_ circle: String, _ p: CirclePost, hide: Bool) async {
        if hide { await delete(circle, p) }
    }

    func delete(_ circle: String, _ p: CirclePost) async {
        guard let g = group(circle), let it = p.item else { return }
        do { try await SG.delete(g, it) } catch { message = error.togetherText(tr("Couldn't delete it. Check your connection and try again.")) }
        await loadPosts(circle)
    }

    /// A report carries the words the reporter can read (decrypted here) and never the author's account.
    func report(_ circle: String, _ p: CirclePost, reason: String) async {
        guard let uid else { return }
        do {
            try await Firestore.commit([.createStamped("contentReports/\(Firestore.newId())", [
                "reporterUid": .string(uid), "kind": .string("sgItem"), "reason": .string(reason),
                "refPath": .string(p.item?.path ?? ""), "authorUid": .string(""),
                "excerpt": .string(String(p.text.prefix(2000))), "details": .string(""), "status": .string("open")], serverTime: ["createdAt"])])
            message = tr("Thank you. The HolySteps team will look at it.")
        } catch { message = tr("Couldn't send the report. Check your connection and try again.") }
    }

    func leave(_ circle: String) async {
        guard let g = group(circle) else { return }
        do { try await SG.leave(g) } catch { message = error.togetherText(tr("Couldn't leave. Check your connection and try again.")); return }
        await load()
    }
}

struct CycleCirclesView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var m = CycleCirclesModel()
    @State private var joining = false
    @State private var creating = false
    /// Filled in when this screen was opened from an invite link (JoinInviteView).
    @State private var code = InviteInbox.take("CIRCLE")
    @State private var name = ""

    var body: some View { TeenGuard(screen: "CycleCirclesView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T("🌸 CYCLE CIRCLES").font(.hs(12, .bold)).foregroundStyle(HS.readable(0xF472B6))
                    T("Support from women who get it").font(.hs(24)).foregroundStyle(HS.text)
                    T("Small private circles, up to 12 women, by invitation. Share what helps with endometriosis, PCOS, trying to conceive, pregnancy or perimenopause.")
                        .font(.hs(13)).foregroundStyle(HS.textSecondary)
                    if m.loading { ProgressView().frame(maxWidth: .infinity) }
                    if !m.waiting.isEmpty {
                        ForEach(m.waiting) { c in SGWaitingCard(name: c["name"].string) }
                    }
                    ForEach(m.circles) { c in
                        NavigationLink { CircleFeedView(m: m, circle: c).environmentObject(store) } label: {
                            GlassCard {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        D(c["name"].string).font(.hs(15, .bold)).foregroundStyle(HS.text)
                                        D(tr("\(c["memberUids"].array.count) members")).font(.hs(12)).foregroundStyle(HS.textMuted)
                                    }
                                    Spacer(); Image(systemName: "chevron.right").foregroundStyle(HS.textMuted)
                                }
                            }
                        }.buttonStyle(.plain)
                    }
                    HStack {
                        Button(tr("Join with code")) { joining = true }.buttonStyle(.bordered)
                        GoldButton(title: "Start a circle") { creating = true }
                    }
                    ScanQRButton(label: "Scan a circle's QR code") { c in Task { await m.join(code: c, displayName: store.name) } }
                    if !m.message.isEmpty { D(m.message).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                    T(CircleSafety.rules).font(.hs(11)).foregroundStyle(HS.textMuted)
                }.padding(20)
            }.refreshable { await m.load() }
        }
        .task { await m.load() }
        .alert(tr("Join a circle"), isPresented: $joining) {
            TextField("CIRCLE-…", text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled()
            Button(tr("Join")) { let c = code; code = ""; Task { await m.join(code: c, displayName: store.name) } }
            Button(tr("Cancel"), role: .cancel) { code = "" }
        }
        .alert(tr("Start a circle"), isPresented: $creating) {
            TextField(tr("Circle name"), text: $name)
            Button(tr("Start")) { let n = name; name = ""; Task { _ = await m.create(name: n, displayName: store.name) } }
            Button(tr("Cancel"), role: .cancel) { name = "" }
        } message: { T("You'll be its moderator. Share the code with the women you invite.") }
    }
}

private struct CircleFeedView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject var m: CycleCirclesModel
    let circle: FSDoc
    @State private var text = ""
    @State private var anonymous = false
    @State private var reporting: CirclePost?
    /// Crisis words in a post: the private crisis card shows first and nothing is posted unless she chooses to share.
    @State private var crisisHold = false
    @State private var shareAfterCrisis = false
    @ObservedObject private var blocks = BlockList.shared
    @Environment(\.dismiss) private var dismiss
    /// Who to hide when blocked: the account on a named post, or this circle's pseudonym on one without a name.
    private func blockId(_ p: CirclePost) -> String { p.authorUid.isEmpty ? "circle:\(circle.id):\(p.pseudonym)" : p.authorUid }

    private var isMod: Bool { circle["ownerUid"].string == m.uid }

    private func send() {
        let t = text
        Task { if await m.post(circle.id, text: t, name: store.name, anonymous: anonymous) { text = "" } }
    }
    /// Mine: this phone holds the post's author token, or (named) my account wrote it.
    private func mine(_ p: CirclePost) -> Bool {
        if p.item?.mine == true { return true }
        return p.pseudonym.isEmpty && !p.authorUid.isEmpty && p.authorUid == m.uid
    }

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    D(circle["name"].string).font(.hs(22)).foregroundStyle(HS.text)
                    T("🔒 End-to-end encrypted: only members can read this circle. HolySteps can't.")
                        .font(.hs(11)).foregroundStyle(HS.textMuted)
                    if isMod, let inv = m.group(circle.id)?.invite {
                        let code = inv.typed
                        HStack {
                            D(code).font(.system(.callout, design: .monospaced)).foregroundStyle(HS.text).textSelection(.enabled)
                            ShareLink(item: FaithFamilyLinks.invite(inv.url(), via: "group"), message: Text(tr("Join my HolySteps Cycle Circle. Open Cycle, then Cycle Circles, tap \"Join with code\" and enter it.") + "\n" + ShareLinks.text(.invite))) {
                                Image(systemName: "square.and.arrow.up")
                            }
                            ShowQRButton(code: code, label: "QR")
                        }
                    }
                    GlassCard {
                        VStack(alignment: .leading, spacing: 8) {
                            TextField(tr("Share something with the circle"), text: $text, axis: .vertical).lineLimit(2...6)
                                .onChange(of: text) { _, v in if v.count > 600 { text = String(v.prefix(600)) } }
                            Toggle(tr("Post without my name (as \"\(CirclePseudonym.forCircle(circle.id))\")"), isOn: $anonymous).font(.hs(12))
                            if CircleSafety.needsFlag(text) { T(CircleSafety.crisis).font(.hs(12)).foregroundStyle(HS.readable(0xF43F5E)) }
                            GoldButton(title: "Post") { if CircleSafety.needsFlag(text) { crisisHold = true } else { send() } }
                        }
                    }
                    ForEach(m.posts.filter { (!$0.hidden || isMod || mine($0)) && !blocks.isBlocked(blockId($0)) }) { p in
                        GlassCard {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    D(p.shownName.isEmpty ? tr("A member") : p.shownName).font(.hs(12, .bold)).foregroundStyle(HS.textSecondary)
                                    Spacer()
                                    D(Date(timeIntervalSince1970: Double(p.at) / 1000).formatted(.dateTime.month(.abbreviated).day())).font(.hs(10)).foregroundStyle(HS.textMuted)
                                }
                                D(p.hidden ? tr("(Hidden)") + " " + p.text : p.text).font(.hs(13)).foregroundStyle(p.hidden ? HS.textMuted : HS.text)
                                if p.flagged {
                                    // The label is for the moderator only, so the writer isn't shamed; the help note is for everyone.
                                    if isMod { T("⚠️ Flagged for moderator review").font(.hs(10)).foregroundStyle(HS.readable(0xF59E0B)) }
                                    T(CircleSafety.crisis).font(.hs(11)).foregroundStyle(HS.textSecondary)
                                }
                                HStack(spacing: 14) {
                                    if !mine(p) { Button(tr("Report")) { reporting = p } }
                                    if !mine(p) { Button(tr("Block")) { blocks.block(blockId(p), name: p.shownName) } }
                                    if isMod || mine(p) { Button(tr("Delete"), role: .destructive) { Task { await m.delete(circle.id, p) } } }
                                }.font(.hs(11)).foregroundStyle(HS.textMuted)
                            }
                        }
                    }
                    if !m.message.isEmpty { D(m.message).font(.hs(12)).foregroundStyle(HS.textSecondary) }
                    T(CircleSafety.rules).font(.hs(10)).foregroundStyle(HS.textMuted)
                    Button(tr("Leave this circle"), role: .destructive) { Task { await m.leave(circle.id); dismiss() } }
                        .font(.hs(12)).frame(maxWidth: .infinity)
                }.padding(20)
            }.refreshable { await m.loadPosts(circle.id) }
        }
        .task { await m.loadPosts(circle.id) }
        .sheet(isPresented: $crisisHold, onDismiss: { if shareAfterCrisis { shareAfterCrisis = false; send() } }) {
            CommunityCrisisSheet { shareAfterCrisis = true }
        }
        .confirmationDialog(tr("Report this post"), isPresented: Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } }), titleVisibility: .visible) {
            ForEach([("selfharm", "Someone may be in danger"), ("harassment", "Bullying or harassment"), ("advice", "Harmful medical advice"),
                     ("sexual", "Sexual content"), ("hate", "Hate"), ("spam", "Spam"), ("other", "Something else")], id: \.0) { r in
                Button(tr(r.1)) { if let p = reporting { Task { await m.report(circle.id, p, reason: r.0) } }; reporting = nil }
            }
        } message: { T("It goes to the HolySteps team and the circle's moderator can remove it. They aren't told who reported it.") }
    }
}
