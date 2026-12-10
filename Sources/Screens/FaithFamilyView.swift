import SwiftUI
import Combine

/// My Faith Family (TREE-CONTRACT.md 3.8): the person in the middle, who brought them above, the people they brought
/// below (with how many more came through each), and side branches for their groups, circles and partners, all from
/// data the phone already has. Drawn once with Canvas in the app's adult look: line icons, no emoji, nothing that moves
/// by itself. Pinch to zoom and drag to look around; the drawing itself never changes.
/// Teens (Teen Mode) see "My groups" only: no one above, no one below, no invite or share, no code entry.

// MARK: - Side branches

struct FFLeaf: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
}

struct FFBranch: Identifiable, Equatable {
    enum Side { case left, right }
    let id: String
    /// Already in the person's language.
    let title: String
    let symbol: String
    let side: Side
    let leaves: [FFLeaf]
    static let shownLeaves = 6
}

enum FaithFamilyBranches {
    /// Sealed groups the phone can open, by kind: faith and reading groups, cycle and habit circles, family relays and
    /// the faith community. Names stay on this phone; cycle circle names only while the Cycle tab is unlocked.
    static func fromGroups(_ groups: [(kind: String, name: String, members: Int)], cycleNamesShown: Bool) -> [FFBranch] {
        func leaves(_ kinds: Set<String>) -> [FFLeaf] {
            groups.filter { kinds.contains($0.kind) }.enumerated().map { i, g in
                let name = g.kind == "cycle" && !cycleNamesShown ? FFCopy.tr("Cycle circle") : (g.name.isEmpty ? FFCopy.tr("Groups") : g.name)
                return FFLeaf(id: "\(g.kind)-\(i)", title: name, detail: g.kind == "church" ? "" : FFCopy.people(g.members))
            }
        }
        var out: [FFBranch] = []
        let groupLeaves = leaves(["faith", "reading"])
        if !groupLeaves.isEmpty { out.append(FFBranch(id: "groups", title: FFCopy.tr("Groups"), symbol: "person.3", side: .left, leaves: groupLeaves)) }
        let circleLeaves = leaves(["cycle", "habit"])
        if !circleLeaves.isEmpty { out.append(FFBranch(id: "circles", title: FFCopy.tr("Circles"), symbol: "circle.circle", side: .left, leaves: circleLeaves)) }
        let relay = leaves(["family"])
        if !relay.isEmpty { out.append(FFBranch(id: "relay", title: FFCopy.tr("Family relay"), symbol: "house", side: .left, leaves: relay)) }
        let community = leaves(["church"])
        if !community.isEmpty { out.append(FFBranch(id: "community", title: FFCopy.tr("Faith community"), symbol: "building.columns", side: .left, leaves: community)) }
        return out
    }

    /// Challenges, the step league and Walk Safety, from what this phone keeps.
    static func local(challengesPlayed: Int, rivals: Int, leagueTier: Int?, safetyMembers: Int?) -> [FFBranch] {
        var out: [FFBranch] = []
        if let safetyMembers {
            out.append(FFBranch(id: "partners", title: FFCopy.tr("Partners"), symbol: "figure.2", side: .right,
                                leaves: [FFLeaf(id: "safety", title: FFCopy.tr("Walk Safety"), detail: safetyMembers > 0 ? FFCopy.people(safetyMembers) : "")]))
        }
        if challengesPlayed > 0 {
            out.append(FFBranch(id: "challenges", title: FFCopy.tr("Challenges"), symbol: "flag.2.crossed", side: .right,
                                leaves: [FFLeaf(id: "played", title: FFCopy.fmt("{0} challenges played · {1} rivals", "\(challengesPlayed)", "\(rivals)"), detail: "")]))
        }
        if let t = leagueTier {
            let line = FFCopy.fmt("Step league · Tier {0}", "\(t)")
            out.append(FFBranch(id: "league", title: line, symbol: "figure.walk", side: .right, leaves: [FFLeaf(id: "tier", title: line, detail: "")]))
        }
        return out
    }

    /// Teen Mode: only the youth group the teen joined with a code (no names, no count).
    static func teen(youthLabel: String?) -> [FFBranch] {
        guard let youthLabel else { return [] }
        return [FFBranch(id: "youth", title: FFCopy.tr("Youth group"), symbol: "person.3", side: .right,
                         leaves: [FFLeaf(id: "youth", title: youthLabel.isEmpty ? FFCopy.tr("Youth group") : youthLabel, detail: "")])]
    }

    /// Everything for the screen. One read of the person's own sealed groups (the same query the Community screens
    /// make, opened with keys already on this phone); nothing for teens.
    @MainActor static func load(teen: Bool) async -> [FFBranch] {
        if teen { return Self.teen(youthLabel: TeenStore.shared.youthPlan.map { $0.label ?? "" }) }
        var groups: [(kind: String, name: String, members: Int)] = []
        if let uid = AccountStore.shared.uid,
           let docs = try? await Firestore.query("sg", filters: [.init(field: "memberUids", op: "ARRAY_CONTAINS", value: .string(uid))], limit: 100) {
            for d in docs where !SGCrypto.expired(d) {
                if let g = SG.open(d) { groups.append((g.kind, g.name, g.memberUids.count)) }
            }
        }
        let lock = CycleLock.shared
        var out = fromGroups(groups, cycleNamesShown: !lock.enabled || lock.isUnlocked)
        let played = DuelChallengeStore.entries().filter(\.played)
        let d = UserDefaults.standard
        let league = (d.string(forKey: "leagueId") ?? "").isEmpty ? nil : (d.object(forKey: "leagueTier") as? Int ?? LeagueTiers.start)
        let safety = (d.string(forKey: "safetyCircleId") ?? "").isEmpty ? nil : SafetyModel.shared.members.count
        out += local(challengesPlayed: played.count, rivals: played.filter { !$0.host }.count, leagueTier: league, safetyMembers: safety)
        return out
    }
}

// MARK: - Layout (pure geometry, computed once per size)

struct FFTreeLayout {
    let size: CGSize
    let you: CGPoint
    let parent: CGPoint?
    let left: [CGPoint]
    let right: [CGPoint]
    let children: [CGPoint]

    static let perRow = 5
    static let rowGap: CGFloat = 80

    static func height(children: Int) -> CGFloat {
        let rows = children == 0 ? 0 : Int((Double(children) / Double(perRow)).rounded(.up))
        return 340 + CGFloat(rows) * rowGap
    }

    init(width: CGFloat, hasParent: Bool, left: Int, right: Int, children: Int) {
        let h = Self.height(children: children)
        size = CGSize(width: width, height: h)
        you = CGPoint(x: width / 2, y: 170)
        parent = hasParent ? CGPoint(x: width / 2, y: 44) : nil
        func column(_ n: Int, x: CGFloat) -> [CGPoint] {
            guard n > 0 else { return [] }
            let top: CGFloat = 76, bottom: CGFloat = 276
            return (0..<n).map { i in CGPoint(x: x, y: n == 1 ? 170 : top + (bottom - top) * CGFloat(i) / CGFloat(n - 1)) }
        }
        self.left = column(left, x: 52)
        self.right = column(right, x: width - 52)
        var kids: [CGPoint] = []
        for i in 0..<children {
            let row = i / Self.perRow, col = i % Self.perRow
            let inRow = min(Self.perRow, children - row * Self.perRow)
            let span = width - 70
            let x = inRow == 1 ? width / 2 : 35 + span * CGFloat(col) / CGFloat(inRow - 1)
            kids.append(CGPoint(x: x, y: 360 + CGFloat(row) * Self.rowGap))
        }
        self.children = kids
    }
}

// MARK: - The screen

struct FaithFamilyView: View {
    /// A token from a family link (holysteps.org/family#t=…): offered once, if this phone may choose who brought it.
    var offerToken: String? = nil

    @ObservedObject private var runner = FaithFamilyRunner.shared
    @State private var state = FaithFamilyStore.peek()
    @State private var branches: [FFBranch] = []
    @State private var listMode = false
    @State private var sheet: FFSheet?
    @State private var shareItems: FFShareItems?
    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var basePan: CGSize = .zero

    private var teen: Bool { TeenProfile.isTeen }
    private var counts: FaithFamily.Counts { FaithFamily.counts(state) }
    private var today: String { AppStore.dayKey() }
    private var canEnterCode: Bool {
        FaithFamily.canChooseParent(state, today: today, teen: teen, kids: KidsMode.active, flagOn: FaithFamilyFlag.isOn) == nil
    }

    /// Newest last (3.8), each with its own invite.
    private var children: [FFChildRef] {
        var out: [FFChildRef] = []
        for i in state.invites { for slot in i.slots { out.append(FFChildRef(invite: i.b, slot: slot)) } }
        out.sort { (a: FFChildRef, b: FFChildRef) -> Bool in
            if a.slot.jw != b.slot.jw { return a.slot.jw < b.slot.jw }
            return a.slot.s < b.slot.s
        }
        return out
    }

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !teen {
                        D(FaithFamily.headline(counts)).font(.hs(18, .semibold)).foregroundStyle(HS.text)
                            .fixedSize(horizontal: false, vertical: true)
                        if runner.lastReadFailed {
                            D(FFCopy.tr("Couldn't update counts right now. Showing what this phone already knows."))
                                .font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                    }
                    Toggle(isOn: $listMode) { D(FFCopy.tr("Show as list")).font(.hs(14)).foregroundStyle(HS.text) }
                        .tint(HS.goldButton)
                        .accessibilityHint(D(FFCopy.tr(listMode ? "Show as tree" : "Show as list")))
                    if listMode { list } else { tree }
                    if !teen { buttons }
                    footer
                }
                .padding(20)
            }
            .refreshable { await runner.refreshNow(); reload() }
        }
        .navigationTitle(FFCopy.tr(teen ? "My groups" : "My Faith Family"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            reload()
            if let t = offerToken, !teen {
                FaithFamilyOffers.shared.offer(t)
                if FaithFamilyOffers.shared.pending == t { sheet = .adopt(t) }
            }
            branches = await FaithFamilyBranches.load(teen: teen)
        }
        .onReceive(NotificationCenter.default.publisher(for: FaithFamilyStore.changed).receive(on: RunLoop.main)) { _ in reload() }
        .sheet(item: $sheet) { s in sheetView(s) }
        .sheet(item: $shareItems) { s in ActivitySheet(items: s.items).presentationDetents([.medium, .large]) }
    }

    private func reload() { state = FaithFamilyStore.peek() }

    // MARK: Tree

    private var shownChildren: [FFChildRef] { Array(children.prefix(12)) }
    private var moreCount: Int { max(0, children.count - 12) }

    private var tree: some View {
        let left = branches.filter { $0.side == .left }, right = branches.filter { $0.side == .right }
        let kids = teen ? [] : shownChildren
        let nodes = kids.count + (moreCount > 0 && !teen ? 1 : 0)
        return GeometryReader { g in
            let layout = FFTreeLayout(width: g.size.width, hasParent: !teen && state.parent != nil, left: left.count, right: right.count, children: nodes)
            ZStack(alignment: .topLeading) {
                FFTreeCanvas(layout: layout)
                    .accessibilityHidden(true)
                youNode.position(layout.you)
                caption(FFCopy.tr("You")).position(x: layout.you.x, y: layout.you.y + 44).accessibilityHidden(true)
                if let p = layout.parent {
                    parentNode.position(p)
                    caption(state.parent?.label.isEmpty == false ? state.parent?.label ?? "" : FFCopy.tr("Who brought you"))
                        .position(x: p.x + 92, y: p.y).accessibilityHidden(true)
                }
                ForEach(Array(left.enumerated()), id: \.element.id) { i, b in
                    branchNode(b).position(layout.left[i])
                    caption(b.title).position(x: layout.left[i].x, y: layout.left[i].y + 36).accessibilityHidden(true)
                }
                ForEach(Array(right.enumerated()), id: \.element.id) { i, b in
                    branchNode(b).position(layout.right[i])
                    caption(b.title).position(x: layout.right[i].x, y: layout.right[i].y + 36).accessibilityHidden(true)
                }
                ForEach(Array(kids.enumerated()), id: \.element.id) { i, c in
                    childNode(c.invite, c.slot).position(layout.children[i])
                    childCaption(c.slot).position(x: layout.children[i].x, y: layout.children[i].y + 36).accessibilityHidden(true)
                }
                if moreCount > 0 && !teen, let p = layout.children.last {
                    moreNode.position(p)
                    caption(FFCopy.fmt("+{0} more", "\(moreCount)")).position(x: p.x, y: p.y + 36).accessibilityHidden(true)
                }
            }
            .frame(width: layout.size.width, height: layout.size.height)
            .scaleEffect(scale)
            .offset(pan)
        }
        .frame(height: FFTreeLayout.height(children: nodes))
        .clipped()
        .contentShape(Rectangle())
        .gesture(MagnifyGesture()
            .onChanged { v in scale = min(2.5, max(0.7, baseScale * v.magnification)) }
            .onEnded { _ in baseScale = scale; if scale <= 1.01 { pan = .zero; basePan = .zero } })
        .highPriorityGesture(DragGesture()
            .onChanged { v in pan = CGSize(width: basePan.width + v.translation.width, height: basePan.height + v.translation.height) }
            .onEnded { _ in basePan = pan }, including: scale > 1.01 ? .all : .subviews)
    }

    private func circle(_ symbol: String, size: CGFloat, fill: Color, ink: Color) -> some View {
        ZStack {
            Circle().fill(fill)
            Circle().strokeBorder(HS.gold.opacity(0.55), lineWidth: 1)
            Image(systemName: symbol).font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(ink)
        }
        .frame(width: size, height: size)
    }

    private func caption(_ s: String) -> some View {
        D(s).font(.hs(11, .medium)).foregroundStyle(HS.textSecondary).lineLimit(2).multilineTextAlignment(.center).frame(width: 92)
    }

    private var youNode: some View {
        circle("person.fill", size: 60, fill: HS.gold, ink: HS.onGold)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(teen ? FFCopy.tr("You") : FFCopy.tr("You") + ". " + FaithFamily.headline(counts))
    }

    private var parentNode: some View {
        Button { sheet = .parent } label: { circle("person", size: 44, fill: HS.cardFill, ink: HS.gold) }
            .buttonStyle(.plain)
            .accessibilityLabel(FFCopy.tr("Who brought you"))
    }

    private func branchNode(_ b: FFBranch) -> some View {
        Button { sheet = .branch(b) } label: { circle(b.symbol, size: 40, fill: HS.cardFill, ink: HS.gold) }
            .buttonStyle(.plain)
            .accessibilityLabel(b.title + ". " + b.leaves.map { $0.detail.isEmpty ? $0.title : $0.title + ", " + $0.detail }.joined(separator: ". "))
    }

    private func childNode(_ invite: String, _ slot: FFSlot) -> some View {
        Button { sheet = .child(invite, slot.s) } label: { circle("person", size: 38, fill: HS.cardFill, ink: HS.gold) }
            .buttonStyle(.plain)
            .accessibilityLabel(childLine(slot))
    }

    /// "+n" (brought through them) and the local name, under a child.
    private func childCaption(_ slot: FFSlot) -> some View {
        VStack(spacing: 1) {
            if slot.n > 0 { D("+\(slot.n)").font(.hs(11, .semibold)).foregroundStyle(HS.gold) }
            if !slot.label.isEmpty { caption(slot.label) }
        }
    }

    private var moreNode: some View {
        Button { listMode = true } label: { circle("ellipsis", size: 38, fill: HS.cardFill, ink: HS.gold) }
            .buttonStyle(.plain)
            .accessibilityLabel(FFCopy.fmt("+{0} more", "\(moreCount)"))
    }

    private func childLine(_ slot: FFSlot) -> String {
        var parts = [slot.label.isEmpty ? FFCopy.tr("1 person") : slot.label]
        if let m = Self.monthYear(slot.jw) { parts.append(FFCopy.fmt("Joined in {0}", m)) }
        parts.append(FFCopy.fmt("{0} more through them", "\(slot.n)"))
        return parts.joined(separator: ". ")
    }

    /// "December 2026" / "diciembre de 2026" from the ISO week a person joined.
    static func monthYear(_ jw: String) -> String? {
        guard let d = FaithFamily.weekStart(jw) else { return nil }
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: I18n.shared.spanish ? "es_US" : "en_US")
        f.setLocalizedDateFormatFromTemplate("MMMMyyyy")
        return f.string(from: d)
    }

    // MARK: List (the same content, read in order by VoiceOver)

    private var list: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !teen, let p = state.parent {
                listRow("person", p.label.isEmpty ? FFCopy.tr("Who brought you") : p.label, FFCopy.tr("Who brought you")) { sheet = .parent }
            }
            listRow("person.fill", FFCopy.tr("You"), teen ? "" : FaithFamily.headline(counts), action: nil)
            if !teen {
                ForEach(children) { c in
                    listRow("person", c.slot.label.isEmpty ? FFCopy.tr("1 person") : c.slot.label, childLine(c.slot)) { sheet = .child(c.invite, c.slot.s) }
                }
            }
            ForEach(branches) { b in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: b.symbol).foregroundStyle(HS.gold).accessibilityHidden(true)
                        D(b.title).font(.hs(14, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                    }
                    ForEach(b.leaves) { l in
                        HStack {
                            D(l.title).font(.hs(13)).foregroundStyle(HS.textSecondary)
                            Spacer()
                            if !l.detail.isEmpty { D(l.detail).font(.hs(12)).foregroundStyle(HS.textMuted) }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
            }
            if teen && branches.isEmpty {
                D(FFCopy.tr("My groups")).font(.hs(13)).foregroundStyle(HS.textMuted)
            }
        }
    }

    private func listRow(_ symbol: String, _ title: String, _ detail: String, action: (() -> Void)?) -> some View {
        let row = HStack(spacing: 12) {
            Image(systemName: symbol).font(.scaled(15)).foregroundStyle(HS.gold).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                D(title).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                if !detail.isEmpty { D(detail).font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
        .accessibilityElement(children: .combine)
        return Group {
            if let action { Button(action: action) { row }.buttonStyle(.plain) } else { row }
        }
    }

    // MARK: Buttons and footer

    @ViewBuilder private var buttons: some View {
        VStack(spacing: 10) {
            GoldButton(title: "Invite someone") { invite() }
            outlined("Show my code") { if let t = FaithFamilyLinks.freshToken() { sheet = .code(t) } }
            if canEnterCode { outlined("Have an invite code?") { sheet = .enterCode } }
            if counts.direct >= 1 { outlined("Share my faith family") { sheet = .card } }
        }
    }

    private func outlined(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            D(FFCopy.tr(title)).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                .frame(maxWidth: .infinity, minHeight: 48)
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.overlay(0.3), lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            D(FFCopy.tr("Your faith family lives on this phone. HolySteps keeps only sealed counts it can't read or connect to anyone, and never a list of who invited whom."))
            if !teen { D(FFCopy.tr("Counts from further down the tree can take a few days to arrive.")) }
        }
        .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
    }

    private func invite() {
        guard let url = FaithFamilyLinks.familyLink(ref: ShareLinks.refCode) else { return }
        shareItems = FFShareItems(items: [FFCopy.fmt("Join my faith family on HolySteps: {0}", url.absoluteString)])
    }

    // MARK: Sheets

    @ViewBuilder private func sheetView(_ s: FFSheet) -> some View {
        switch s {
        case .adopt(let t):
            FFAdoptSheet(token: t) { sheet = nil; reload() }
        case .enterCode:
            FFCodeSheet { reload() }
        case .code(let t):
            FFShowCodeSheet(token: t)
        case .card:
            FaithFamilyCardSheet(counts: counts)
        case .parent:
            FFParentSheet { reload() }
        case .child(let b, let sid):
            FFChildSheet(invite: b, slot: sid) { reload() }
        case .branch(let b):
            FFBranchSheet(branch: b)
        }
    }
}

struct FFChildRef: Identifiable {
    let invite: String
    let slot: FFSlot
    var id: String { invite + "/" + slot.s }
}

enum FFSheet: Identifiable {
    case adopt(String), enterCode, code(String), card, parent, child(String, String), branch(FFBranch)
    var id: String {
        switch self {
        case .adopt(let t): return "adopt-\(t)"
        case .enterCode: return "enter"
        case .code(let t): return "code-\(t)"
        case .card: return "card"
        case .parent: return "parent"
        case .child(let b, let s): return "child-\(b)-\(s)"
        case .branch(let b): return "branch-\(b.id)"
        }
    }
}

struct FFShareItems: Identifiable {
    let id = UUID()
    let items: [Any]
}

/// The connectors, drawn once: smooth cubic lines, 2 pt, in the muted line color.
struct FFTreeCanvas: View {
    let layout: FFTreeLayout

    var body: some View {
        Canvas { ctx, _ in
            var path = Path()
            let you = layout.you
            if let p = layout.parent {
                path.move(to: CGPoint(x: p.x, y: p.y + 22))
                path.addLine(to: CGPoint(x: you.x, y: you.y - 30))
            }
            for (nodes, dir) in [(layout.left, CGFloat(-1)), (layout.right, CGFloat(1))] {
                for n in nodes {
                    let start = CGPoint(x: you.x + dir * 30, y: you.y), end = CGPoint(x: n.x - dir * 20, y: n.y)
                    let midX = (start.x + end.x) / 2
                    path.move(to: start)
                    path.addCurve(to: end, control1: CGPoint(x: midX, y: start.y), control2: CGPoint(x: midX, y: end.y))
                }
            }
            for c in layout.children {
                let midY = (you.y + c.y) / 2
                path.move(to: CGPoint(x: you.x, y: you.y + 30))
                path.addCurve(to: CGPoint(x: c.x, y: c.y - 19), control1: CGPoint(x: you.x, y: midY), control2: CGPoint(x: c.x, y: midY))
            }
            ctx.stroke(path, with: .color(HS.ringTrack.opacity(1)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
        .frame(width: layout.size.width, height: layout.size.height)
    }
}

// MARK: - "Did this person bring you to HolySteps?"

struct FFAdoptSheet: View {
    let token: String
    let onDone: () -> Void
    @State private var decided = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HSSheet(title: FFCopy.tr("My Faith Family")) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Image(systemName: "person.2").font(.scaled(30)).foregroundStyle(HS.gold).accessibilityHidden(true)
                    D(FFCopy.tr("Did this person bring you to HolySteps?")).font(.hs(20, .bold)).foregroundStyle(HS.text)
                    D(FFCopy.tr("If you say yes, you'll appear on their faith family tree as someone they brought. They won't see your name, only that one more person joined, and how many people you bring later. HolySteps never learns who invited whom."))
                        .font(.hs(14)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                    GoldButton(title: FFCopy.tr("Yes, they brought me")) { yes() }
                    Button { no() } label: {
                        D(FFCopy.tr("No, I was already here")).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.overlay(0.3), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(20)
            }
        }
        .onDisappear {
            // Closing the sheet without a choice counts as "No": nothing is stored, nothing is sent.
            if !decided { FaithFamilyOffers.shared.clear() }
            onDone()
        }
    }

    private func yes() {
        decided = true
        let today = AppStore.dayKey()
        let ok = FaithFamilyStore.update { (s: inout FFState) -> Bool in
            // Checked again at the moment of the tap (the rules of 3.4 may have changed since the sheet opened).
            guard FaithFamily.refusal(token: token, s, today: today, teen: TeenProfile.isTeen, kids: KidsMode.active,
                                      flagOn: FaithFamilyFlag.isOn) == nil else { return false }
            FaithFamily.adopt(&s, token: token, today: today, week: FaithFamily.isoWeek(Date()))
            return true
        }
        FaithFamilyOffers.shared.pending = nil
        if ok { Task { await FaithFamilySync.putIfNeeded() } }
        dismiss()
    }

    private func no() {
        decided = true
        FaithFamilyOffers.shared.clear()
        dismiss()
    }
}

// MARK: - "Have an invite code?"

struct FFCodeSheet: View {
    let onDone: () -> Void
    @State private var text = ""
    @State private var problem = ""
    @State private var accepted: String?

    var body: some View {
        Group {
            if let t = accepted {
                FFAdoptSheet(token: t, onDone: onDone)
            } else {
                HSSheet(title: FFCopy.tr("Have an invite code?")) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            D(FFCopy.tr("Enter the code")).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                            // Only the person's own tap on the system button reads the clipboard.
                            PasteButton(payloadType: String.self) { strings in
                                if let s = strings.first { text = String(s.prefix(600)) }
                            }
                            .tint(HS.goldButton)
                            TextField("FF-XXXX-XXXX-XXXX-XXXX", text: $text).textInputAutocapitalization(.characters).autocorrectionDisabled()
                                .font(.hs(17, .semibold)).foregroundStyle(HS.text).padding(14)
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(HS.overlay(0.2), lineWidth: 1))
                                .onChange(of: text) { _, _ in problem = "" }
                            if !problem.isEmpty { D(problem).font(.hs(13)).foregroundStyle(HS.ink(0xEA580C)) }
                            GoldButton(title: FFCopy.tr("Connect")) { connect() }
                        }
                        .padding(20)
                    }
                }
            }
        }
    }

    private func connect() {
        let token = FaithFamily.parseCode(text)
        let s = FaithFamilyStore.peek()
        if let r = FaithFamily.refusal(token: token, s, today: AppStore.dayKey(), teen: TeenProfile.isTeen, kids: KidsMode.active,
                                       flagOn: FaithFamilyFlag.isOn) {
            problem = FaithFamily.refusalLine(r).map(FFCopy.tr) ?? ""
            return
        }
        guard let t = token else { return }
        // A typed code is the person's own choice: it is asked even if the same link was offered before.
        FaithFamilyStore.update { (st: inout FFState) in _ = st.markAsked(t); st.pendingToken = t }
        FaithFamilyOffers.shared.pending = nil
        accepted = t
    }
}

// MARK: - "Show my code"

struct FFShowCodeSheet: View {
    let token: String

    var body: some View {
        let link = FaithFamily.familyURL(token: token, ref: ShareLinks.refCode)
        HSSheet(title: FFCopy.tr("Show my code")) {
            ScrollView {
                VStack(spacing: 16) {
                    QRImage(text: link.absoluteString)
                        .accessibilityLabel(FFCopy.tr("Show my code"))
                    D(FaithFamily.typed(token)).font(.system(.title3, design: .monospaced).weight(.semibold)).foregroundStyle(HS.text)
                        .textSelection(.enabled).multilineTextAlignment(.center)
                    ShareLink(item: link, message: Text(FFCopy.fmt("Join my faith family on HolySteps: {0}", link.absoluteString))) {
                        D(FFCopy.tr("Invite someone")).font(.hs(16, .semibold)).foregroundStyle(HS.onGold)
                            .frame(maxWidth: .infinity).padding(.vertical, 14).background(GoldSatin(shape: Capsule()))
                    }
                }
                .padding(20)
            }
        }
    }
}

// MARK: - Who brought you: a local name, or leave their tree

struct FFParentSheet: View {
    let onDone: () -> Void
    @State private var label = FaithFamilyStore.peek().parent?.label ?? ""
    @State private var confirm = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HSSheet(title: FFCopy.tr("Who brought you")) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let jw = FaithFamilyStore.peek().parent?.jw, let m = FaithFamilyView.monthYear(jw) {
                        D(FFCopy.fmt("Joined in {0}", m)).font(.hs(14)).foregroundStyle(HS.textSecondary)
                    }
                    FFLabelField(label: $label)
                    Button(role: .destructive) { confirm = true } label: {
                        D(FFCopy.tr("Remove who brought me")).font(.hs(14, .semibold)).foregroundStyle(HS.ink(0xFCA5A5))
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .background(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(hex: 0xFCA5A5).opacity(0.5), lineWidth: 1))
                    }
                }
                .padding(20)
            }
        }
        .onDisappear {
            let l = FaithFamily.cleanLabel(label)
            FaithFamilyStore.update { (s: inout FFState) in if s.parent != nil { s.parent?.label = l } }
            onDone()
        }
        .alert(FFCopy.tr("Remove who brought me"), isPresented: $confirm) {
            Button(FFCopy.tr("Remove who brought me"), role: .destructive) {
                Task { await FaithFamilySync.removeParent(); onDone(); dismiss() }
            }
            Button(tr("Cancel"), role: .cancel) {}
        } message: {
            Text(FFCopy.tr("You'll leave their tree. They'll see one less person."))
        }
    }
}

/// "Name this branch": at most 24 characters, kept on this phone only.
struct FFLabelField: View {
    @Binding var label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            D(FFCopy.tr("Name this branch")).font(.hs(14, .semibold)).foregroundStyle(HS.text)
            TextField(FFCopy.tr("Name this branch"), text: $label).autocorrectionDisabled()
                .font(.hs(16)).foregroundStyle(HS.text).padding(12)
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(HS.overlay(0.2), lineWidth: 1))
                .onChange(of: label) { _, v in if v.count > FaithFamily.maxLabel { label = String(v.prefix(FaithFamily.maxLabel)) } }
            D(FFCopy.tr("Only you see this name. It stays on this phone.")).font(.hs(12)).foregroundStyle(HS.textMuted)
        }
    }
}

// MARK: - Someone you brought

struct FFChildSheet: View {
    let invite: String
    let slot: String
    let onDone: () -> Void
    @State private var label = ""

    private var current: FFSlot? {
        FaithFamilyStore.peek().invites.first { $0.b == invite }?.slots.first { $0.s == slot }
    }

    var body: some View {
        HSSheet(title: FFCopy.tr("My Faith Family")) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let c = current {
                        if let m = FaithFamilyView.monthYear(c.jw) { D(FFCopy.fmt("Joined in {0}", m)).font(.hs(16, .semibold)).foregroundStyle(HS.text) }
                        D(FFCopy.fmt("{0} more through them", "\(c.n)")).font(.hs(14)).foregroundStyle(HS.textSecondary)
                    }
                    FFLabelField(label: $label)
                }
                .padding(20)
            }
        }
        .onAppear { label = current?.label ?? "" }
        .onDisappear {
            let l = FaithFamily.cleanLabel(label)
            FaithFamilyStore.update { (s: inout FFState) in
                guard let i = s.invites.firstIndex(where: { $0.b == invite }),
                      let j = s.invites[i].slots.firstIndex(where: { $0.s == slot }) else { return }
                s.invites[i].slots[j].label = l
            }
            onDone()
        }
    }
}

// MARK: - A side branch

struct FFBranchSheet: View {
    let branch: FFBranch
    @State private var all = false

    var body: some View {
        HSSheet(title: branch.title) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(all ? branch.leaves : Array(branch.leaves.prefix(FFBranch.shownLeaves))) { l in
                        HStack {
                            D(l.title).font(.hs(15)).foregroundStyle(HS.text)
                            Spacer()
                            if !l.detail.isEmpty { D(l.detail).font(.hs(13)).foregroundStyle(HS.textMuted) }
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                        .accessibilityElement(children: .combine)
                    }
                    if !all && branch.leaves.count > FFBranch.shownLeaves {
                        Button { all = true } label: {
                            D(FFCopy.fmt("+{0} more", "\(branch.leaves.count - FFBranch.shownLeaves)")).font(.hs(14, .semibold)).foregroundStyle(HS.gold)
                        }
                    }
                }
                .padding(20)
            }
        }
    }
}

// MARK: - A token that came with a join or duel link

private struct FaithFamilyOfferModifier: ViewModifier {
    @ObservedObject private var offers = FaithFamilyOffers.shared
    @ObservedObject private var router = TabRouter.shared
    @State private var showing: String?

    func body(content: Content) -> some View {
        content
            // After the group join or the duel screen is closed (3.2): never over another screen, never under UI tests,
            // never for teens or Kids Mode (the offer itself refuses those).
            .onChange(of: offers.pending) { _, _ in decide() }
            .onChange(of: router.quick) { _, _ in decide() }
            .task { decide() }
            .sheet(item: Binding(get: { showing.map(FFOfferItem.init) }, set: { if $0 == nil { showing = nil } })) { item in
                FFAdoptSheet(token: item.token) { showing = nil }
            }
    }

    private func decide() {
        guard !FaithFamilyRunner.uiTest, showing == nil, router.quick == nil, offers.pending != nil else { return }
        // A moment after the other screen closes, so the two never animate over each other.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard showing == nil, router.quick == nil, let t = offers.pending, !TeenProfile.isTeen, !KidsMode.active else { return }
            showing = t
        }
    }
}

private struct FFOfferItem: Identifiable {
    let token: String
    var id: String { token }
}

extension View {
    /// The "Did this person bring you to HolySteps?" sheet for a token that came with a group invite or a duel link.
    func faithFamilyOffers() -> some View { modifier(FaithFamilyOfferModifier()) }
}
