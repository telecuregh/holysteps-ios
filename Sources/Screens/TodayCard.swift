import SwiftUI

/// Home's "Today" card (TODAY-SPEC.md): three linked steps for the day, worked out on this phone by `buildToday` from
/// what the app already has. Word (or Thought in Wellness mode), Walk and Care, each with a tick; "Day complete" and
/// the days in a row once all three are done.
///
/// It is an ordinary card inside Home's scroll content: no safe-area inset, no overlay, nothing that loops or moves.
/// The ticks are kept by TodayStore (this phone only), changed only from taps and from onAppear/onChange, never while
/// the view is being drawn. Not shown in a Kids Profile. The plan line shows only after a free week has ended, never
/// in Teen Mode, and opens the app's own Plans screen. Teen Home shows the same card (TeenHomeView), with the teen
/// tips, no plan line and no days in a row.
struct TodayCard: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var today = TodayStore.shared
    @ObservedObject private var account = AccountStore.shared
    @ObservedObject private var walks = WalkStore.shared
    @ObservedObject private var steps = StepsModel.shared
    @ObservedObject private var devotional = DevotionalState.shared
    @ObservedObject private var i18n = I18n.shared
    @State private var showPlans = false

    /// Home's own clock (it ticks each minute), so the card moves to the new day at midnight.
    let now: Date
    /// Opens today's reading or verse.
    var openWord: (TodayWord) -> Void
    /// Plays or opens today's passage for listening.
    var listen: (TodayWord) -> Void
    /// Opens the start-a-walk screen with today's minutes.
    var startWalk: (Int) -> Void

    var body: some View {
        let gathered = TodayInputs.gather(store: store, now: now)
        if let plan = buildToday(gathered.input) {
            card(plan, gathered.input)
        }
    }

    private func card(_ plan: TodayPlan, _ input: TodayInput) -> some View {
        let dayKey = input.date
        let day = today.day(dayKey)
        // Teen Mode never shows days in a row (TodayTeen).
        let streak = TodayTeen.shownStreak(today.streak(today: dayKey), teen: input.teen)
        return GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                header(done: day.complete, streak: streak)
                wordRow(plan.word, input: input, done: day.wordDone, dayKey: dayKey)
                walkRow(plan.walk, day: day, dayKey: dayKey)
                careRow(plan.care, done: day.careDone, dayKey: dayKey)
                T("General wellness tips, not medical advice. Check with a doctor about health concerns.")
                    .font(.hs(11)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                if let upsell = plan.upsell, let line = TodayContent.upsell[upsell.lineId] {
                    planLine(line)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(isPresented: $showPlans) { PlansView() }
        .onAppear { sync() }
        .onChange(of: dayKey) { sync() }
        .onChange(of: walks.walks.count) { sync() }
    }

    // MARK: Header

    private func header(done: Bool, streak: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                T("Today").font(.hs(20, .bold)).foregroundStyle(HS.text)
                    .accessibilityAddTraits(.isHeader).accessibilityIdentifier("today-card-title")
                if done {
                    T("Day complete").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                } else {
                    T("Three steps, about 20 minutes").font(.hs(13)).foregroundStyle(HS.textMuted)
                }
            }
            Spacer(minLength: 8)
            if streak > 0 {
                D(tr(streak == 1 ? "{0} day in a row" : "{0} days in a row").replacingOccurrences(of: "{0}", with: "\(streak)"))
                    .font(.hs(12, .semibold)).foregroundStyle(HS.textSecondary)
            }
        }
    }

    // MARK: Steps

    private func wordRow(_ word: TodayWord, input: TodayInput, done: Bool, dayKey: String) -> some View {
        let title = word.kind == .thought ? tr("Thought") : tr("Word")
        let subtitle: String
        switch word.kind {
        case .thought:
            // The thought shows once it is opened (opening it is what ticks the step).
            subtitle = done ? tr(TodayContent.thought(word.refId) ?? "") : tr("Tap to read today's thought")
        case .reading:
            let name = input.readingInProgress.flatMap { r in DevotionalPlan.all.first { $0.id == r.id }?.title } ?? "Daily Devotion"
            let n = input.readingInProgress?.nextDay ?? 1
            subtitle = tr(name) + " · " + tr("Day {0}").replacingOccurrences(of: "{0}", with: "\(n)")
        case .verse:
            subtitle = tr("Today's verse")
        }
        let open: () -> Void = {
            today.tick(.word, day: dayKey)
            if word.kind != .thought { openWord(word) }
        }
        // Listening is for the day's passage (Faith mode): every day with the Faith plan, on Sundays without it.
        let listens = word.kind != .thought && word.audio != .none
        return VStack(alignment: .leading, spacing: 6) {
            stepRow(title: title, subtitle: subtitle, note: nil, done: done, opens: word.kind != .thought, tick: open, open: open)
            if listens {
                Button {
                    today.tick(.word, day: dayKey)
                    listen(word)
                } label: {
                    Label { T("Listen") } icon: { Image(systemName: "speaker.wave.2") }
                        .font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.leading, 56)
                .accessibilityLabel(tr("Listen to today's Word"))
            }
        }
    }

    private func walkRow(_ walk: TodayWalk, day: TodayDay, dayKey: String) -> some View {
        let minutes = TodayProgress.walkMinutes(day, suggested: walk.minutes)
        let pace = tr(walk.pace == .easy ? "Easy pace" : "Steady pace")
        let subtitle = tr("Suggested: {0} min").replacingOccurrences(of: "{0}", with: "\(walk.minutes)") + " · " + pace
        let note = walk.adaptive ? tr("From your walks in the last 7 days") : nil
        return VStack(alignment: .leading, spacing: 6) {
            stepRow(title: tr("Walk"), subtitle: subtitle, note: note, done: day.walkDone, opens: true,
                    tick: { today.tick(.walk, day: dayKey) }, open: { startWalk(minutes) })
            // The person can change today's minutes (5 to 60).
            HStack(spacing: 10) {
                minutesButton("minus", label: tr("Fewer minutes"), enabled: minutes > TodayProgress.walkRange.lowerBound) {
                    today.setWalkMinutes(TodayProgress.adjusted(minutes, steps: -1), day: dayKey)
                }
                D(tr("{0} min").replacingOccurrences(of: "{0}", with: "\(minutes)"))
                    .font(.hs(14, .semibold)).foregroundStyle(HS.text).frame(minWidth: 56)
                    .accessibilityLabel(tr("Your walk today: {0} minutes").replacingOccurrences(of: "{0}", with: "\(minutes)"))
                minutesButton("plus", label: tr("More minutes"), enabled: minutes < TodayProgress.walkRange.upperBound) {
                    today.setWalkMinutes(TodayProgress.adjusted(minutes, steps: 1), day: dayKey)
                }
            }
            .padding(.leading, 56)
        }
    }

    private func minutesButton(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.scaled(14, weight: .semibold))
                .foregroundStyle(enabled ? HS.gold : HS.textSubtle)
                .frame(width: 44, height: 44)
                .background(Circle().fill(HS.overlay(0.06)).padding(4))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private func careRow(_ care: TodayCare, done: Bool, dayKey: String) -> some View {
        let tick: () -> Void = { today.tick(.care, day: dayKey) }
        return stepRow(title: tr("Care"), subtitle: tr(TodayContent.tip(care.tipId) ?? TodayContent.general[0]), note: nil,
                       done: done, opens: false, tick: tick, open: tick)
    }

    /// One step: the tick on the left (also a button), the step's words on the right. Text passed in is already in the
    /// app's language.
    private func stepRow(title: String, subtitle: String, note: String?, done: Bool, opens: Bool,
                         tick: @escaping () -> Void, open: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: tick) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.scaled(24)).foregroundStyle(done ? HS.goldButton : HS.textSubtle)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title + ": " + tr(done ? "Done" : "Mark done"))
            Button(action: open) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        D(title).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                        D(subtitle).font(.hs(13)).foregroundStyle(HS.textSecondary)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        if let note {
                            D(note).font(.hs(11)).foregroundStyle(HS.textMuted)
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 4)
                    if opens {
                        Image(systemName: "chevron.right").font(.scaled(13, weight: .semibold))
                            .foregroundStyle(HS.textSubtle).accessibilityHidden(true)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Plan line (only after a free week has ended; never in Teen Mode)

    private func planLine(_ line: String) -> some View {
        Button {
            TodayUsage.send(.upsellTap)
            showPlans = true
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                D(tr(line)).font(.hs(13)).foregroundStyle(HS.textSecondary)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                T("See the plans").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Keeping up (on appear, on a new day, when a walk is saved)

    /// Counts today's first look, keeps the free week's end, and ticks the walk once today's recorded walking reaches
    /// today's minutes. Works from fresh inputs, so it is right whenever it runs.
    private func sync() {
        let current = Date()
        TodayInputs.rememberFreeWeek(now: current)
        today.reload()
        let gathered = TodayInputs.gather(store: store, now: current)
        guard let plan = buildToday(gathered.input) else { return }
        let dayKey = gathered.input.date
        today.noteOpen(day: dayKey)
        let minutes = TodayProgress.walkMinutes(today.days[dayKey], suggested: plan.walk.minutes)
        if TodayProgress.walkReached(minutesToday: gathered.walkMinutesToday, target: minutes) { today.tick(.walk, day: dayKey) }
        if plan.upsell != nil { today.noteUpsellShown(day: dayKey) }
    }
}
