import SwiftUI

/// The Testimony & Prayer Wall, live from Firestore (`testimonies`), shared with Android. Reading is free; posting,
/// praying along and commenting come with any plan (firestore.rules hasAnyPlan).
///
/// Subpoena-free (Dec 9 2026, CONTRACT 2.5): nothing on the server says who wrote a post or who prays for it. A post
/// carries `ah`, the hash of a random author token that stays on the author's phone (AuthorTokens); deleting or editing
/// proves the token in the same batch (`wallAuth`). The "praying" list is kept on this phone only, and the count
/// changes with no record of who. Posts expire after 90 days. Posts and comments from earlier versions are adopted
/// once: their owner records (testimonyOwners, commentOwners) and praying records are deleted.
struct WallPost: Identifiable, Equatable {
    let id: String
    var authorKey, authorName, type, text, answeredNote: String
    var anonymous, answered, flagged: Bool
    var createdAt, prayingCount, commentCount, reportCount: Int64
    var ah = ""
    var ev: Int64 = 0
    var exp: Int64 = 0
    /// What Block hides: the old wall key, or (v2 posts have none) the post itself.
    var hideKey: String { authorKey.isEmpty ? "post:" + id : authorKey }

    init(_ d: FSDoc) {
        id = d.id
        ah = d["ah"].string; ev = d["ev"].int; exp = d["exp"].int
        authorKey = d["authorKey"].string; authorName = d["authorName"].string; type = d["type"].string
        text = d["text"].string; answeredNote = d["answeredNote"].string
        anonymous = d["anonymous"].bool; answered = d["answered"].bool; flagged = d["flagged"].bool
        createdAt = d["createdAt"].int; prayingCount = d["prayingCount"].int
        commentCount = d["commentCount"].int; reportCount = d["reportCount"].int
    }
    var who: String { anonymous ? tr("Anonymous") : (authorName.isEmpty ? tr("A believer") : authorName) }
    var date: Date { Date(timeIntervalSince1970: Double(createdAt) / 1000) }
}

struct WallComment: Identifiable {
    let id: String
    let authorKey, who, text: String
    let createdAt: Int64
    var ah = ""
    /// What Block hides: the old wall key, or (v2 comments have none) the comment itself.
    var hideKey: String { authorKey.isEmpty ? "comment:" + id : authorKey }
}

enum WallType: String, CaseIterable, Identifiable {
    case TESTIMONY, PRAYER_REQUEST, DISCUSSION
    var id: String { rawValue }
    var label: String { switch self { case .TESTIMONY: "🎉 Testimony"; case .PRAYER_REQUEST: "🙏 Prayer Request"; case .DISCUSSION: "💬 Today's question" } }
}

enum DailyQuestion {
    static let all = [
        "Where did you see God at work this week?", "What verse has carried you through a hard time?",
        "What are you thankful for today?", "Who taught you to pray, and what did they teach you?",
        "What is one prayer God answered in a way you didn't expect?", "What helps you rest in God when you're anxious?",
        "Which Bible story speaks to your life right now?", "How do you make time with God in a busy day?",
        "What does forgiveness look like for you this season?", "What song draws you closer to God?",
        "Who could you encourage today, and how?", "What is God teaching you through waiting?",
        "What is one small act of kindness that changed your day?", "How has your faith grown this year?",
    ]
    static func dayOf(_ ms: Int64) -> Int { Int(ms / 86_400_000) }
    static func forDay(_ day: Int) -> String { all[((day % all.count) + all.count) % all.count] }
    static var today: String { forDay(dayOf(Firestore.nowMs)) }
    static func isToday(_ ms: Int64) -> Bool { dayOf(ms) == dayOf(Firestore.nowMs) }
}

@MainActor
final class WallModel: ObservableObject {
    static let shared = WallModel()
    /// Local-only: Prayer Wall posts are kept 7 days at most (the relay's limit; consent B4 v2 says so).
    nonisolated static let postTTL = SGCrypto.days(7)
    static let prayingKey = "wallPraying"
    @Published private(set) var posts: [WallPost] = []
    @Published private(set) var loading = true
    @Published private(set) var failed = false
    @Published private(set) var mine: Set<String> = []
    /// The posts this person prays for: on this phone only (and in the encrypted backup).
    @Published private(set) var praying: Set<String> = Set(UserDefaults.hs.stringArray(forKey: WallModel.prayingKey) ?? []) {
        didSet { UserDefaults.hs.set(Array(praying), forKey: Self.prayingKey) }
    }
    @Published var hidden: Set<String> = Set(UserDefaults.hs.stringArray(forKey: "wallHidden") ?? []) {
        didSet { UserDefaults.hs.set(Array(hidden), forKey: "wallHidden") }
    }
    @Published var message: String?
    /// Older posts this account still owns through testimonyOwners (until adopted).
    private var legacyMine: Set<String> = []

    private var uid: String? { AccountStore.shared.uid }

    static func path(_ postId: String) -> String { "testimonies/\(postId)" }
    static func commentPath(_ postId: String, _ cid: String) -> String { "testimonies/\(postId)/comments/\(cid)" }

    func load() async {
        do {
            let docs = try await Firestore.query("testimonies", orderBy: "createdAt", limit: 100)
            posts = docs.filter { !SGCrypto.expired($0) }.map(WallPost.init)
            failed = false
            if uid != nil { await adoptLegacy() }
            mine = Set(posts.filter { AuthorTokens.isMine(path: Self.path($0.id), ah: $0.ah) }.map(\.id)).union(legacyMine)
        } catch { failed = posts.isEmpty }
        loading = false
    }

    /// Once: takes over this account's posts and comments from earlier versions (an author token replaces the owner
    /// record, which is deleted) and brings the praying list down to the phone (the server records are deleted).
    private func adoptLegacy() async {
        guard let uid, !UserDefaults.hs.bool(forKey: "wallAdopted.v2.\(uid)") else { return }
        var ok = true
        let now = Firestore.nowMs, exp = FSValue.timestamp(Firestore.expMs(Self.postTTL, from: now))
        let owners = (try? await Firestore.query("testimonyOwners", filters: [.init(field: "uid", op: "EQUAL", value: .string(uid))], limit: 500))
        if owners == nil { ok = false }
        var postExp: [String: Int64] = [:]
        for o in owners ?? [] {
            let path = Self.path(o.id), t = AuthorTokens.make(for: path)
            do {
                try await Firestore.commit([.update(path, ["v": .int(2), "ah": .string(t.ah), "exp": exp], deleting: ["authorKey"]), .delete(o.path)])
                postExp[o.id] = Firestore.expMs(Self.postTTL, from: now)
            } catch FSError.failed(404) {
                try? await Firestore.commit([.delete(o.path)])   // the post is already gone
                AuthorTokens.forget(path)
            } catch { AuthorTokens.forget(path); ok = false; legacyMine.insert(o.id) }
        }
        let cOwners = (try? await Firestore.query("commentOwners", filters: [.init(field: "uid", op: "EQUAL", value: .string(uid))], limit: 500))
        if cOwners == nil { ok = false }
        for o in cOwners ?? [] {
            let postId = o["postId"].string
            guard !postId.isEmpty else { try? await Firestore.commit([.delete(o.path)]); continue }
            let path = Self.commentPath(postId, o.id), t = AuthorTokens.make(for: path)
            var pe = postExp[postId] ?? 0
            if pe == 0 { pe = (try? await Firestore.get(Self.path(postId)))?["exp"].int ?? 0 }
            let cExp = pe > 0 ? min(pe + 86_400_000, Firestore.expMs(Self.postTTL, from: now)) : Firestore.expMs(Self.postTTL, from: now)
            do { try await Firestore.commit([.update(path, ["v": .int(2), "ah": .string(t.ah), "exp": .timestamp(cExp)], deleting: ["authorKey"]), .delete(o.path)]) }
            catch { AuthorTokens.forget(path); if (try? await Firestore.get(path)) == nil { try? await Firestore.commit([.delete(o.path)]) } else { ok = false } }
        }
        if let prayed = try? await Firestore.query("posts", parent: "testimonyPraying/\(uid)", limit: 500) {
            praying.formUnion(prayed.map(\.id))
            for d in prayed { if (try? await Firestore.commit([.delete(d.path)])) == nil { ok = false } }
        } else { ok = false }
        if ok { UserDefaults.hs.set(true, forKey: "wallAdopted.v2.\(uid)") }
    }

    func visible(_ filter: Int) -> [WallPost] {
        posts.filter { p in
            !hidden.contains(p.hideKey) && (mine.contains(p.id) || p.reportCount < 3) && {
                switch filter {
                case 1: p.type == "DISCUSSION" && DailyQuestion.isToday(p.createdAt)
                case 2: p.type == "TESTIMONY"
                case 3: p.type == "PRAYER_REQUEST"
                case 4: mine.contains(p.id)
                default: true
                }
            }()
        }
    }

    func post(type: WallType, text: String, anonymous: Bool, name: String) async -> Bool {
        guard uid != nil else { message = tr("Couldn't reach HolySteps. Try again in a moment."); return false }
        let t = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(600))
        guard !t.isEmpty else { return false }
        if let why = ContentFilter.problem(t) ?? (anonymous ? nil : ContentFilter.problem(name)) { message = why; return false }
        let id = Firestore.newId(), now = Firestore.nowMs
        // Every post type is checked with the one shared crisis list; a flagged post reaches the moderation queue,
        // shows the support note, and earns no points or celebration.
        let flagged = CrisisWords.matches(t)
        let token = AuthorTokens.make(for: Self.path(id))
        let fields = Self.postFields(ah: token.ah, name: name, anonymous: anonymous, type: type, text: t, flagged: flagged, now: now)
        do {
            try await Firestore.commit([.set(Self.path(id), fields, mustNotExist: true)])
            await load(); return true
        } catch { AuthorTokens.forget(Self.path(id)); message = error.wallText; return false }
    }

    /// A v2 post (CONTRACT 2.5): the author's token hash, never an account id or wall key.
    nonisolated static func postFields(ah: String, name: String, anonymous: Bool, type: WallType, text: String, flagged: Bool,
                                       now: Int64) -> [String: FSValue] {
        ["v": .int(2), "ah": .string(ah), "authorName": .string(anonymous ? "" : String(name.prefix(100))),
         "anonymous": .bool(anonymous), "type": .string(type.rawValue), "text": .string(text), "createdAt": .int(now),
         "exp": .timestamp(Firestore.expMs(postTTL, from: now)),
         "prayingCount": .int(0), "commentCount": .int(0), "lastCommentId": .string(""),
         "flagged": .bool(flagged), "answered": .bool(false), "answeredNote": .string(""), "ev": .int(0)]
    }

    func togglePraying(_ p: WallPost) async {
        let on = praying.contains(p.id)
        // Show it at once; only the count changes on the server, with no record of who.
        if on { praying.remove(p.id) } else { praying.insert(p.id) }
        if let i = posts.firstIndex(of: p) { posts[i].prayingCount = max(0, posts[i].prayingCount + (on ? -1 : 1)) }
        if on && p.prayingCount <= 0 { return }   // never below zero
        do {
            try await Firestore.commit([.update(Self.path(p.id), [:], increments: ["prayingCount": on ? -1 : 1])])
            if !on { PrayerNudge.prayedOnWall() }
        } catch { message = error.wallText; await load() }
    }

    func delete(_ p: WallPost) async {
        let path = Self.path(p.id)
        if let t = AuthorTokens.token(for: path), SGCrypto.authorHash(t) == p.ah {
            do {
                try await Firestore.commit([.set("wallAuth/\(p.id)/p/d", ["t": .string(t)], mustNotExist: true), .delete(path)])
                AuthorTokens.forget(path)
            } catch { message = error.wallText }
        } else {
            // An older post still owned through testimonyOwners (adoption not finished).
            do { try await Firestore.commit([.delete(path), .delete("testimonyOwners/\(p.id)")]) } catch { message = error.wallText }
        }
        await load()
    }

    func markAnswered(_ p: WallPost, note: String) async {
        if let why = ContentFilter.problem(note) { message = why; return }
        let path = Self.path(p.id)
        let fields: [String: FSValue] = ["answered": .bool(true), "answeredNote": .string(String(note.prefix(300)))]
        do {
            if let t = AuthorTokens.token(for: path), SGCrypto.authorHash(t) == p.ah {
                let ev = p.ev + 1
                var f = fields; f["ev"] = .int(ev)
                try await Firestore.commit([.update(path, f), .set("wallAuth/\(p.id)/p/\(ev)", ["t": .string(t)], mustNotExist: true)])
            } else {
                try await Firestore.commit([.update(path, fields)])
            }
        } catch { message = error.wallText }
        await load()
    }

    /// A report goes to the moderation queue only; nothing records which account reported which post.
    func report(_ p: WallPost) async {
        _ = await ContentReports.send(kind: "testimony", refPath: Self.path(p.id), authorUid: "", excerpt: p.text)
        message = tr("Thanks. The HolySteps team will look at it.")
        await load()
    }

    // MARK: Comments

    func comments(_ postId: String) async -> [WallComment] {
        let docs = (try? await Firestore.query("comments", parent: Self.path(postId), orderBy: "createdAt", descending: false, limit: 200)) ?? []
        return docs.filter { !SGCrypto.expired($0) }.map { d in
            let anon = d["anonymous"].bool, name = d["authorName"].string
            return WallComment(id: d.id, authorKey: d["authorKey"].string,
                               who: anon ? tr("Anonymous") : (name.isEmpty ? tr("A believer") : name), text: d["text"].string,
                               createdAt: d["createdAt"].int, ah: d["ah"].string)
        }
    }

    /// The comments on [postId] this phone wrote (its author tokens), plus older ones still owned through commentOwners.
    func myComments(_ postId: String) async -> Set<String> {
        let list = await comments(postId)
        var out = Set(list.filter { AuthorTokens.isMine(path: Self.commentPath(postId, $0.id), ah: $0.ah) }.map(\.id))
        if let uid, !UserDefaults.hs.bool(forKey: "wallAdopted.v2.\(uid)") {
            let d = (try? await Firestore.query("commentOwners", filters: [.init(field: "uid", op: "EQUAL", value: .string(uid)),
                                                                           .init(field: "postId", op: "EQUAL", value: .string(postId))], limit: 200)) ?? []
            out.formUnion(d.map(\.id))
        }
        return out
    }

    func addComment(_ postId: String, text: String, anonymous: Bool, name: String) async -> Bool {
        guard uid != nil else { return false }
        let t = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        guard !t.isEmpty else { return false }
        if let why = ContentFilter.problem(t) ?? (anonymous ? nil : ContentFilter.problem(name)) { message = why; return false }
        let cid = Firestore.newId(), now = Firestore.nowMs, path = Self.commentPath(postId, cid)
        let postExp = posts.first { $0.id == postId }?.exp ?? 0
        let cExp = postExp > 0 ? min(postExp + 86_400_000, Firestore.expMs(Self.postTTL, from: now)) : Firestore.expMs(Self.postTTL, from: now)
        let token = AuthorTokens.make(for: path)
        do {
            try await Firestore.commit([
                .set(path, ["v": .int(2), "ah": .string(token.ah),
                     "authorName": .string(anonymous ? "" : String(name.prefix(100))), "anonymous": .bool(anonymous),
                     "text": .string(t), "createdAt": .int(now), "flagged": .bool(CrisisWords.matches(t)), "exp": .timestamp(cExp)], mustNotExist: true),
                .update(Self.path(postId), ["lastCommentId": .string(cid)], increments: ["commentCount": 1]),
            ])
            if let i = posts.firstIndex(where: { $0.id == postId }) { posts[i].commentCount += 1 }
            return true
        } catch { AuthorTokens.forget(path); message = error.wallText; return false }
    }

    func deleteComment(_ postId: String, _ cid: String, mineComment: Bool) async {
        let path = Self.commentPath(postId, cid)
        var w: [FSWrite] = []
        if let t = AuthorTokens.token(for: path) {
            w.append(.set("wallAuth/\(postId)/c/\(cid)", ["t": .string(t)], mustNotExist: true))
        }
        w.append(.delete(path))
        if mineComment && AuthorTokens.token(for: path) == nil { w.append(.delete("commentOwners/\(cid)")) }
        w.append(.update(Self.path(postId), ["lastCommentId": .string(cid)], increments: ["commentCount": -1]))
        do {
            try await Firestore.commit(w)
            AuthorTokens.forget(path)
            if let i = posts.firstIndex(where: { $0.id == postId }) { posts[i].commentCount -= 1 }
        } catch { message = error.wallText }
    }
}

/// Prayer points for praying along on the wall (once a day counts).
enum PrayerNudge {
    static func prayedOnWall() {
        let k = "wallPrayed-" + AppStore.dayKey()
        if !UserDefaults.hs.bool(forKey: k) { UserDefaults.hs.set(true, forKey: k); Points.award(5) }
    }
}

extension Error {
    var wallText: String {
        switch self as? FSError {
        case .denied: tr("Posting, praying along and comments require adult confirmation and a plan.")
        case .notSignedIn: tr("Couldn't reach HolySteps. Try again in a moment.")
        default: tr("Couldn't connect — check your internet connection.")
        }
    }
}

struct PrayerWallView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var wall = WallModel.shared
    @ObservedObject private var account = AccountStore.shared
    @State private var filter = 0
    @State private var composing: WallType?
    @State private var open: WallPost?
    @State private var answering: WallPost?
    @State private var paywall = false
    @State private var adultGate = false
    @State private var blocking: WallPost?

    var body: some View { TeenGuard(screen: "PrayerWallView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    T("🕊️ TESTIMONY & PRAYER WALL").font(.hs(11, .semibold)).tracking(0.8).foregroundStyle(HS.gold)
                    T("Share what God is doing").font(.hs(17, .semibold)).foregroundStyle(HS.text)
                }
                Spacer()
                Button { compose(.TESTIMONY) } label: {
                    T("+ Share").font(.hs(13, .semibold)).foregroundStyle(HS.onGold).padding(.horizontal, 14).padding(.vertical, 8).background(GoldSatin(shape: Capsule()))
                }
            }
            .padding(.horizontal, 20)

            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    T("💬 TODAY'S QUESTION").font(.hs(11, .semibold)).tracking(1).foregroundStyle(HS.peach)
                    T(DailyQuestion.today).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    HStack {
                        let n = wall.posts.filter { $0.type == "DISCUSSION" && DailyQuestion.isToday($0.createdAt) }.count
                        if n > 0 { D(tr("{0} answers").replacingOccurrences(of: "{0}", with: "\(n)")).font(.hs(12)).foregroundStyle(HS.textMuted) }
                        Spacer()
                        Button { compose(.DISCUSSION) } label: {
                            T("Answer").font(.hs(13, .semibold)).foregroundStyle(HS.onGold).padding(.horizontal, 14).padding(.vertical, 7).background(GoldSatin(shape: Capsule()))
                        }
                    }
                }
            }
            .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(["All", "Today's question", "Testimonies", "Prayer Requests", "Mine"].enumerated()), id: \.offset) { i, f in
                        Button { filter = i } label: {
                            T(f).font(.hs(13, .semibold)).foregroundStyle(filter == i ? HS.onGold : HS.textSecondary)
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(Capsule().fill(filter == i ? HS.goldFill : AnyShapeStyle(HS.overlay(0.06))))
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 20)
            }

            if let m = wall.message {
                D(m).font(.hs(12)).foregroundStyle(HS.gold).padding(.horizontal, 20)
                    .onTapGesture { wall.message = nil }
            }

            let list = wall.visible(filter)
            if wall.loading && wall.posts.isEmpty {
                ProgressView().tint(HS.gold).padding(30)
            } else if wall.failed {
                VStack(spacing: 8) {
                    T("Couldn't connect — check your internet connection.").font(.hs(13)).foregroundStyle(HS.textMuted)
                    Button { Task { await wall.load() } } label: { T("Try again").font(.hs(13, .semibold)).foregroundStyle(HS.gold) }
                }.padding(30)
            } else if list.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "bubble.left.and.bubble.right").font(.scaled(38, weight: .light)).foregroundStyle(HS.gold).accessibilityHidden(true)
                    T("No posts yet").font(.hs(16, .semibold)).foregroundStyle(HS.text)
                    T("Be the first to share a testimony or a prayer request.").font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
                }.padding(30)
            } else {
                ForEach(list) { card($0) }
            }
        }
        .task {
            await wall.load()
            if AdultCommunityAccess.confirmed { await ProfileSync.run(store: store, force: true) }
        }
        .refreshable { await wall.load() }
        .sheet(item: $composing) { t in ComposeWallSheet(type: t) }
        .sheet(item: $open) { p in WallCommentsSheet(post: p) }
        .sheet(item: $answering) { p in WallAnsweredSheet(post: p) }
        .sheet(isPresented: $paywall) { PlansView(feature: .createGroup) }
        .sheet(isPresented: $adultGate) { AdultCommunityAgeSheet().environmentObject(store) }
        .alert(tr("Block this person?"), isPresented: Binding(get: { blocking != nil }, set: { if !$0 { blocking = nil } })) {
            Button(tr("Block"), role: .destructive) { if let b = blocking { wall.hidden.insert(b.hideKey) }; blocking = nil }
            Button(tr("Cancel"), role: .cancel) { blocking = nil }
        } message: { T("You won't see their posts or comments anymore. They aren't told.") }
    }

    /// Opens for everyone: crisis words get the private crisis card before any plan check (ComposeWallSheet).
    private func compose(_ t: WallType) {
        if AdultCommunityAccess.confirmed { composing = t } else { adultGate = true }
    }

    private func card(_ p: WallPost) -> some View {
        let isMine = wall.mine.contains(p.id), praying = wall.praying.contains(p.id)
        return GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Circle().fill(LinearGradient(colors: [HS.peach.opacity(0.6), HS.faith.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 32, height: 32)
                        .overlay(Text(String(p.who.prefix(1))).font(.hs(13, .semibold)).foregroundStyle(.white))
                    VStack(alignment: .leading, spacing: 1) {
                        D(p.who).font(.hs(13, .semibold)).foregroundStyle(HS.text)
                        D(tr(WallType(rawValue: p.type)?.label ?? "")).font(.hs(10)).foregroundStyle(HS.textMuted)
                    }
                    Spacer()
                    D(p.date.formatted(.relative(presentation: .named).locale(I18n.shared.locale))).font(.hs(11)).foregroundStyle(HS.textMuted)
                    Menu {
                        if isMine {
                            Button(tr("Delete"), role: .destructive) { Task { await wall.delete(p) } }
                        } else {
                            Button(tr("Report")) { Task { await wall.report(p) } }
                            Button(tr("Block this person")) { blocking = p }
                        }
                    } label: { Image(systemName: "ellipsis").foregroundStyle(HS.textMuted).frame(width: 28, height: 28) }
                    .accessibilityLabel(tr("More options"))
                }
                if p.type == "DISCUSSION" {
                    D("Q: " + tr(DailyQuestion.forDay(DailyQuestion.dayOf(p.createdAt)))).font(.hs(12, .semibold)).foregroundStyle(HS.gold)
                }
                D(p.text).font(.hs(14)).foregroundStyle(HS.text).lineSpacing(4)
                if p.answered {
                    VStack(alignment: .leading, spacing: 2) {
                        T("🙌 Answered").font(.hs(11, .semibold)).foregroundStyle(HS.body)
                        if !p.answeredNote.isEmpty { D(p.answeredNote).font(.hs(13)).foregroundStyle(HS.text) }
                    }
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10).fill(HS.body.opacity(0.1)))
                }
                if p.flagged {
                    T("If you're going through something heavy right now, please also talk to someone today: a friend, a pastor, or a counselor. If you're in danger, call your local emergency number, or reach out to a crisis line where you live.")
                        .font(.hs(11)).foregroundStyle(HS.text).padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.12)))
                }
                HStack(spacing: 10) {
                    Button {
                        if !AdultCommunityAccess.confirmed { adultGate = true }
                        else if account.hasAnyPlan { Task { await wall.togglePraying(p) } }
                        else { paywall = true }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: praying ? "heart.fill" : "heart").font(.scaled(13))
                            T(praying ? "Praying" : "Pray").font(.hs(13, .semibold))
                            if p.prayingCount > 0 { D("\(p.prayingCount)").font(.hs(12)) }
                        }
                        .foregroundStyle(praying ? HS.peach : HS.textMuted)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(praying ? HS.peach.opacity(0.12) : HS.overlay(0.06)))
                    }.buttonStyle(.plain)
                    Button { open = p } label: {
                        HStack(spacing: 4) { Image(systemName: "bubble.left").accessibilityHidden(true); D(p.commentCount > 0 ? "\(p.commentCount)" : tr("Comment")).font(.hs(12)) }
                            .foregroundStyle(HS.textMuted)
                    }.buttonStyle(.plain)
                    Spacer()
                    if isMine && p.type == "PRAYER_REQUEST" && !p.answered {
                        Button { if AdultCommunityAccess.confirmed { answering = p } else { adultGate = true } } label: { T("Mark answered").font(.hs(11, .semibold)).foregroundStyle(HS.body) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 20)
    }
}

private struct ComposeWallSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State var type: WallType
    @State private var text = ""
    @State private var anonymous = false
    @State private var sending = false
    @State private var crisisHold = false
    @State private var shareAfterCrisis = false
    @State private var plans = false
    @State private var adultGate = false
    @ObservedObject private var account = AccountStore.shared

    var body: some View {
        HSSheet(title: type == .DISCUSSION ? "Today's question" : "Share with the community") {
            VStack(alignment: .leading, spacing: 14) {
                if type == .DISCUSSION {
                    T(DailyQuestion.today).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                } else {
                    Picker("", selection: $type) {
                        T("🎉 Testimony").tag(WallType.TESTIMONY)
                        T("🙏 Prayer Request").tag(WallType.PRAYER_REQUEST)
                    }.pickerStyle(.segmented)
                }
                TextEditor(text: $text).font(.hs(14)).frame(minHeight: 120, maxHeight: 220).padding(10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                    .onChange(of: text) { _, t in if t.count > 600 { text = String(t.prefix(600)) } }
                D("\(text.count)/600").font(.hs(10)).foregroundStyle(HS.textMuted).frame(maxWidth: .infinity, alignment: .trailing)
                Toggle(isOn: $anonymous) { T("Post anonymously").font(.hs(13)).foregroundStyle(HS.textSecondary) }.tint(HS.gold)
                GoldButton(title: "Share") {
                    // Crisis help comes first, before any plan check, for free and paid users alike.
                    if CrisisWords.matches(text) { crisisHold = true } else { submit() }
                }
                .disabled(sending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if !account.hasAnyPlan { T("Posting, praying along and comments come with any plan.").font(.hs(12)).foregroundStyle(HS.textMuted) }
                if let m = WallModel.shared.message { D(m).font(.hs(12)).foregroundStyle(HS.gold) }
            }
            .padding(24)
        }
        .sheet(isPresented: $crisisHold, onDismiss: { if shareAfterCrisis { shareAfterCrisis = false; submit() } }) {
            CommunityCrisisSheet { shareAfterCrisis = true }
        }
        .sheet(isPresented: $plans) { PlansView(feature: .createGroup) }
        .sheet(isPresented: $adultGate) { AdultCommunityAgeSheet().environmentObject(store) }
        .sheet(isPresented: $wallConsent) {
            let t = Consents.prayerWallTexts(spanish: I18n.shared.spanish)
            ScrollView {
                ConsentCard(title: t.title, lines: t.body, yes: t.yes, no: t.no,
                            onYes: { Consents.set(Consents.prayerWallKey, true); wallConsent = false; submit() },
                            onNo: { Consents.set(Consents.prayerWallKey, false); wallConsent = false })
            }
        }
    }
    @State private var wallConsent = false

    private func submit() {
        guard AdultCommunityAccess.confirmed else { adultGate = true; return }
        guard account.hasAnyPlan else { plans = true; return }
        // The first post asks once (B4 v2): the wall is public and not end-to-end encrypted.
        guard Consents.decision(Consents.prayerWallKey) == true || ProcessInfo.processInfo.arguments.contains("-uiTestAcceptLegal") else {
            wallConsent = true; return
        }
        sending = true
        Task {
            if await WallModel.shared.post(type: type, text: text, anonymous: anonymous, name: store.name) { dismiss() }
            sending = false
        }
    }
}

private struct WallAnsweredSheet: View {
    let post: WallPost
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    var body: some View {
        HSSheet(title: "Mark as answered 🙌") {
            VStack(alignment: .leading, spacing: 12) {
                T("Want to share how God answered this? (optional)").font(.hs(13)).foregroundStyle(HS.textMuted)
                TextEditor(text: $note).font(.hs(14)).frame(minHeight: 90).padding(10).background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                GoldButton(title: "Mark answered") { Task { await WallModel.shared.markAnswered(post, note: note); dismiss() } }
            }.padding(24)
        }
        .presentationDetents([.medium])
    }
}

private struct WallCommentsSheet: View {
    let post: WallPost
    @EnvironmentObject var store: AppStore
    @ObservedObject private var account = AccountStore.shared
    @ObservedObject private var wall = WallModel.shared
    @State private var comments: [WallComment] = []
    @State private var mineIds: Set<String> = []
    @State private var draft = ""
    @State private var anonymous = false
    @State private var loading = true
    @State private var crisisHold = false
    @State private var shareAfterCrisis = false
    @State private var plans = false
    @State private var adultGate = false

    var body: some View {
        HSSheet(title: "Comments") {
            VStack(alignment: .leading, spacing: 12) {
                D(post.text).font(.hs(14)).foregroundStyle(HS.textSecondary).lineLimit(4)
                if loading { ProgressView().tint(HS.gold) }
                else if comments.filter({ !wall.hidden.contains($0.hideKey) }).isEmpty {
                    T("No comments yet.").font(.hs(12)).foregroundStyle(HS.textMuted).padding(.vertical, 12)
                }
                ForEach(comments.filter { !wall.hidden.contains($0.hideKey) }) { c in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            D(c.who).font(.hs(12, .semibold)).foregroundStyle(HS.text)
                            Spacer()
                            if mineIds.contains(c.id) || wall.mine.contains(post.id) {
                                Button { Task { await wall.deleteComment(post.id, c.id, mineComment: mineIds.contains(c.id)); await reload() } } label: {
                                    Image(systemName: "trash").font(.scaled(12)).foregroundStyle(HS.textMuted)
                                }
                            }
                            if !mineIds.contains(c.id) {
                                Menu {
                                    // The comment's author isn't on the comment (only its wall key), so the team finds it by its path.
                                    ReportBlockButtons(kind: "testimonyComment", refPath: "testimonies/\(post.id)/comments/\(c.id)", authorUid: "",
                                                       authorName: c.who, excerpt: c.text, onReported: { wall.message = $0 }, canBlock: false)
                                    Button(tr("Block this person"), role: .destructive) { wall.hidden.insert(c.hideKey) }
                                } label: { Image(systemName: "ellipsis").font(.scaled(12)).foregroundStyle(HS.textMuted).frame(width: 28, height: 28) }
                                .accessibilityLabel(tr("More"))
                            }
                        }
                        D(c.text).font(.hs(14)).foregroundStyle(HS.text)
                    }
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10).fill(HS.cardFill))
                }
                // Everyone can write: crisis words get the private crisis card first, then the plan check.
                HStack {
                    TextField(tr("Add a comment…"), text: $draft, axis: .vertical).font(.hs(14)).padding(10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                    Button {
                        if CrisisWords.matches(draft) { crisisHold = true } else { sendComment() }
                    } label: { Image(systemName: "arrow.up.circle.fill").font(.scaled(28)).foregroundStyle(HS.gold) }
                    .accessibilityLabel(tr("Send"))
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Toggle(isOn: $anonymous) { T("Comment anonymously").font(.hs(12)).foregroundStyle(HS.textSecondary) }.tint(HS.gold)
                if !account.hasAnyPlan {
                    T("Groups, circles and posting on the prayer wall\ncome with any plan.").font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                if !AdultCommunityAccess.confirmed {
                    T("Reading stays available. Posting and reactions are for adults 18 and older.").font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                if let m = wall.message { D(m).font(.hs(12)).foregroundStyle(HS.gold).onTapGesture { wall.message = nil } }
            }
            .padding(24)
        }
        .task { await reload() }
        .sheet(isPresented: $crisisHold, onDismiss: { if shareAfterCrisis { shareAfterCrisis = false; sendComment() } }) {
            CommunityCrisisSheet { shareAfterCrisis = true }
        }
        .sheet(isPresented: $plans) { PlansView(feature: .createGroup) }
        .sheet(isPresented: $adultGate) { AdultCommunityAgeSheet().environmentObject(store) }
        .sheet(isPresented: $wallConsent) {
            let t = Consents.prayerWallTexts(spanish: I18n.shared.spanish)
            ScrollView {
                ConsentCard(title: t.title, lines: t.body, yes: t.yes, no: t.no,
                            onYes: { Consents.set(Consents.prayerWallKey, true); wallConsent = false; sendComment() },
                            onNo: { Consents.set(Consents.prayerWallKey, false); wallConsent = false })
            }
        }
    }
    @State private var wallConsent = false

    private func sendComment() {
        guard AdultCommunityAccess.confirmed else { adultGate = true; return }
        guard account.hasAnyPlan else { plans = true; return }
        // The first comment asks once too (B4 v2): the wall is public.
        guard Consents.decision(Consents.prayerWallKey) == true || ProcessInfo.processInfo.arguments.contains("-uiTestAcceptLegal") else {
            wallConsent = true; return
        }
        let t = draft
        Task { if await wall.addComment(post.id, text: t, anonymous: anonymous, name: store.name) { draft = ""; await reload() } }
    }

    private func reload() async {
        async let c = wall.comments(post.id)
        async let m = wall.myComments(post.id)
        comments = await c; mineIds = await m; loading = false
    }
}
