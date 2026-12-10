import SwiftUI

/// Android's Prayer Walk (SignatureScreens.kt PrayerWalkScreen): a guided walk with a new prayer focus every 3 minutes,
/// a live clock and the steps of this walk. Free; finishing earns a point a minute, or 10 + a point a minute (at most
/// 40) for a walk of 10 minutes or more, and counts toward "Prayer Walk · N done" on the Faith tab.
enum PrayerWalkCount {
    static var done: Int { UserDefaults.standard.integer(forKey: "prayerWalks") }
    static func add() { UserDefaults.standard.set(done + 1, forKey: "prayerWalks") }

    static let prompts = [
        "🙌 Praise — Thank God for one thing you can see right now.",
        "💔 Confess — Is there anything you need to lay down before Him?",
        "🏠 Family — Pray for each person in your home by name.",
        "🤝 Friends — Who is struggling? Lift them up as you walk.",
        "🌍 Your city — Pray for the streets and homes you pass.",
        "⛪ Church — Pray for your pastor and your church family.",
        "🧭 Guidance — Ask God for wisdom in one decision you face.",
        "💪 Strength — Ask for strength for what's ahead this week.",
        "🕊️ Peace — Breathe deeply. \"Be still, and know that I am God.\"",
        "❤️ Love — Ask God to help you love someone who is hard to love.",
    ]
}

struct PrayerWalkView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var steps = StepsModel.shared
    @State private var started = false
    @State private var running = false
    @State private var finished = false
    @State private var banked: TimeInterval = 0       // time from earlier running stretches
    @State private var spanStart = Date()             // when the current running stretch began
    @State private var now = Date()
    @State private var promptIndex = 0
    @State private var autoPrompts = 0
    @State private var startSteps = 0
    @State private var askLeave = false
    @State private var startedAt = Date()
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let prompts = PrayerWalkCount.prompts

    private var sensor: Bool { steps.available }
    private var elapsed: TimeInterval { banked + (running ? max(0, now.timeIntervalSince(spanStart)) : 0) }
    private var seconds: Int { Int(elapsed) }
    private var minutes: Int { seconds / 60 }
    /// If midnight passed mid-walk, today's count restarted from 0, so count from the start of the new day.
    private var stepsThisWalk: Int { started ? max(0, steps.today - (steps.today >= startSteps ? startSteps : 0)) : 0 }

    var body: some View {
        ZStack {
            // The app's own page (navy on Dark, ivory on Canvas Light), with gold as the one accent.
            HSBackground()
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "figure.walk").font(.scaled(13, weight: .semibold)).accessibilityHidden(true)
                    T("Prayer Walk").font(.hs(14, .bold))
                }
                .foregroundStyle(HS.gold).padding(.top, 16)
                Spacer().frame(height: 24)
                if finished { done } else { walking }
            }
            .padding(.horizontal, 24)
        }
        .navigationBarBackButtonHidden(started && !finished)
        .toolbar {
            if started && !finished {
                ToolbarItem(placement: .topBarLeading) {
                    Button { if seconds >= 60 { askLeave = true } else { dismiss() } } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel(tr("Back"))
                }
            }
        }
        // Leaving mid-walk used to drop the walk without a word. Past a minute, ask first.
        .alert(tr("Save this walk?"), isPresented: $askLeave) {
            Button(tr("Save walk")) { finish() }
            Button(tr("Keep walking"), role: .cancel) {}
            Button(tr("Discard"), role: .destructive) { dismiss() }
        } message: { D(tr("You've walked \(minutes) min. Save it before you leave?")) }
        .onReceive(tick) { t in
            guard running else { return }
            now = t
            let should = Int(elapsed / 180)
            while autoPrompts < should { promptIndex = (promptIndex + 1) % prompts.count; autoPrompts += 1 }
            if seconds % 15 == 0 { Task { await steps.refresh() } }
        }
        .task { await steps.refresh() }
        // Leaving the walk (Back, Discard, Done) ends any ambient sound with it.
        .onDisappear { AmbientAudio.shared.sessionEnded() }
    }

    @ViewBuilder private var walking: some View {
        D(String(format: "%02d:%02d", minutes, seconds % 60)).font(.scaled(64, weight: .heavy)).foregroundStyle(HS.text).monospacedDigit()
        D(sensor ? tr("\(stepsThisWalk.formatted()) steps this walk") : tr("≈ \((minutes * 100).formatted()) steps"))
            .font(.hs(15, .semibold)).foregroundStyle(HS.textMuted)
        Spacer().frame(height: 32)
        D(started ? tr(prompts[promptIndex])
          : tr("Press start, put your phone in your pocket, and walk. A new prayer focus appears every 3 minutes."))
            .font(.hs(18)).lineSpacing(6).foregroundStyle(HS.text).multilineTextAlignment(.center)
            .padding(24).frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 20).fill(HS.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(HS.gold.opacity(0.28), lineWidth: 1))
            .animation(.easeInOut, value: promptIndex)
        if started {
            Button { promptIndex = (promptIndex + 1) % prompts.count } label: {
                T("Next prayer focus →").font(.hs(16)).foregroundStyle(HS.gold)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .overlay(Capsule().strokeBorder(HS.gold.opacity(0.35), lineWidth: 1))
            }
            .buttonStyle(.plain).padding(.horizontal, 24).padding(.top, 12)
        } else {
            // A walk outside can record its route, for a share card with the (label-free) map.
            NavigationLink { WalkSetupView(prayer: true) } label: {
                T("Walking outside? Record your route for a map card →").font(.hs(13)).foregroundStyle(HS.gold)
                    .multilineTextAlignment(.center).frame(minHeight: 44)
            }
            .buttonStyle(.plain).padding(.top, 8)
        }
        Spacer()
        HStack(spacing: 12) {
            // Start and Resume are the gold action; Pause and Finish are quiet navy pills with a gold rim.
            Button { toggle() } label: {
                HStack(spacing: 8) {
                    Image(systemName: running ? "pause.fill" : "play.fill").font(.scaled(14, weight: .bold)).accessibilityHidden(true)
                    T(!started ? "Start" : running ? "Pause" : "Resume").font(.hs(16, .bold))
                }
                .foregroundStyle(running ? HS.text : HS.onGold)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background {
                    if running {
                        Capsule().fill(HS.cardFill).overlay(Capsule().strokeBorder(HS.gold.opacity(0.45), lineWidth: 1))
                    } else {
                        GoldSatin(shape: Capsule())
                    }
                }
            }.buttonStyle(.plain)
            if started {
                Button { finish() } label: {
                    T(seconds >= 60 ? "Finish" : "Walk 1 min+").font(.hs(15, .bold)).foregroundStyle(HS.text)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Capsule().fill(HS.cardFill))
                        .overlay(Capsule().strokeBorder(HS.gold.opacity(0.45), lineWidth: 1))
                        .opacity(seconds >= 60 ? 1 : 0.5)
                }.buttonStyle(.plain).disabled(seconds < 60)
            }
        }
        .padding(.bottom, 32)
    }

    @ViewBuilder private var done: some View {
        Image(systemName: "checkmark.circle").font(.scaled(56, weight: .light)).foregroundStyle(HS.gold).accessibilityHidden(true)
        Spacer().frame(height: 12)
        T("Walk complete").font(.hs(26, .bold)).foregroundStyle(HS.text)
        Spacer().frame(height: 8)
        let shown = sensor ? stepsThisWalk : minutes * 100
        D(tr("\(minutes) min · \(shown.formatted()) steps") + " · "
          + (promptIndex == 0 ? tr("1 prayer focus") : tr("\(promptIndex + 1) prayer focuses")))
            .font(.hs(14)).foregroundStyle(HS.textMuted)
        Spacer().frame(height: 20)
        GlassCard {
            VStack(alignment: .leading, spacing: 4) {
                T("\"The prayer of a righteous person is powerful and effective.\"").font(.hs(15)).lineSpacing(4).foregroundStyle(HS.text)
                T("— James 5:16").font(.hs(12)).foregroundStyle(HS.gold)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        Spacer().frame(height: 20)
        // A card to send: time, steps (distance estimated from them, as no route was recorded) and, at Full (Faith in
        // Fitness), the prayer minutes and a verse. Made on the phone; nothing is uploaded.
        WalkStatsShareButton {
            WalkSharePicture.noRoute(sec: seconds, steps: shown, km: nil, unit: DistanceUnit.current, showPace: false,
                                     level: FitnessFaith.current, prayed: true, start: startedAt)
        }
        Spacer()
        Button { dismiss() } label: {
            T("Done").font(.hs(16, .bold)).foregroundStyle(HS.onGold)
                .frame(maxWidth: .infinity, minHeight: 54).background(GoldSatin(shape: Capsule()))
        }
        .buttonStyle(.plain).padding(.bottom, 32)
    }

    private func toggle() {
        now = Date()
        if !started { started = true; startSteps = steps.today; startedAt = now }
        if running { banked += max(0, now.timeIntervalSince(spanStart)); running = false }
        else { spanStart = now; running = true }
    }

    /// Android's completePrayerWalk: short walks still earn a point a minute, but the bonus needs a real walk (10+ min).
    private func finish() {
        if running { banked += max(0, Date().timeIntervalSince(spanStart)) }
        running = false; finished = true
        AmbientAudio.shared.sessionEnded()
        let mins = max(1, minutes)
        let first = !ActivityLog.shared.did(.walk, on: AppStore.dayKey())
        if !sensor { steps.logWalk(minutes: mins) }
        let pts = mins >= 10 ? min(40, 10 + mins) : mins
        ActivityLog.shared.add(.walk)
        Points.award(max(0, pts - (first ? ActivityLog.Event.walk.points : 0)))
        PrayerWalkCount.add()
    }
}
