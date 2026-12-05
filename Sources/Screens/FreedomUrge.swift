import SwiftUI

// ═══════════════════════════════════════════════════════════════════════════════
// "I need help now" and "after a slip" (Android's FreedomUrgeScreen and FreedomSlipScreen).
//
// Opened from inside an unlocked Freedom, the urge screen counts as part of it. Opened cold (the icon's quick action)
// while Freedom is locked, it helps right away but stays neutral — the general session and crisis guidance — until
// the person unlocks.
// ═══════════════════════════════════════════════════════════════════════════════

/// Plays a guided urge session: Grace's voice from the "freedom" pack when it's on the phone, otherwise the captions
/// alone at a reading pace (the phone's own voice is never used, as elsewhere in HolySteps).
@MainActor
final class FreedomUrgeSession: ObservableObject {
    @Published private(set) var caption = ""
    @Published private(set) var breath: String?
    @Published private(set) var breathScale: CGFloat = 0.6
    @Published private(set) var playing = false
    @Published private(set) var finished = false
    @Published private(set) var progress: Double = 0
    private var steps: [Freedom.UrgeStep] = []
    private var index = 0
    private var task: Task<Void, Never>?

    func start(_ family: UrgeFamily) {
        task?.cancel()
        steps = Freedom.urgeScript(family)
        index = 0; progress = 0; finished = false; caption = ""; breath = nil
        resume()
    }

    func toggle() { playing ? pause() : resume() }

    func pause() {
        playing = false
        task?.cancel(); task = nil
        GraceVoice.stop()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func resume() {
        guard !finished, !steps.isEmpty else { return }
        playing = true
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task { await run() }
    }

    func stop() { pause(); steps = [] }

    private func wait(_ seconds: Double) async -> Bool {
        try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
        return !Task.isCancelled
    }

    private func run() async {
        while index < steps.count {
            if Task.isCancelled { return }
            switch steps[index] {
            case .say(let line):
                breath = nil
                caption = tr(line)
                let started = Date()
                let spoken = await GraceVoice.say(line, pack: "freedom")
                // Paused mid-line: the same line plays again on resume.
                if Task.isCancelled { return }
                if !spoken {
                    let read = Double(line.split(separator: " ").count) / 2.6 + 1.5
                    guard await wait(read - Date().timeIntervalSince(started)) else { return }
                }
            case .pause(let s):
                guard await wait(s) else { return }
            case .breathe(let n):
                for _ in 0..<n {
                    breath = tr("Breathe in")
                    withAnimation(.easeInOut(duration: 4)) { breathScale = 1 }
                    guard await wait(4) else { return }
                    breath = tr("Breathe out")
                    withAnimation(.easeInOut(duration: 6)) { breathScale = 0.6 }
                    guard await wait(6) else { return }
                }
                breath = nil
            }
            index += 1
            progress = Double(index) / Double(max(1, steps.count))
        }
        playing = false
        finished = true
        UIApplication.shared.isIdleTimerDisabled = false
    }
}

private struct UrgeGlassButton: View {
    let label: String
    let tap: () -> Void
    var body: some View {
        Button(action: tap) {
            D(label).font(.hs(14, .semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity).padding(.horizontal, 14).padding(.vertical, 13)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.14)))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct FreedomUrgeView: View {
    /// Opened from the home-screen quick action rather than from inside Freedom.
    let cold: Bool
    enum Phase { case start, session, log, done, slip }

    @ObservedObject private var freedom = FreedomStore.shared
    @ObservedObject private var lock = FreedomLock.shared
    @ObservedObject private var partner = PartnerModel.shared
    @StateObject private var session = FreedomUrgeSession()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var phase: Phase = .start
    @State private var reachedOut = false
    @State private var partnerMsg = ""
    @State private var intensity = 0
    @State private var triggers: Set<UrgeTrigger> = []
    @State private var tick = 0
    @State private var inside = false
    /// Freedom as it was before Save, so the urge just saved can be taken back.
    @State private var beforeSave: FreedomState?

    private var locked: Bool { _ = tick; return lock.isLocked(freedom.state) }
    private var active: FreedomStruggle? { locked ? nil : freedom.state.active }
    private var kind: FreedomKind? { active?.kind }

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(colors: [Color(hex: 0x0B0718), Color(hex: 0x1B1340), Color(hex: 0x0B0718)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                if phase == .slip {
                    FreedomSlipContent(onClose: { dismiss() })
                } else {
                    VStack(spacing: 0) {
                        HStack {
                            Button { phase == .session ? okayNow() : dismiss() } label: {
                                Image(systemName: "xmark").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white).frame(width: 44, height: 44)
                            }
                            .accessibilityLabel(tr("Close"))
                            Spacer()
                        }
                        .padding(.horizontal, 8).padding(.top, 8)
                        switch phase {
                        case .start: startPhase
                        case .session: sessionPhase
                        case .log: logPhase
                        default: donePhase
                        }
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .environment(\.colorScheme, .dark)
        .onAppear {
            inside = !lock.isLocked(freedom.state)
            if inside { lock.enter() }
        }
        .onDisappear {
            if inside { lock.leave() }
            session.stop()
        }
        .onChange(of: scenePhase) { _, p in
            if p == .background { lock.backgrounded() }
            if p == .active { lock.foregrounded(); tick += 1 }
        }
        .onChange(of: session.finished) { _, done in
            if done && phase == .session { phase = active != nil ? .log : .done }
        }
    }

    private func begin() {
        session.start(kind?.family ?? .GENERAL)
        phase = .session
    }

    private func okayNow() {
        session.stop()
        phase = active != nil ? .log : .done
    }

    private func callTrusted() { if let p = freedom.state.trusted { reachedOut = true; FreedomLinks.call(p.phone) } }
    private func textTrusted() { if let p = freedom.state.trusted { reachedOut = true; FreedomLinks.text(p.phone, tr(Freedom.trustedText)) } }

    /// One tap asks the accountability partner to pray or call. Reaching out counts as reaching out.
    private func messagePartner() {
        guard partnerMsg != tr("Sent ✓") else { return }
        Task {
            switch await partner.send(.STRUGGLING, PartnerText.struggling) {
            case .sent, .alreadySent: reachedOut = true; partnerMsg = tr("Sent ✓")
            case .failed: partnerMsg = tr("Couldn't send. Try again, or call someone.")
            }
        }
    }

    private var startPhase: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                T("You don't have to act on this.").font(.hs(28, .bold)).foregroundStyle(.white)
                T("Urges rise, peak and pass. Let's ride this one out together.").font(.hs(15)).foregroundStyle(.white.opacity(0.85))
                Button(action: begin) {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                        D(tr("Ride it out with me") + " · \(Freedom.urgeMinutes(kind?.family ?? .GENERAL)) " + tr("min")).font(.hs(16, .bold))
                    }
                    .foregroundStyle(FreedomColor.night).frame(maxWidth: .infinity).padding(.vertical, 18)
                    .background(Capsule().fill(.white))
                }
                .buttonStyle(.plain).padding(.top, 10)
                T("Headphones help if you're not alone.").font(.hs(12)).foregroundStyle(.white.opacity(0.6)).frame(maxWidth: .infinity)
                if let p = freedom.state.trusted {
                    let who = locked ? tr("your person") : (p.name.isEmpty ? tr("them") : p.name)
                    HStack(spacing: 10) {
                        UrgeGlassButton(label: tr("Call") + " " + who) { callTrusted() }
                        UrgeGlassButton(label: tr("Text") + " " + who) { textTrusted() }
                    }
                    .padding(.top, 8)
                }
                if partner.link != nil && !locked {
                    UrgeGlassButton(label: partnerMsg.isEmpty ? tr("Message my partner") : partnerMsg) { messagePartner() }
                }
                NavigationLink { WalkSetupView() } label: {
                    D(tr("Walk and pray")).font(.hs(14, .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 13)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.14)))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
                }
                .buttonStyle(.plain)
                NavigationLink { MusicView() } label: {
                    D(tr("Worship music")).font(.hs(14, .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 13)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.14)))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
                }
                .buttonStyle(.plain)
                if locked {
                    UrgeGlassButton(label: tr("Unlock for your own plan")) {
                        lock.authenticate { ok, _ in if ok { lock.markUnlocked(); tick += 1 } }
                    }
                }
                if let why = active?.why, !why.isEmpty {
                    T("Remember why").font(.hs(12)).foregroundStyle(.white.opacity(0.6)).padding(.top, 12)
                    D(why).font(.custom("Fraunces-Medium", size: 18)).foregroundStyle(.white)
                }
                FreedomVerseBlock(verse: kind.map { Freedom.profile($0).verses[0] } ?? Freedom.slipVerses[0], onDark: true).padding(.top, 12)
                T("Talk to someone now").font(.hs(12)).foregroundStyle(.white.opacity(0.6)).padding(.top, 12)
                HelplineRow(line: Freedom.helpCrisis, onDark: true)
                Button { okayNow() } label: { T("I'm okay now").font(.hs(15)).foregroundStyle(.white.opacity(0.8)) }
                    .buttonStyle(.plain).frame(maxWidth: .infinity).padding(.vertical, 12)
            }
            .padding(.horizontal, 24).padding(.bottom, 24)
        }
    }

    private var sessionPhase: some View {
        VStack(spacing: 0) {
            Spacer()
            if let b = session.breath {
                ZStack {
                    Circle().fill(Color.white.opacity(0.12)).frame(width: 220, height: 220).scaleEffect(session.breathScale)
                    D(b).font(.hs(22, .semibold)).foregroundStyle(.white)
                }
                .accessibilityElement(children: .combine)
            } else {
                D(session.caption).font(.custom("Fraunces-Medium", size: 20)).foregroundStyle(.white).multilineTextAlignment(.center)
                    .padding(.horizontal, 28).animation(.easeInOut, value: session.caption)
            }
            Spacer()
            VStack(spacing: 14) {
                ProgressView(value: session.progress).tint(.white)
                Button { session.toggle() } label: {
                    Image(systemName: session.playing ? "pause.fill" : "play.fill").font(.system(size: 28)).foregroundStyle(FreedomColor.night)
                        .frame(width: 64, height: 64).background(Circle().fill(.white))
                }
                .accessibilityLabel(tr(session.playing ? "Pause" : "Play"))
                if let p = freedom.state.trusted {
                    HStack(spacing: 10) {
                        UrgeGlassButton(label: locked ? tr("Call your person") : tr("Call") + " " + (p.name.isEmpty ? tr("them") : p.name)) { callTrusted() }
                        UrgeGlassButton(label: tr("Text")) { textTrusted() }
                    }
                }
                Button { okayNow() } label: { T("I'm okay now").font(.hs(15)).foregroundStyle(.white.opacity(0.8)) }.buttonStyle(.plain)
            }
            .padding(.horizontal, 24).padding(.bottom, 32)
        }
    }

    private var logPhase: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                T("You rode it out.").font(.hs(28, .bold)).foregroundStyle(.white)
                T("A quick note helps Freedom spot your hard moments. Optional, and only on this phone.").font(.hs(14)).foregroundStyle(.white.opacity(0.8))
                T("How strong was it?").font(.hs(14, .semibold)).foregroundStyle(.white).padding(.top, 12)
                HStack(spacing: 8) {
                    ForEach(1...5, id: \.self) { n in
                        let sel = intensity == n
                        Button { intensity = sel ? 0 : n } label: {
                            D("\(n)").font(.hs(16, .bold)).foregroundStyle(sel ? FreedomColor.night : .white).frame(maxWidth: .infinity).padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 12).fill(sel ? Color.white : Color.white.opacity(0.12)))
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(sel ? .isSelected : [])
                    }
                }
                HStack { T("Mild").font(.hs(11)); Spacer(); T("Very strong").font(.hs(11)) }.foregroundStyle(.white.opacity(0.6))
                T("What was going on?").font(.hs(14, .semibold)).foregroundStyle(.white).padding(.top, 10)
                ChipLayout(spacing: 8) {
                    ForEach(UrgeTrigger.allCases, id: \.self) { t in
                        let sel = triggers.contains(t)
                        Button { if sel { triggers.remove(t) } else { triggers.insert(t) } } label: {
                            T(t.label).font(.hs(13)).foregroundStyle(sel ? FreedomColor.night : .white).padding(.horizontal, 12).padding(.vertical, 8)
                                .background(Capsule().fill(sel ? Color.white : Color.white.opacity(0.12)))
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(sel ? .isSelected : [])
                    }
                }
                Button {
                    if let a = active {
                        let log = UrgeLog(atMs: Freedom.nowMs, struggleId: a.id, intensity: intensity, triggers: triggers, outcome: reachedOut ? .REACHED_OUT : .RODE_IT_OUT)
                        beforeSave = freedom.state
                        freedom.update { $0 = $0.withUrge(log) }
                    }
                    phase = .done
                } label: {
                    T("Save").font(.hs(16, .bold)).foregroundStyle(FreedomColor.night).frame(maxWidth: .infinity).padding(.vertical, 16).background(Capsule().fill(.white))
                }
                .buttonStyle(.plain).padding(.top, 14)
                Button { phase = .slip } label: { T("I gave in").font(.hs(15)).foregroundStyle(.white.opacity(0.8)) }
                    .buttonStyle(.plain).frame(maxWidth: .infinity).padding(.vertical, 12)
            }
            .padding(.horizontal, 24).padding(.bottom, 24)
        }
    }

    private var donePhase: some View {
        VStack(spacing: 12) {
            Spacer()
            D("🕊️").font(.system(size: 48))
            T("Well done.").font(.hs(28, .bold)).foregroundStyle(.white)
            T("Each urge you ride out makes the next one easier to face.").font(.hs(15)).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)
            FreedomVerseBlock(verse: Freedom.vRefuge, onDark: true).padding(.top, 6)
            Spacer()
            if let before = beforeSave {
                Button { freedom.update { $0 = before }; beforeSave = nil; phase = .log } label: {
                    T("Undo save").font(.hs(14)).foregroundStyle(.white.opacity(0.8))
                }
                .buttonStyle(.plain)
            }
            Button { dismiss() } label: {
                T("Done").font(.hs(16, .bold)).foregroundStyle(FreedomColor.night).frame(maxWidth: .infinity).padding(.vertical, 16).background(Capsule().fill(.white))
            }
            .buttonStyle(.plain).padding(.bottom, 28)
        }
        .padding(.horizontal, 24)
    }
}

// MARK: - After a slip

/// Freedom home's "Slipped": the slip screen on its own (behind the lock).
struct FreedomSlipView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ZStack {
                HSBackground()
                FreedomGate { FreedomSlipContent(onClose: { dismiss() }) }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}

struct FreedomSlipContent: View {
    let onClose: () -> Void
    @ObservedObject private var freedom = FreedomStore.shared
    @State private var triggers: Set<UrgeTrigger> = []
    @State private var change = ""
    @State private var done = false
    /// Freedom as it was before "Start again", so a slip logged by mistake can be taken back right after.
    @State private var beforeSlip: FreedomState?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Button(action: onClose) {
                        Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(HS.text)
                            .frame(width: 40, height: 40).background(Circle().fill(HS.cardFill))
                    }
                    .buttonStyle(.plain).accessibilityLabel(tr("Close"))
                    Spacer()
                }
                .padding(.top, 12)
                if let a = freedom.state.active {
                    if !done { slipForm(a) } else { backOnYourFeet(a) }
                }
                FreedomPrivacyFooter().padding(.top, 8)
                Spacer().frame(height: 40)
            }
            .padding(.horizontal, 22)
        }
        .background(HSBackground())
    }

    private func slipForm(_ a: FreedomStruggle) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            T("A slip is not the end of your story.").font(.hs(26, .bold)).foregroundStyle(HS.text)
            T("You were honest, and that matters. Let's see what happened and get you back up.").font(.hs(15)).foregroundStyle(HS.textSecondary)
            FreedomCard {
                FreedomVerseBlock(verse: Freedom.slipVerses[0])
                FreedomVerseBlock(verse: Freedom.slipVerses[2]).padding(.top, 8)
            }
            T("What was going on?").font(.hs(15, .semibold)).foregroundStyle(HS.text)
            ChipLayout(spacing: 8) {
                ForEach(UrgeTrigger.allCases, id: \.self) { t in
                    FreedomChip(label: t.label, selected: triggers.contains(t)) { if triggers.contains(t) { triggers.remove(t) } else { triggers.insert(t) } }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                T("One change for tomorrow").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                T("Pick one. Small and specific beats big and vague.").font(.hs(12)).foregroundStyle(HS.textMuted)
            }
            ForEach(Freedom.profile(a.kind).tips, id: \.self) { tip in
                let sel = change == tip
                Button { change = sel ? "" : tip } label: {
                    HStack(alignment: .top, spacing: 10) {
                        D(sel ? "●" : "○").foregroundStyle(sel ? HS.faith : HS.textMuted)
                        T(tip).font(.hs(13)).foregroundStyle(HS.text).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(sel ? HS.faith.opacity(0.2) : HS.cardFill))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(sel ? HS.faith : HS.overlay(0.06), lineWidth: 1))
                }
                .buttonStyle(.plain).accessibilityAddTraits(sel ? .isSelected : [])
            }
            FreedomCard(title: "Pray") {
                T(Freedom.slipPrayer).font(.custom("Fraunces-Medium", size: 14)).foregroundStyle(HS.textSecondary).lineSpacing(4)
                FreedomVerseBlock(verse: Freedom.slipVerses[1]).padding(.top, 6)
            }
            GoldButton(title: "Start again") { startAgain(a) }
        }
    }

    private func startAgain(_ a: FreedomStruggle) {
        let now = Freedom.nowMs
        let today = AppStore.dayKey()
        let tip = change
        let trig = triggers
        beforeSlip = freedom.state
        let first = freedom.updateReturning { s -> Bool in
            guard let st = s.struggles.first(where: { $0.id == a.id }) else { return false }
            let was = s.checkIn(for: st.id, on: today) == nil
            var next = st.slipped(now)
            if !tip.isEmpty { next.focusTip = tip }
            s = s.withStruggle(next)
                .withCheckIn(FreedomCheckIn(date: today, struggleId: st.id, status: .SLIPPED))
                .withUrge(UrgeLog(atMs: now, struggleId: st.id, intensity: 0, triggers: trig, outcome: .SLIPPED))
            return was
        }
        if first { ActivityLog.shared.add(.freedomCheckIn) }
        done = true
    }

    private func backOnYourFeet(_ a: FreedomStruggle) -> some View {
        let now = Freedom.nowMs
        return VStack(alignment: .leading, spacing: 14) {
            T("Back on your feet.").font(.hs(26, .bold)).foregroundStyle(HS.text)
            T("Your counter starts again, but you're not starting over. Every clean day still counts.").font(.hs(15)).foregroundStyle(HS.textSecondary)
            NavigationLink { MusicView() } label: {
                FreedomCard {
                    HStack {
                        Image(systemName: "music.note").foregroundStyle(HS.faith)
                        T("Worship to lift your head").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(HS.textMuted)
                    }
                }
            }
            .buttonStyle(.plain)
            HStack(spacing: 10) {
                FreedomStat(value: "\(a.totalCleanDays(now))", label: "Total clean days")
                FreedomStat(value: "\(a.bestDays(now))", label: "Best streak")
            }
            FreedomCard { FreedomVerseBlock(verse: Freedom.slipVerses[3]) }
            GoldButton(title: "Back to Freedom") { onClose() }
            if let before = beforeSlip {
                Button { freedom.update { $0 = before }; beforeSlip = nil; done = false } label: {
                    T("Undo: I didn't slip").font(.hs(14)).foregroundStyle(HS.gold).frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
