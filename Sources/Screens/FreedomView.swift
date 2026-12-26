import SwiftUI
import ContactsUI

// ═══════════════════════════════════════════════════════════════════════════════
// Freedom screens (Android's ui/screens/FreedomScreens.kt). Every screen here covers itself in the app switcher and
// during screen recording, and all but "Need help now" sit behind the optional lock. The data is FreedomModel.swift.
// ═══════════════════════════════════════════════════════════════════════════════

enum FreedomColor {
    static let free = Color(hex: 0x34D399)
    static let held = Color(hex: 0x60A5FA)
    static let slip = Color(hex: 0xFBBF24)
    static let help = Color(hex: 0xF97366)
    static let night = Color(hex: 0x1F1147)
    static func of(_ s: DayStatus) -> Color { switch s { case .FREE: free; case .HELD: held; case .SLIPPED: slip } }
    static func of(_ t: InsightTone) -> Color { switch t { case .headsUp: help; case .pattern: held; case .strength: free } }
}

// MARK: - Small shared pieces

struct FreedomChip: View {
    let label: String
    let selected: Bool
    var color: Color = HS.faith
    let tap: () -> Void
    var body: some View {
        Button(action: tap) {
            D(tr(label)).font(.hs(13, selected ? .semibold : .regular)).foregroundStyle(HS.text)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Capsule().fill(selected ? color.opacity(0.22) : HS.overlay(0.05)))
                .overlay(Capsule().strokeBorder(selected ? color : HS.overlay(0.1), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct FreedomCard<C: View>: View {
    var title: String? = nil
    @ViewBuilder var content: () -> C
    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                if let title { T(title).font(.hs(15, .semibold)).foregroundStyle(HS.text) }
                content()
            }
        }
    }
}

struct FreedomVerseBlock: View {
    let verse: FreedomVerse
    var onDark = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            D("“" + tr(verse.text) + "”").font(.custom("Fraunces-Medium", size: 15)).foregroundStyle(onDark ? .white : HS.text).lineSpacing(4)
            if !verse.reference.isEmpty {
                D("— " + tr(verse.reference)).font(.hs(12)).foregroundStyle(onDark ? .white.opacity(0.7) : HS.textMuted)
                ShareLink(item: VerseShare.text(tr(verse.text), tr(verse.reference))) {
                    Label(tr("Share"), systemImage: "square.and.arrow.up").font(.hs(12, .semibold)).foregroundStyle(onDark ? .white.opacity(0.8) : HS.gold)
                }
            }
        }
    }
}

struct FreedomSmallAction: View {
    let label: String
    var onDark = false
    let tap: () -> Void
    var body: some View {
        Button(action: tap) {
            T(label).font(.hs(13, .semibold)).foregroundStyle(onDark ? .white : HS.faith)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10).fill(onDark ? Color.white.opacity(0.14) : HS.faith.opacity(0.14)))
        }
        .buttonStyle(.plain)
    }
}

enum FreedomLinks {
    static func digits(_ n: String) -> String { n.filter { $0.isNumber || $0 == "+" } }
    static func call(_ n: String) { if let u = URL(string: "tel://\(digits(n))") { UIApplication.shared.open(u) } }
    static func text(_ n: String, _ body: String) {
        let b = body.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let u = URL(string: "sms:\(digits(n))" + (b.isEmpty ? "" : "&body=\(b)")) { UIApplication.shared.open(u) }
    }
    static func web(_ s: String) { if let u = URL(string: s) { UIApplication.shared.open(u) } }
}

struct HelplineRow: View {
    let line: FreedomHelpline
    var onDark = false
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            T(line.name).font(.hs(14, .semibold)).foregroundStyle(onDark ? .white : HS.text)
            T(line.detail).font(.hs(12)).foregroundStyle(onDark ? .white.opacity(0.75) : HS.textMuted)
            if line.call != nil || line.text != nil || line.web != nil {
                HStack(spacing: 8) {
                    if let n = line.call { FreedomSmallAction(label: "Call", onDark: onDark) { FreedomLinks.call(n) } }
                    if let n = line.text { FreedomSmallAction(label: "Text", onDark: onDark) { FreedomLinks.text(n, "") } }
                    if let w = line.web { FreedomSmallAction(label: line.call == nil ? "Find a group" : "Website", onDark: onDark) { FreedomLinks.web(w) } }
                }
                .padding(.top, 3)
            }
        }
        .padding(.vertical, 6)
    }
}

struct FreedomPrivacyFooter: View {
    @ObservedObject private var partner = PartnerModel.shared
    var body: some View {
        T(partner.link != nil
          ? "🔒 Freedom stays on this phone, encrypted, and it's hidden from the app switcher and screen recordings. It's left out of backups. The only things that leave it are the items you chose to share with your accountability partner."
          : "🔒 Freedom stays on this phone, encrypted, and it's hidden from the app switcher and screen recordings. It's left out of backups.")
            .font(.hs(11)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
    }
}

struct FreedomSaveFailedNotice: View {
    @ObservedObject private var freedom = FreedomStore.shared
    var body: some View {
        if freedom.saveFailed {
            T("This phone couldn't encrypt Freedom's data, so changes aren't being saved.").font(.hs(12)).foregroundStyle(HS.ink(0xF59E0B))
        }
    }
}

/// Picks a phone number from Contacts (no Contacts permission is needed for the system picker).
@MainActor
final class FreedomContactPicker: NSObject, CNContactPickerDelegate {
    static let shared = FreedomContactPicker()
    private var done: ((String, String) -> Void)?

    func pick(_ done: @escaping (String, String) -> Void) {
        self.done = done
        let p = CNContactPickerViewController()
        p.delegate = self
        p.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        p.predicateForSelectionOfProperty = NSPredicate(format: "key == 'phoneNumbers'")
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let next = top?.presentedViewController { top = next }
        top?.present(p, animated: true)
    }

    nonisolated func contactPicker(_ picker: CNContactPickerViewController, didSelect property: CNContactProperty) {
        let name = CNContactFormatter.string(from: property.contact, style: .fullName) ?? ""
        let phone = (property.value as? CNPhoneNumber)?.stringValue ?? ""
        Task { @MainActor in self.done?(name, phone); self.done = nil }
    }
    nonisolated func contactPickerDidCancel(_ picker: CNContactPickerViewController) { Task { @MainActor in self.done = nil } }
}

// MARK: - The gate: lock and privacy cover

/// Shows the lock (if on) or the content, and covers it whenever the app isn't in front or the screen is being recorded.
struct FreedomGate<Content: View>: View {
    @ObservedObject private var freedom = FreedomStore.shared
    @ObservedObject private var lock = FreedomLock.shared
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @State private var tick = 0
    @State private var error = ""
    @State private var captured = UIScreen.main.isCaptured
    @ViewBuilder var content: () -> Content

    var body: some View {
        let locked = { _ = tick; return lock.isLocked(freedom.state) }()
        Group {
            if locked { lockScreen } else { content() }
        }
        .overlay { if phase != .active || captured { cover } }
        .onAppear { lock.enter(); tick += 1 }
        .onDisappear { lock.leave() }
        .onChange(of: phase) { p in
            if p == .background { lock.backgrounded() }
            if p == .active { lock.foregrounded(); tick += 1 }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { _ in captured = UIScreen.main.isCaptured }
    }

    private var cover: some View {
        ZStack {
            HS.solidSurface.ignoresSafeArea()
            Image(systemName: "lock.fill").font(.scaled(34)).foregroundStyle(HS.textMuted)
        }
    }

    private var lockScreen: some View {
        ZStack {
            HSBackground()
            VStack(spacing: 14) {
                ZStack { Circle().fill(HS.faith.opacity(0.18)); Image(systemName: "lock.fill").font(.scaled(36)).foregroundStyle(HS.faith) }
                    .frame(width: 84, height: 84)
                T("Freedom is locked").font(.hs(22, .bold)).foregroundStyle(HS.text)
                T("Use Face ID or your passcode to open it.").font(.hs(14)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
                if !error.isEmpty { D(error).font(.hs(12)).foregroundStyle(HS.ink(0xF59E0B)).multilineTextAlignment(.center) }
                GoldButton(title: "Unlock") { unlock() }.padding(.top, 8)
                Button { dismiss() } label: { T("Back").font(.hs(14)).foregroundStyle(HS.textMuted) }.buttonStyle(.plain)
            }
            .padding(28)
        }
        .onAppear { if phase == .active { unlock() } }
    }

    private func unlock() {
        error = ""
        lock.authenticate { ok, msg in
            if ok { lock.markUnlocked(); tick += 1 } else { error = msg }
        }
    }
}

// MARK: - Freedom (entry)

/// Freedom's entry: setup the first time, then Freedom home. A "Need help now" quick action opens the urge session over it.
struct FreedomView: View {
    @ObservedObject private var freedom = FreedomStore.shared
    @State private var inSetup = !FreedomStore.shared.state.isSetUp

    var body: some View {
        ZStack {
            HSBackground().appScreen("freedom")
            FreedomGate {
                if inSetup || !freedom.state.isSetUp {
                    FreedomSetupFlow(firstTime: true) { inSetup = false }
                } else {
                    FreedomHomeView()
                }
            }
        }
        .navigationTitle(tr("Freedom"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .hsBackButton()
        .fullScreenCover(isPresented: $freedom.openUrge) {
            FreedomUrgeView(cold: true)
        }
    }
}

// MARK: - Freedom home

struct FreedomHomeView: View {
    @ObservedObject private var freedom = FreedomStore.shared
    @ObservedObject private var partner = PartnerModel.shared
    @State private var now = Freedom.nowMs
    @State private var celebrate: [Int] = []
    @State private var editWhy = false
    @State private var whyDraft = ""
    @State private var urge = false
    @State private var slip = false

    var body: some View {
        let fs = freedom.state
        if let active = fs.active {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    FreedomSaveFailedNotice()
                    if fs.struggles.count > 1 { strugglePicker(fs, active) }
                    counter(active)
                    stats(fs, active)
                    helpButton
                    todayCard(fs, active)
                    planCard(active)
                    whyCard(active)
                    if !active.focusTip.isEmpty { focusCard(active) }
                    if let ins = Freedom.insights(fs.urges, active.id) { logCard(ins) }
                    lifeCard(fs, active)
                    FreedomCard(title: "Today's verse") { FreedomVerseBlock(verse: Freedom.verseOfTheDay(active.kind)) }
                    tipsCard(active)
                    if let note = Freedom.profile(active.kind).safetyNote { safetyNote(note) }
                    FreedomPartnerCard()
                    // The on-phone blocker once Apple approves Family Controls; until then the step-by-step guide (BlockGuide).
                    if FreedomShield.available { SiteBlockCard() } else if BlockGuide.shows(shieldAvailable: FreedomShield.available) { BlockGuideCard() }
                    musicCard
                    peopleCard(fs, active)
                    FreedomPrivacyFooter().padding(.top, 4)
                    Spacer().frame(height: 60)
                }
                .padding(.horizontal, 20)
            }
            .onAppear { checkMilestones(active) }
            .onChange(of: active.id) { _ in checkMilestones(freedom.state.active ?? active) }
            .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in now = Freedom.nowMs; checkMilestones(freedom.state.active ?? active) }
            .task { await partner.refresh() }
            .alert(D("🎉 " + tr(Freedom.milestoneLabel(celebrate.max() ?? 1)) + " " + tr("free")), isPresented: Binding(get: { !celebrate.isEmpty }, set: { if !$0 { award(active.id) } })) {
                Button(tr("Thank you, Lord")) { award(active.id) }
            } message: {
                D(tr("Look what God is doing in you. Keep going, one day at a time.") + "\n\n“" + tr(Freedom.vFreeIndeed.text) + "” — " + tr(Freedom.vFreeIndeed.reference))
            }
            .sheet(isPresented: $editWhy) {
                HSSheet(title: "Why I'm doing this") {
                    VStack(spacing: 16) {
                        FreedomWhyField(text: $whyDraft)
                        GoldButton(title: "Save") {
                            let w = String(whyDraft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
                            freedom.update { s in if let i = s.struggles.firstIndex(where: { $0.id == active.id }) { s.struggles[i].why = w } }
                            editWhy = false
                        }
                    }
                    .padding(24)
                }
                .presentationDetents([.medium, .large])
            }
            .fullScreenCover(isPresented: $urge) { FreedomUrgeView(cold: false) }
            .fullScreenCover(isPresented: $slip) { FreedomSlipView() }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                D(tr("Freedom")).font(.hs(28)).foregroundStyle(HS.text)
                ItalicAccent(text: "Breaking free, one day at a time", size: 15)
            }
            Spacer()
            NavigationLink { FreedomSettingsView() } label: {
                Image(systemName: "gearshape").font(.scaled(18)).foregroundStyle(HS.textMuted).frame(width: 44, height: 44)
            }
            .accessibilityLabel(tr("Freedom settings"))
        }
        .padding(.top, 58)
    }

    private func strugglePicker(_ fs: FreedomState, _ active: FreedomStruggle) -> some View {
        ChipLayout(spacing: 8) {
            ForEach(fs.struggles) { s in
                FreedomChip(label: s.displayName.prefix(1).uppercased() + s.displayName.dropFirst(), selected: s.id == active.id) {
                    freedom.update { $0.activeId = s.id }
                }
            }
        }
    }

    private func counter(_ a: FreedomStruggle) -> some View {
        let (num, unit) = Freedom.counter(a.cleanMs(now))
        let days = a.currentDays(now)
        let next = Freedom.nextMilestone(days)
        return VStack(spacing: 4) {
            D(num).font(.hs(64, .bold)).foregroundStyle(.white).monospacedDigit()
            T(unit).font(.hs(18, .semibold)).foregroundStyle(.white)
            D(tr("from") + " " + tr(a.displayName)).font(.hs(13)).foregroundStyle(.white.opacity(0.75))
            if let next {
                let prev = Freedom.milestones.last { $0 <= days } ?? 0
                let frac = Double(a.cleanMs(now) - Int64(prev) * Freedom.dayMs) / Double(Int64(next - prev) * Freedom.dayMs)
                ProgressView(value: min(1, max(0, frac))).tint(FreedomColor.free).padding(.top, 10)
                let left = next - days
                D(tr("Next:") + " " + tr(Freedom.milestoneLabel(next)) + " · \(left) " + tr(left == 1 ? "day to go" : "days to go"))
                    .font(.hs(12)).foregroundStyle(.white.opacity(0.8))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 22).fill(LinearGradient(colors: [Color(hex: 0x2D1B69), Color(hex: 0x134E4A)], startPoint: .topLeading, endPoint: .bottomTrailing)))
        .accessibilityElement(children: .combine)
    }

    private func stats(_ fs: FreedomState, _ a: FreedomStruggle) -> some View {
        let ridden = fs.urges.filter { $0.struggleId == a.id && $0.outcome != .SLIPPED }.count
        return HStack(spacing: 10) {
            FreedomStat(value: "\(a.totalCleanDays(now))", label: "Total clean days")
            FreedomStat(value: "\(a.bestDays(now))", label: "Best streak")
            FreedomStat(value: "\(ridden)", label: "Urges ridden out")
        }
    }

    private var helpButton: some View {
        VStack(spacing: 6) {
            Button { urge = true } label: {
                T("I need help now").font(.hs(17, .bold)).foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 18)
                    .background(Capsule().fill(FreedomColor.help))
            }
            .buttonStyle(.plain)
            T("Tip: press and hold the HolySteps icon for this any time.").font(.hs(11)).foregroundStyle(HS.textMuted).frame(maxWidth: .infinity)
        }
        .padding(.top, 4)
    }

    private func todayCard(_ fs: FreedomState, _ a: FreedomStruggle) -> some View {
        let today = AppStore.dayKey()
        let todays = fs.checkIn(for: a.id, on: today)
        return FreedomCard(title: todays == nil ? "How did today go?" : tr("Today:") + " " + tr(todays!.status.label)) {
            HStack(spacing: 8) {
                ForEach(DayStatus.allCases, id: \.self) { st in
                    let sel = todays?.status == st
                    Button {
                        if st == .SLIPPED { slip = true; return }
                        // "First check-in today" is decided on the saved state, in the same step, so a double tap can't award twice.
                        let first = freedom.updateReturning { s -> Bool in
                            let was = s.checkIn(for: a.id, on: today) == nil
                            s = s.withCheckIn(FreedomCheckIn(date: today, struggleId: a.id, status: st))
                            return was
                        }
                        if first { ActivityLog.shared.add(.freedomCheckIn) }
                    } label: {
                        T(st.label).font(.hs(13, sel ? .bold : .regular)).foregroundStyle(HS.text).frame(maxWidth: .infinity).padding(.vertical, 12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(sel ? FreedomColor.of(st).opacity(0.25) : HS.overlay(0.05)))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(sel ? FreedomColor.of(st) : HS.overlay(0.1), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(sel ? .isSelected : [])
                }
            }
            FreedomWeekStrip(state: fs, struggleId: a.id).padding(.top, 6)
            if todays == nil { T("Honest answers only. Every check-in counts.").font(.hs(11)).foregroundStyle(HS.textMuted) }
        }
    }

    @ViewBuilder private func planCard(_ a: FreedomStruggle) -> some View {
        if let plan = FreedomPlans.plan(for: a.kind) {
            NavigationLink { FreedomPlanView() } label: {
                FreedomCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            T(plan.title).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                            if a.planDay == 0 {
                                T("30-day reading plan · Start today").font(.hs(13)).foregroundStyle(HS.textMuted)
                            } else {
                                D(tr("Day {0} of 30").replacingOccurrences(of: "{0}", with: "\(a.planDay)") + " · " +
                                  tr(a.planLastRead == AppStore.dayKey() ? "Done for today ✓" : "Read today's")).font(.hs(13)).foregroundStyle(HS.textMuted)
                                ProgressView(value: Double(a.planDay) / 30).tint(FreedomColor.free)
                            }
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(HS.textMuted)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func whyCard(_ a: FreedomStruggle) -> some View {
        Button { whyDraft = a.why; editWhy = true } label: {
            FreedomCard(title: "Why I'm doing this") {
                if a.why.isEmpty {
                    T("Tap to write your reason. You'll see it when it's hard.").font(.hs(15)).foregroundStyle(HS.textMuted)
                } else {
                    D(a.why).font(.custom("Fraunces-Medium", size: 15)).foregroundStyle(HS.text).multilineTextAlignment(.leading)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func focusCard(_ a: FreedomStruggle) -> some View {
        FreedomCard(title: "My one change") {
            T(a.focusTip).font(.hs(14)).foregroundStyle(HS.text)
            Button { freedom.update { s in if let i = s.struggles.firstIndex(where: { $0.id == a.id }) { s.struggles[i].focusTip = "" } } } label: {
                T("Done with this").font(.hs(12)).foregroundStyle(HS.faith)
            }
            .buttonStyle(.plain)
        }
    }

    private func logCard(_ i: FreedomInsights) -> some View {
        FreedomCard(title: "What your log shows") {
            line(tr("You've ridden out {0} of {1} urges you logged.").replacingOccurrences(of: "{0}", with: "\(i.rodeOut)").replacingOccurrences(of: "{1}", with: "\(i.urgeCount)"))
            if let t = i.hardestTime { line(tr("Hardest time:") + " " + tr(t).lowercased() + ".") }
            if let d = i.hardestDay { line(tr("Hardest day:") + " " + tr(d) + ".") }
            if !i.topTriggers.isEmpty { line(tr("Most often when you're") + " " + i.topTriggers.map { tr($0.label).lowercased() }.joined(separator: " " + tr("or") + " ") + ".") }
            T("Plan something else for those moments.").font(.hs(12)).foregroundStyle(HS.textMuted)
        }
    }

    private func line(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) { D("•").foregroundStyle(HS.faith); D(text).font(.hs(13)).foregroundStyle(HS.textSecondary) }
    }

    private func lifeCard(_ fs: FreedomState, _ a: FreedomStruggle) -> some View {
        let report = LifeInsights.report(fs, a.id, now: now, signals: FreedomSignals.current())
        return NavigationLink { FreedomInsightsView() } label: {
            FreedomCard {
                HStack { T("Life insights").font(.hs(15, .semibold)).foregroundStyle(HS.text); Spacer(); Image(systemName: "chevron.right").foregroundStyle(HS.textMuted) }
                if !report.enoughData {
                    T("Log urges and check in each day. Once there's enough, this shows when hard moments happen, what lines up with them, and what's working.")
                        .font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.leading)
                    D(tr("{0} of {1} hard moments logged").replacingOccurrences(of: "{0}", with: "\(min(report.hardMoments, LifeInsights.minMoments))").replacingOccurrences(of: "{1}", with: "\(LifeInsights.minMoments)"))
                        .font(.hs(12)).foregroundStyle(HS.faith)
                } else {
                    if report.insights.isEmpty { T("Nothing stands out yet. Patterns need a few more days.").font(.hs(13)).foregroundStyle(HS.textMuted) }
                    ForEach(report.insights.prefix(2)) { InsightRow(insight: $0) }
                    T("See all insights").font(.hs(12, .semibold)).foregroundStyle(HS.faith)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func tipsCard(_ a: FreedomStruggle) -> some View {
        FreedomCard(title: "Steps that help") {
            ForEach(Freedom.profile(a.kind).tips, id: \.self) { tip in
                HStack(alignment: .top, spacing: 6) { D("•").foregroundStyle(FreedomColor.free); T(tip).font(.hs(13)).foregroundStyle(HS.textSecondary) }
            }
        }
    }

    private func safetyNote(_ note: String) -> some View {
        D("⚠️ " + tr(note)).font(.hs(13)).foregroundStyle(HS.text).padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(FreedomColor.slip.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(FreedomColor.slip.opacity(0.5), lineWidth: 1))
    }

    private var musicCard: some View {
        NavigationLink { MusicView() } label: {
            FreedomCard {
                HStack(spacing: 10) {
                    Image(systemName: "music.note").foregroundStyle(HS.faith)
                    VStack(alignment: .leading, spacing: 2) {
                        T("Worship for this moment").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                        T("Hymns and worship songs to fill the quiet with something true.").font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(HS.textMuted)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func peopleCard(_ fs: FreedomState, _ a: FreedomStruggle) -> some View {
        FreedomCard(title: "People who can help") {
            if let p = fs.trusted {
                D(p.name.isEmpty ? tr("Your trusted person") : p.name).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                T("They'll only see what you send.").font(.hs(12)).foregroundStyle(HS.textMuted)
                HStack(spacing: 8) {
                    FreedomSmallAction(label: "Call") { FreedomLinks.call(p.phone) }
                    FreedomSmallAction(label: "Text") { FreedomLinks.text(p.phone, tr(Freedom.trustedText)) }
                }
            } else {
                T("Add someone you trust in settings, so help is one tap away.").font(.hs(12)).foregroundStyle(HS.textMuted)
            }
            Divider()
            ForEach(Freedom.profile(a.kind).helplines, id: \.name) { HelplineRow(line: $0) }
            Divider()
            T("Find a Christ-centered recovery group near you").font(.hs(14, .semibold)).foregroundStyle(HS.text)
            T("In person or online, with people who understand.").font(.hs(12)).foregroundStyle(HS.textMuted)
            FreedomSmallAction(label: "Find a group") { FreedomLinks.web("https://holysteps.org/recovery") }
        }
    }

    private func checkMilestones(_ a: FreedomStruggle) {
        let due = a.dueMilestones(Freedom.nowMs)
        if !due.isEmpty && celebrate.isEmpty { celebrate = due }
    }

    /// Only milestones not already recorded as awarded earn points, decided on the saved state in one step.
    private func award(_ id: String) {
        let reached = celebrate
        celebrate = []
        guard !reached.isEmpty else { return }
        let earned = freedom.updateReturning { s -> Int in
            guard let i = s.struggles.firstIndex(where: { $0.id == id }) else { return 0 }
            let fresh = reached.filter { !s.struggles[i].milestonesAwarded.contains($0) }
            guard !fresh.isEmpty else { return 0 }
            s.struggles[i].milestonesAwarded.formUnion(fresh)
            return fresh.reduce(0) { $0 + Freedom.milestonePoints($1) }
        }
        Points.award(earned)
    }
}

struct FreedomStat: View {
    let value: String
    let label: String
    var body: some View {
        VStack(spacing: 2) {
            D(value).font(.hs(22, .bold)).foregroundStyle(HS.text).monospacedDigit()
            T(label).font(.hs(11)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12).padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
        .accessibilityElement(children: .combine)
    }
}

/// The last seven days at a glance.
struct FreedomWeekStrip: View {
    let state: FreedomState
    let struggleId: String
    var body: some View {
        let cal = Calendar.current
        HStack(spacing: 5) {
            ForEach(Array((0...6).reversed()), id: \.self) { back in
                let day = cal.date(byAdding: .day, value: -back, to: Date()) ?? Date()
                let status = state.checkIn(for: struggleId, on: AppStore.dayKey(day))?.status
                VStack(spacing: 5) {
                    D(day.formatted(.dateTime.weekday(.abbreviated).locale(I18n.shared.locale)))
                        .font(.hs(11)).foregroundStyle(HS.textMuted).minimumScaleFactor(0.7).lineLimit(1)
                    ZStack {
                        Circle().fill(back == 0 ? Color(hex:0xEFCC8C) : HS.overlay(0.06))
                        Circle().strokeBorder(status.map { FreedomColor.of($0) } ?? HS.overlay(0.16),lineWidth:2)
                        D(String(cal.component(.day,from:day))).font(.hs(13,.semibold))
                            .foregroundStyle(back == 0 ? Color(hex:0x231806) : HS.text)
                    }.aspectRatio(1,contentMode:.fit).frame(maxWidth:34)
                }.frame(maxWidth:.infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(D(day.formatted(.dateTime.weekday(.wide)) + ": " + tr(status?.label ?? "No check-in")))
            }
        }
    }
}

struct FreedomWhyField: View {
    @Binding var text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(tr("For my family, to be close to God…"), text: $text, axis: .vertical)
                .lineLimit(2...5).font(.hs(15)).padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                .onChange(of: text) { v in if v.count > 200 { text = String(v.prefix(200)) } }
            ChipLayout(spacing: 6) {
                ForEach(["For my family", "To be close to God", "For my health", "For my future", "To be free"], id: \.self) { s in
                    FreedomChip(label: s, selected: text == tr(s)) { text = tr(s) }
                }
            }
        }
    }
}

/// Mood and sleep from the daily check-in, and steps, for life insights (all on this phone).
enum FreedomSignals {
    @MainActor static func current() -> LifeSignals {
        var s = LifeSignals()
        for c in CheckInStore.shared.all {
            s.moodByDate[c.date] = c.mood
            if !c.sleep.isEmpty { s.sleepByDate[c.date] = c.sleep.lowercased() }
        }
        s.stepsByDate = StepsModel.shared.stepsByDay
        return s
    }
}

struct InsightRow: View {
    let insight: LifeInsight
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(FreedomColor.of(insight.tone)).frame(width: 4, height: 34).padding(.top, 3)
            VStack(alignment: .leading, spacing: 2) {
                T(insight.title).font(.hs(13, .semibold)).foregroundStyle(HS.text)
                T(insight.body).font(.hs(12)).foregroundStyle(HS.textMuted).lineLimit(2)
            }
        }
    }
}

// MARK: - Accountability partner card (Freedom home)

struct FreedomPartnerCard: View {
    @ObservedObject private var model = PartnerModel.shared
    var body: some View {
        NavigationLink { AccountabilityPartnerView() } label: {
            FreedomCard {
                HStack {
                    T("Accountability partner").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    Spacer()
                    if model.link != nil && model.unread > 0 {
                        D("\(model.unread) " + tr("new")).font(.hs(11, .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 8).padding(.vertical, 2).background(Capsule().fill(FreedomColor.help))
                    }
                    Image(systemName: "chevron.right").foregroundStyle(HS.textMuted)
                }
                T(model.link == nil ? "Someone to look out for you, and you for them. It's optional, and you choose exactly what's shared."
                  : model.ended ? "This partnership has ended."
                  : model.waiting ? "Waiting for your partner to join."
                  : "Open to encourage each other or ask for support.")
                    .font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.leading)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Life insights screen

struct FreedomInsightsView: View {
    @ObservedObject private var freedom = FreedomStore.shared
    var body: some View {
        ZStack {
            HSBackground()
            FreedomGate {
                if let a = freedom.state.active {
                    let report = LifeInsights.report(freedom.state, a.id, now: Freedom.nowMs, signals: FreedomSignals.current())
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            T("Life insights").font(.hs(26, .bold)).foregroundStyle(HS.text).padding(.top, 58)
                            D(tr("Patterns in what you've logged about {0}. They're clues, not causes, and they never leave this phone.").replacingOccurrences(of: "{0}", with: tr(a.displayName)))
                                .font(.hs(13)).foregroundStyle(HS.textMuted)
                            if !report.enoughData {
                                FreedomCard(title: "Not enough yet, and that's okay") {
                                    D(tr("Insights appear after about {0} logged urges or slips, or ten days of check-ins. Each time an urge hits, log it from “I need help now”, with what set it off. Check in each evening, even on good days.").replacingOccurrences(of: "{0}", with: "\(LifeInsights.minMoments)"))
                                        .font(.hs(13)).foregroundStyle(HS.textSecondary)
                                    D("\(min(report.hardMoments, LifeInsights.minMoments)) / \(LifeInsights.minMoments) " + tr("hard moments") + " · \(min(report.checkInDays, 10)) / 10 " + tr("check-ins"))
                                        .font(.hs(12)).foregroundStyle(HS.faith)
                                }
                            } else {
                                if report.insights.isEmpty {
                                    FreedomCard { T("Nothing stands out yet. Patterns need a few more days of logging, and some people simply don't have a clear one.").font(.hs(13)).foregroundStyle(HS.textSecondary) }
                                }
                                ForEach(report.insights) { InsightCardView(insight: $0) }
                                if let map = report.riskMap { RiskMapCard(map: map) }
                                WeeksCard(weeks: report.weeks)
                            }
                            FreedomCard(title: "What these use") {
                                T("Your urge log, your Freedom check-ins and your slips, plus the sleep and mood from your daily check-in and your step counts from the rest of HolySteps when you have them. It's all worked out on this phone. Nothing about Freedom is sent anywhere.")
                                    .font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                            FreedomPrivacyFooter()
                            Spacer().frame(height: 60)
                        }
                        .padding(.horizontal, 20)
                    }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .hsBackButton()
    }
}

/// One insight in full. The label is text, so meaning never depends on color alone.
struct InsightCardView: View {
    let insight: LifeInsight
    var body: some View {
        HStack(spacing: 0) {
            Rectangle().fill(FreedomColor.of(insight.tone)).frame(width: 5)
            VStack(alignment: .leading, spacing: 4) {
                T(insight.tone.label.uppercased()).font(.hs(10, .bold)).tracking(1).foregroundStyle(FreedomColor.of(insight.tone))
                T(insight.title).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                T(insight.body).font(.hs(13)).foregroundStyle(HS.textSecondary)
            }
            .padding(16)
            Spacer(minLength: 0)
        }
        .background(HS.cardFill)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

struct RiskMapCard: View {
    let map: RiskMap
    var body: some View {
        FreedomCard(title: "When hard moments happen") {
            HStack(spacing: 4) {
                Spacer().frame(width: 34)
                ForEach(["Morning", "Afternoon", "Evening", "Night"], id: \.self) { T($0).font(.hs(10)).foregroundStyle(HS.textMuted).frame(maxWidth: .infinity) }
            }
            ForEach(0..<7, id: \.self) { day in
                HStack(spacing: 4) {
                    T(["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][day]).font(.hs(10)).foregroundStyle(HS.textMuted).frame(width: 34, alignment: .leading)
                    ForEach(0..<4, id: \.self) { w in
                        let n = map.cells[day][w]
                        let a = n == 0 || map.peak == 0 ? 0.05 : 0.2 + 0.7 * Double(n) / Double(map.peak)
                        ZStack {
                            RoundedRectangle(cornerRadius: 6).fill(n == 0 ? HS.overlay(a) : FreedomColor.help.opacity(a))
                            if n > 0 { D("\(n)").font(.hs(11, .semibold)).foregroundStyle(HS.text) }
                        }
                        .frame(maxWidth: .infinity).frame(height: 28)
                    }
                }
            }
            D(tr("Darker means more. Based on {0} urges and slips you logged. Morning is 5 a.m.–noon, afternoon to 5, evening to 9, night 9 p.m.–5 a.m.").replacingOccurrences(of: "{0}", with: "\(map.total)"))
                .font(.hs(11)).foregroundStyle(HS.textMuted)
        }
    }
}

struct WeeksCard: View {
    let weeks: [WeekBucket]
    var body: some View {
        let peak = max(1, weeks.map(\.hard).max() ?? 1)
        FreedomCard(title: "The last eight weeks") {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { _, w in
                    VStack(spacing: 2) {
                        Spacer(minLength: 0)
                        if w.hard > 0 { D("\(w.hard)").font(.hs(10)).foregroundStyle(HS.textMuted) }
                        if w.hard == 0 {
                            Rectangle().fill(HS.overlay(0.12)).frame(height: 2)
                        } else {
                            let h = 60 * CGFloat(w.hard) / CGFloat(peak)
                            VStack(spacing: 0) {
                                if w.slips > 0 { Rectangle().fill(FreedomColor.slip).frame(height: h * CGFloat(w.slips) / CGFloat(w.hard)) }
                                if w.hard - w.slips > 0 { Rectangle().fill(FreedomColor.held).frame(height: h * CGFloat(w.hard - w.slips) / CGFloat(w.hard)) }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 86)
            T("Oldest week on the left, this week on the right. Blue is urges you rode out or reached out through; amber is slips. Logging more also raises the count, so read it kindly.")
                .font(.hs(11)).foregroundStyle(HS.textMuted)
        }
    }
}

// MARK: - Setup

enum FreedomSetupStep { case intro, kind, since, why, person, done }

struct FreedomSetupFlow: View {
    let firstTime: Bool
    let onDone: () -> Void
    @ObservedObject private var freedom = FreedomStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var step: FreedomSetupStep
    @State private var kind: FreedomKind?
    @State private var custom = ""
    @State private var nickname = ""
    @State private var daysFree = 0
    @State private var why = ""
    @State private var personName = FreedomStore.shared.state.trusted?.name ?? ""
    @State private var personPhone = FreedomStore.shared.state.trusted?.phone ?? ""
    @State private var reminderOn = true

    init(firstTime: Bool, onDone: @escaping () -> Void) {
        self.firstTime = firstTime
        self.onDone = onDone
        _step = State(initialValue: firstTime ? .intro : .kind)
    }

    private var adding: Bool { !firstTime }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { back() } label: {
                    Image(systemName: "chevron.left").font(.scaled(17, weight: .semibold)).foregroundStyle(HS.text)
                        .frame(width: 40, height: 40).background(Circle().fill(HS.cardFill))
                }
                .buttonStyle(.plain).accessibilityLabel(tr("Back"))
                T(adding ? "Add another" : "Freedom").font(.hs(20, .bold)).foregroundStyle(HS.text)
                Spacer()
            }
            .padding(.horizontal, 12).padding(.top, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch step {
                    case .intro: intro
                    case .kind: kindStep
                    case .since: sinceStep
                    case .why: whyStep
                    case .person: personStep
                    case .done: doneStep
                    }
                }
                .padding(.horizontal, 22).padding(.top, 12)
            }
            Button(action: next) {
                T(buttonLabel).font(.hs(16, .bold)).foregroundStyle(ready ? HS.onGold : HS.textMuted).frame(maxWidth: .infinity).padding(.vertical, 16)
                    .background(Capsule().fill(ready ? HS.goldFill : AnyShapeStyle(HS.overlay(0.08))))
            }
            .buttonStyle(.plain).disabled(!ready)
            .padding(.horizontal, 22).padding(.bottom, 28)
        }
    }

    private var ready: Bool { step != .kind || (kind != nil && (kind != .OTHER || !custom.trimmingCharacters(in: .whitespaces).isEmpty)) }
    private var buttonLabel: String {
        switch step {
        case .intro: "Get started"
        case .why: why.trimmingCharacters(in: .whitespaces).isEmpty ? "Skip" : "Continue"
        case .person: personPhone.trimmingCharacters(in: .whitespaces).isEmpty ? "Skip for now" : "Continue"
        case .done: adding ? "Done" : "Open Freedom"
        default: "Continue"
        }
    }

    private func back() {
        switch step {
        case .intro: dismiss()
        case .kind: if adding { dismiss() } else { step = .intro }
        case .since: step = .kind
        case .why: step = .since
        case .person: step = .why
        case .done: finishFlow()
        }
    }

    private func next() {
        switch step {
        case .intro: step = .kind
        case .kind: step = .since
        case .since: step = .why
        case .why: if adding && freedom.state.trusted != nil { finish(); step = .done } else { step = .person }
        case .person: finish(); step = .done
        case .done: finishFlow()
        }
    }

    private func finishFlow() { if adding { dismiss() } else { onDone() } }

    private func finish() {
        guard let k = kind else { return }
        let now = Freedom.nowMs
        let st = FreedomStruggle(id: FreedomStore.newId(), kind: k, customName: String(custom.trimmingCharacters(in: .whitespaces).prefix(60)),
                                 nickname: String(nickname.trimmingCharacters(in: .whitespaces).prefix(40)),
                                 why: String(why.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)),
                                 createdMs: now, streakStartMs: now - Int64(daysFree) * Freedom.dayMs)
        let phone = personPhone.trimmingCharacters(in: .whitespaces)
        let person = phone.filter(\.isNumber).count >= 7 ? TrustedPerson(name: String(personName.trimmingCharacters(in: .whitespaces).prefix(60)), phone: String(phone.prefix(30))) : nil
        let reminder = reminderOn
        freedom.update { s in
            s.struggles = Array((s.struggles + [st]).suffix(Freedom.maxStruggles))
            s.activeId = st.id
            if let person { s.trusted = person }
            if !adding { s.reminderHour = reminder ? 21 : -1 }
        }
        if !adding && reminder { Task { _ = await FreedomReminder.requestPermission(); FreedomReminder.schedule(freedom.state) } }
    }

    private func title(_ t: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            T(t).font(.hs(24, .bold)).foregroundStyle(HS.text)
            T(sub).font(.hs(13)).foregroundStyle(HS.textMuted)
        }
    }

    private func field(_ label: String, _ text: Binding<String>, _ placeholder: String, max: Int, phone: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            T(label).font(.hs(12)).foregroundStyle(HS.textMuted)
            TextField(tr(placeholder), text: text)
                .keyboardType(phone ? .phonePad : .default)
                .font(.hs(15)).padding(12).background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                .onChange(of: text.wrappedValue) { v in if v.count > max { text.wrappedValue = String(v.prefix(max)) } }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 14) {
            D("🕊️").font(.scaled(44))
            T("Break free, one day at a time").font(.hs(26, .bold)).foregroundStyle(HS.text)
            T("Freedom helps you fight a habit or addiction with God's help: a counter, a guided session for hard moments, honest check-ins, Scripture and real help when you need it.")
                .font(.hs(15)).foregroundStyle(HS.textSecondary)
            FreedomCard(title: "🔒 It's completely private") {
                T("What you share here stays on this phone, encrypted. It never shows up anywhere else in HolySteps, and it's left out of backups. You can add a lock and erase it any time.")
                    .font(.hs(13)).foregroundStyle(HS.textMuted)
            }
        }
    }

    private var kindStep: some View {
        let taken = freedom.state.struggles.map(\.kind).filter { $0 != .OTHER && $0 != .PRIVATE }
        return VStack(alignment: .leading, spacing: 8) {
            title("What do you want freedom from?", "This is how Freedom knows how to help. Only you will see it.")
            // Teen Mode (§4A): gambling, alcohol and drugs aren't separate journeys (adult norms); "Something else" covers them.
            ForEach(FreedomKind.allCases.filter { !taken.contains($0) && !(TeenProfile.isTeen && FreedomKind.teenHidden.contains($0)) }) { k in
                let sel = kind == k
                Button { kind = k } label: {
                    HStack(spacing: 12) {
                        D(sel ? "●" : "○").foregroundStyle(sel ? HS.faith : HS.textMuted)
                        T(k.label).font(.hs(15, sel ? .semibold : .regular)).foregroundStyle(HS.text)
                        Spacer()
                    }
                    .padding(.horizontal, 16).padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 14).fill(sel ? HS.faith.opacity(0.2) : HS.cardFill))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(sel ? HS.faith : HS.overlay(0.06), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(sel ? .isSelected : [])
            }
            if kind == .OTHER { field("What is it?", $custom, "In your own words", max: 60) }
            if kind != nil {
                field("A private name for it (optional)", $nickname, "e.g. Goliath, the habit", max: 40)
                T("If you add one, Freedom uses it instead.").font(.hs(11)).foregroundStyle(HS.textMuted)
            }
        }
    }

    private var sinceStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            title("How long have you been free?", "Starting today is a strong place to start.")
            HStack(spacing: 20) {
                Spacer()
                stepper("minus") { daysFree = max(0, daysFree - 1) }
                VStack {
                    D("\(daysFree)").font(.hs(52, .bold)).foregroundStyle(HS.text).monospacedDigit()
                    T(daysFree == 1 ? "day" : "days").font(.hs(14)).foregroundStyle(HS.textMuted)
                }
                .frame(width: 150)
                stepper("plus") { daysFree = min(3650, daysFree + 1) }
                Spacer()
            }
            ChipLayout(spacing: 8) {
                ForEach([(0, "Starting today"), (1, "1 day"), (7, "1 week"), (30, "30 days"), (90, "90 days"), (365, "1 year")], id: \.0) { item in
                    FreedomChip(label: item.1, selected: daysFree == item.0) { daysFree = item.0 }
                }
            }
        }
    }

    private func stepper(_ symbol: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Image(systemName: symbol).font(.scaled(22)).foregroundStyle(HS.text).frame(width: 52, height: 52).background(Circle().fill(HS.overlay(0.08)))
        }
        .buttonStyle(.plain)
    }

    private var whyStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("Why do you want to be free?", "You'll see this when it's hard. Optional.")
            FreedomWhyField(text: $why)
        }
    }

    private var personStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            title("Who can you reach out to?", "One tap calls or texts them when it's hard. Optional.")
            Button { FreedomContactPicker.shared.pick { n, p in personName = String(n.prefix(60)); personPhone = String(p.prefix(30)) } } label: {
                T("Choose from contacts").font(.hs(15)).foregroundStyle(HS.text).frame(maxWidth: .infinity).padding(.vertical, 13)
                    .background(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.overlay(0.2)))
            }
            .buttonStyle(.plain)
            field("Name", $personName, "e.g. Pastor Mike", max: 60)
            field("Phone number", $personPhone, "", max: 30, phone: true)
            FreedomCard {
                T("What they'll get if you tap Text:").font(.hs(12)).foregroundStyle(HS.textMuted)
                D("“" + tr(Freedom.trustedText) + "”").font(.custom("Fraunces-Medium", size: 14)).foregroundStyle(HS.text)
                T("Nothing more, unless you add it.").font(.hs(11)).foregroundStyle(HS.textMuted)
            }
        }
    }

    private var doneStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            T("✓ You're set").font(.hs(26, .bold)).foregroundStyle(FreedomColor.free)
            T("God is with you in this. So is Freedom.").font(.hs(15)).foregroundStyle(HS.textSecondary)
            FreedomCard(title: "When an urge hits") {
                T("Press and hold the HolySteps icon and tap Need help now, or open Freedom in the Faith tab.").font(.hs(13)).foregroundStyle(HS.textMuted)
            }
            if !adding {
                FreedomCard {
                    Toggle(isOn: Binding(get: { reminderOn }, set: { on in
                        reminderOn = on
                        freedom.update { $0.reminderHour = on ? 21 : -1 }
                        if on { Task { _ = await FreedomReminder.requestPermission(); FreedomReminder.schedule(freedom.state) } }
                    })) {
                        VStack(alignment: .leading, spacing: 2) {
                            T("Evening check-in").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                            T("A quiet reminder at 9 PM. It never says what it's about.").font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                    }
                    .tint(HS.goldButton)
                    Divider()
                    FreedomLockToggle()
                }
            }
        }
    }
}

/// Turning the lock on asks for Face ID or the passcode once, so the person knows it works.
struct FreedomLockToggle: View {
    @ObservedObject private var freedom = FreedomStore.shared
    var body: some View {
        let secure = FreedomLock.deviceSecure
        Toggle(isOn: Binding(get: { freedom.state.lockEnabled && secure }, set: { on in
            if on {
                FreedomLock.shared.authenticate { ok, _ in
                    if ok { FreedomLock.shared.markUnlocked(); freedom.update { $0.lockEnabled = true } }
                }
            } else {
                freedom.update { $0.lockEnabled = false }
            }
        })) {
            VStack(alignment: .leading, spacing: 2) {
                T("Lock Freedom").font(.hs(14, .semibold)).foregroundStyle(secure ? HS.text : HS.textMuted)
                T(secure ? "Opens with Face ID, Touch ID or your passcode." : "Set a passcode on your iPhone first.").font(.hs(12)).foregroundStyle(HS.textMuted)
            }
        }
        .tint(HS.goldButton)
        .disabled(!secure)
    }
}

/// "Add another" from settings.
struct FreedomAddStruggleView: View {
    var body: some View {
        ZStack {
            HSBackground()
            FreedomGate { FreedomSetupFlow(firstTime: false) {} }
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

// MARK: - Settings

struct FreedomSettingsView: View {
    @ObservedObject private var freedom = FreedomStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var editing: FreedomStruggle?
    @State private var removing: FreedomStruggle?
    @State private var editPerson = false
    @State private var confirmErase = false
    @State private var erasing = false
    @State private var nick = ""
    @State private var why = ""
    @State private var name = ""
    @State private var phone = ""

    var body: some View {
        let fs = freedom.state
        let now = Freedom.nowMs
        ZStack {
            HSBackground()
            FreedomGate {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        T("Freedom settings").font(.hs(26, .bold)).foregroundStyle(HS.text).padding(.top, 58)
                        FreedomSaveFailedNotice()
                        FreedomCard(title: "What you're working on") {
                            ForEach(fs.struggles) { s in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        D(tr(s.displayName).prefix(1).uppercased() + tr(s.displayName).dropFirst()).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                        D(tr("{0} days · best {1}").replacingOccurrences(of: "{0}", with: "\(s.currentDays(now))").replacingOccurrences(of: "{1}", with: "\(s.bestDays(now))"))
                                            .font(.hs(12)).foregroundStyle(HS.textMuted)
                                    }
                                    Spacer()
                                    FreedomSmallAction(label: "Edit") { nick = s.nickname; why = s.why; editing = s }
                                    FreedomSmallAction(label: "Remove") { removing = s }
                                }
                            }
                            if fs.struggles.count < Freedom.maxStruggles {
                                NavigationLink { FreedomAddStruggleView() } label: { T("+ Add another").font(.hs(14, .semibold)).foregroundStyle(HS.faith) }
                            }
                        }
                        FreedomCard(title: "Someone you trust") {
                            if let p = fs.trusted { D((p.name.isEmpty ? tr("No name") : p.name) + " · " + p.phone).font(.hs(14)).foregroundStyle(HS.text) }
                            else { T("Not set yet").font(.hs(14)).foregroundStyle(HS.textMuted) }
                            HStack(spacing: 8) {
                                FreedomSmallAction(label: fs.trusted == nil ? "Add" : "Change") { name = fs.trusted?.name ?? ""; phone = fs.trusted?.phone ?? ""; editPerson = true }
                                if fs.trusted != nil { FreedomSmallAction(label: "Remove") { freedom.update { $0.trusted = nil } } }
                            }
                        }
                        FreedomCard(title: "Privacy") {
                            FreedomLockToggle()
                            Divider()
                            Toggle(isOn: Binding(get: { fs.showOnHome }, set: { v in freedom.update { $0.showOnHome = v } })) {
                                VStack(alignment: .leading, spacing: 2) {
                                    T("Show my day count on Home").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                    T("Shows “Freedom · Day 12” on your Home screen. Never what it's about.").font(.hs(12)).foregroundStyle(HS.textMuted)
                                }
                            }
                            .tint(HS.goldButton)
                        }
                        FreedomCard(title: "Evening check-in") {
                            T("A quiet reminder if you haven't checked in. It never says what it's about.").font(.hs(12)).foregroundStyle(HS.textMuted)
                            ChipLayout(spacing: 8) {
                                ForEach([(-1, "Off"), (19, "7 PM"), (20, "8 PM"), (21, "9 PM"), (22, "10 PM"), (23, "11 PM")], id: \.0) { item in
                                    let h = item.0
                                    FreedomChip(label: item.1, selected: fs.reminderHour == h) {
                                        freedom.update { $0.reminderHour = h }
                                        if h >= 0 { Task { _ = await FreedomReminder.requestPermission(); FreedomReminder.schedule(freedom.state) } }
                                    }
                                }
                            }
                        }
                        FreedomCard(title: "Help in a hurry") {
                            T("Press and hold the HolySteps icon and tap Need help now. It opens the guided session straight away, even when Freedom is locked.")
                                .font(.hs(13)).foregroundStyle(HS.textMuted)
                        }
                        FreedomCard(title: "Your data") {
                            T("Everything in Freedom stays on this phone, encrypted with a key that never leaves it. It's left out of backups, so it won't move to a new phone.")
                                .font(.hs(13)).foregroundStyle(HS.textMuted)
                            Button { confirmErase = true } label: {
                                T("Erase Freedom data").font(.hs(13, .semibold)).foregroundStyle(HS.ink(0xF87171))
                                    .padding(.horizontal, 14).padding(.vertical, 8).background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0xEF4444).opacity(0.14)))
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer().frame(height: 60)
                    }
                    .padding(.horizontal, 20)
                }
            }
            if erasing {
                Color.black.opacity(0.4).ignoresSafeArea()
                VStack(spacing: 12) { ProgressView(); T("Removing everything from this phone.").font(.hs(14)).foregroundStyle(HS.text) }
                    .padding(24).background(RoundedRectangle(cornerRadius: 16).fill(HS.solidSurface))
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .hsBackButton()
        .sheet(item: $editing) { s in
            HSSheet(title: s.kind.label) {
                VStack(alignment: .leading, spacing: 14) {
                    T("Private name (optional)").font(.hs(12)).foregroundStyle(HS.textMuted)
                    TextField(tr("e.g. Goliath"), text: $nick).font(.hs(15)).padding(12).background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                        .onChange(of: nick) { v in if v.count > 40 { nick = String(v.prefix(40)) } }
                    FreedomWhyField(text: $why)
                    GoldButton(title: "Save") {
                        let n = String(nick.trimmingCharacters(in: .whitespaces).prefix(40)), w = String(why.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
                        freedom.update { st in if let i = st.struggles.firstIndex(where: { $0.id == s.id }) { st.struggles[i].nickname = n; st.struggles[i].why = w } }
                        editing = nil
                    }
                    Spacer()
                }
                .padding(24)
            }
        }
        .sheet(isPresented: $editPerson) {
            HSSheet(title: "Someone you trust") {
                VStack(alignment: .leading, spacing: 12) {
                    Button { FreedomContactPicker.shared.pick { n, p in name = String(n.prefix(60)); phone = String(p.prefix(30)) } } label: {
                        T("Choose from contacts").font(.hs(15)).foregroundStyle(HS.text).frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.overlay(0.2)))
                    }
                    .buttonStyle(.plain)
                    TextField(tr("Name"), text: $name).font(.hs(15)).padding(12).background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                    TextField(tr("Phone number"), text: $phone).keyboardType(.phonePad).font(.hs(15)).padding(12).background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                    GoldButton(title: "Save") {
                        let p = TrustedPerson(name: String(name.trimmingCharacters(in: .whitespaces).prefix(60)), phone: String(phone.trimmingCharacters(in: .whitespaces).prefix(30)))
                        freedom.update { $0.trusted = p }
                        editPerson = false
                    }
                    .disabled(phone.filter(\.isNumber).count < 7)
                    .opacity(phone.filter(\.isNumber).count < 7 ? 0.5 : 1)
                    Spacer()
                }
                .padding(24)
            }
        }
        .alert(D(tr("Remove") + " " + tr(removing?.displayName ?? "") + "?"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button(tr("Remove"), role: .destructive) {
                guard let s = removing else { return }
                let last = freedom.state.struggles.count <= 1
                freedom.update { st in
                    st.struggles.removeAll { $0.id == s.id }
                    st.checkIns.removeAll { $0.struggleId == s.id }
                    st.urges.removeAll { $0.struggleId == s.id }
                    if st.activeId == s.id { st.activeId = "" }
                }
                removing = nil
                if last { dismiss() }
            }
            Button(tr("Keep"), role: .cancel) { removing = nil }
        } message: { T("Its counter, check-ins and urge log are deleted from this phone. This can't be undone.") }
        .alert(tr("Erase Freedom data?"), isPresented: $confirmErase) {
            Button(tr("Erase everything"), role: .destructive) {
                erasing = true
                Task {
                    // Ends any accountability partnership first, so nothing shared stays on the server.
                    _ = await PartnerModel.shared.leave()
                    freedom.erase()
                    erasing = false
                    dismiss()
                }
            }
            Button(tr("Cancel"), role: .cancel) {}
        } message: { T("Every counter, check-in, urge log and setting in Freedom is deleted from this phone, along with its encryption key. This can't be undone.") }
    }
}

// MARK: - 30-day plan

struct FreedomPlanView: View {
    @ObservedObject private var freedom = FreedomStore.shared
    var body: some View {
        ZStack {
            HSBackground()
            FreedomGate {
                if let a = freedom.state.active, let plan = FreedomPlans.plan(for: a.kind) { content(a, plan) }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .hsBackButton()
    }

    private func content(_ a: FreedomStruggle, _ plan: FreedomPlan) -> some View {
        let today = AppStore.dayKey()
        let readToday = a.planLastRead == today
        let index = min(29, max(0, a.planDay == 0 ? 0 : a.planDay - 1))
        let entry = plan.days[index]
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                D(tr(plan.title) + " · " + tr("Day") + " \(index + 1)").font(.hs(20, .bold)).foregroundStyle(HS.text).padding(.top, 58)
                FreedomCard {
                    D(tr(entry.title)).font(.hs(18, .bold)).foregroundStyle(HS.text)
                    D(tr("Day {0} of 30").replacingOccurrences(of: "{0}", with: "\(index + 1)") + " · " + tr(plan.subtitle)).font(.hs(12)).foregroundStyle(HS.textMuted)
                    ProgressView(value: Double(index + 1) / 30).tint(FreedomColor.free)
                }
                FreedomCard(title: "📖 " + entry.reference) {
                    D(tr(entry.verse)).font(.custom("Fraunces-Medium", size: 15)).foregroundStyle(HS.text).lineSpacing(5)
                }
                FreedomCard(title: "Reflection") { D(tr(entry.reflection)).font(.hs(14)).foregroundStyle(HS.textSecondary).lineSpacing(4) }
                FreedomCard(title: "🙏 Prayer") { D(tr(entry.prayer)).font(.custom("Fraunces-Medium", size: 14)).foregroundStyle(HS.textSecondary).lineSpacing(4) }
                FreedomCard(title: "Today's step") { D(tr(entry.step)).font(.hs(14)).foregroundStyle(HS.text) }
                if readToday {
                    D("✓ " + tr("Done for today")).font(.hs(14, .semibold)).foregroundStyle(HS.gold)
                        .frame(maxWidth: .infinity).padding(.vertical, 16)
                        .background(RoundedRectangle(cornerRadius: 16).fill(HS.goldButton.opacity(0.12)))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HS.gold.opacity(0.4)))
                } else {
                    Button {
                        // One read a day, decided on the saved state, so a double tap can't earn twice.
                        let earned = freedom.updateReturning { s -> Bool in
                            guard let i = s.struggles.firstIndex(where: { $0.id == a.id }), s.struggles[i].planLastRead != today else { return false }
                            s.struggles[i].planDay = min(30, s.struggles[i].planDay == 0 ? 1 : s.struggles[i].planDay + 1)
                            s.struggles[i].planLastRead = today
                            return true
                        }
                        if earned { Points.award(Freedom.planPoints) }
                    } label: {
                        D(a.planDay == 0 ? tr("Start the plan · Mark day 1 read")
                          : tr("Mark day {0} read").replacingOccurrences(of: "{0}", with: "\(index + 1)"))
                            .font(.hs(15, .bold)).foregroundStyle(HS.onGold).frame(maxWidth: .infinity).padding(.vertical, 16)
                            .background(GoldSatin(shape: Capsule()))
                    }
                    .buttonStyle(.plain)
                }
                if a.planDay >= 30 {
                    VStack(spacing: 6) {
                        T("🎉 Plan complete!").font(.hs(20, .bold)).foregroundStyle(.white)
                        T("You've walked all 30 days. Keep going — the streak matters more than the plan.").font(.hs(13)).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(20)
                    .background(RoundedRectangle(cornerRadius: 16).fill(LinearGradient(colors: [Color(hex: 0x2D1B69), Color(hex: 0x134E4A)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                }
                Spacer().frame(height: 60)
            }
            .padding(.horizontal, 20)
        }
    }
}

// MARK: - Outside Freedom: the Home card and the onboarding invitation

/// Optional Home card (only the day count, never what it's about) and, for people who chose "Break free from a habit"
/// during onboarding, a one-time invitation to start (Android's FreedomHomeCard and FreedomInviteCard).
struct FreedomHomeCards: View {
    let onOpen: () -> Void
    @ObservedObject private var freedom = FreedomStore.shared
    var body: some View {
        let fs = freedom.state
        if fs.showOnHome, let a = fs.active {
            let now = Freedom.nowMs
            let c = Freedom.counter(a.cleanMs(now))
            let next = Freedom.nextMilestone(a.currentDays(now))
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    D("🕊️").font(.scaled(26))
                    VStack(alignment: .leading, spacing: 2) {
                        T("Freedom").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                        D("\(c.0) " + tr(c.1) + (next.map { " · " + tr("next:") + " " + tr(Freedom.milestoneLabel($0)) } ?? "")).font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(HS.textMuted)
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(FreedomColor.free.opacity(0.25), lineWidth: 1))
            }
            .buttonStyle(.plain)
        } else if !fs.isSetUp && !fs.inviteDismissed && Profile.goals.contains(Profile.freedomGoal) {
            VStack(alignment: .leading, spacing: 8) {
                T("🕊️ Ready to break free?").font(.hs(16, .bold)).foregroundStyle(.white)
                T("Freedom is private help for hard habits. It stays on this phone, encrypted.").font(.hs(13)).foregroundStyle(.white.opacity(0.85))
                HStack(spacing: 10) {
                    Button(action: onOpen) {
                        T("Start").font(.hs(13, .bold)).foregroundStyle(FreedomColor.night).padding(.horizontal, 16).padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 10).fill(.white))
                    }
                    Button { freedom.update { $0.inviteDismissed = true } } label: {
                        T("Not now").font(.hs(13)).foregroundStyle(.white.opacity(0.8)).padding(.horizontal, 12).padding(.vertical, 8)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(LinearGradient(colors: [Color(hex: 0x2D1B69), Color(hex: 0x134E4A)], startPoint: .topLeading, endPoint: .bottomTrailing)))
        }
    }
}
