import SwiftUI

/// The weekly whole-person report (Android's WeeklyReportScreen): body, sleep, mind and faith from the last 7 days,
/// one focus for the week, and what helps this person most, found from their own days. Worked out on this phone.
/// "What helps you" comes with a plan that includes Trends (the same check as Android's Feature.TRENDS).
struct WeeklyReportView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var steps = StepsModel.shared
    @ObservedObject private var checkIns = CheckInStore.shared
    @ObservedObject private var account = AccountStore.shared
    @State private var checkIn = false
    @State private var showPlans = false

    /// Everything the report reads, from this phone's own logs.
    @MainActor static func input(store: AppStore, steps: StepsModel, checkIns: [CheckIn], now: Date = Date()) -> WeeklyReport.Input {
        let today = AppStore.dayKey(now)
        // Apple Health gives steps and sleep 7 days at a time; the 120 days WholeYou keeps (Learning.swift) fill in last
        // week and the month "What helps you" compares, as Android's longer history does.
        let d = UserDefaults.standard
        var history = WeeklyReport.withKept(steps.stepsByDay, kept: d.dictionary(forKey: "wyStepHistory") as? [String: Int] ?? [:])
        history[today] = max(history[today] ?? 0, steps.today)
        let sleep = WeeklyReport.withKept(steps.sleepByDay, kept: d.dictionary(forKey: "wySleepHistory") as? [String: Int] ?? [:])
        let log = ActivityLog.shared
        let evenings = log.days.filter { $0.value.contains(ActivityLog.Event.sleepStory.rawValue) || $0.value.contains(ActivityLog.Event.prayerAudio.rawValue) }.map(\.key)
        var walkMin: [String: Int] = [:]
        for w in WalkStore.shared.walks { walkMin[AppStore.dayKey(w.start), default: 0] += w.activeSec / 60 }
        let act = WeeklyReport.activity(sessions: CoachLog.shared.sessions, walkMinutesByDay: walkMin, today: today)
        return WeeklyReport.Input(
            today: today, faith: ContentMode.isFaith, stepGoal: store.stepGoal, stepHistory: history, checkIns: checkIns,
            coachDays: Set(CoachLog.shared.days.keys), sleepByDay: sleep, soundNights: SleepSoundStore.load(),
            storyWakeDays: WeeklyReport.wakeDays(listenedEvenings: evenings), lightDays: MorningLight.days, calm: CalmLog.all,
            breath: BreathPace.log, prayerStreak: store.prayerStreak, now: now, activeMinutes: act.minutes, strengthDays: act.strengthDays)
    }

    var body: some View {
        let report = WeeklyReport.build(Self.input(store: store, steps: steps, checkIns: checkIns.all))
        let faith = ContentMode.isFaith
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        T("YOUR WEEK").font(.hs(11, .semibold)).tracking(1.4).foregroundStyle(HS.peach)
                        T("The whole you").font(.hs(26, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                        T(faith ? "Body, sleep, mind and faith from the last 7 days, and what helps you most, found from your own days. Worked out on your phone."
                                : "Body, sleep, mind and peace from the last 7 days, and what helps you most, found from your own days. Worked out on your phone.")
                            .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 58)

                    GlassCard(warm: true) {
                        VStack(alignment: .leading, spacing: 6) {
                            Label { T("Your focus").font(.hs(15, .semibold)).foregroundStyle(HS.text) } icon: { Image(systemName: "scope").foregroundStyle(HS.gold) }
                            T(report.focus).font(.hs(14)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if !report.hasEnough {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 8) {
                                T("Your report fills in as you go. Check in each day, take a calm check, and connect a ring or watch for sleep.")
                                    .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                                Button { checkIn = true } label: { T("Check in now").font(.hs(13, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44) }
                            }
                        }
                    }

                    ForEach(report.sections, id: \.title) { s in
                        GlassCard {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    Image(systemName: s.symbol).font(.scaled(16)).foregroundStyle(HS.gold).accessibilityHidden(true)
                                    T(s.title).font(.hs(15, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                                }
                                ForEach(s.lines, id: \.self) { T($0).font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true) }
                            }
                        }
                    }

                    GlassCard {
                        VStack(alignment: .leading, spacing: 6) {
                            T("What helps you").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                            if !account.canUse(.trends) {
                                T("HolySteps compares your own days, like your mood on walk days vs other days, or your sleep after morning light, to show what really works for you.")
                                    .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                                Button { showPlans = true } label: {
                                    Label { T("Unlock what helps you").font(.hs(13, .semibold)) } icon: { Image(systemName: "lock") }
                                        .foregroundStyle(HS.gold).frame(minHeight: 44)
                                }
                            } else if report.helps.isEmpty {
                                T("Not enough days yet. After a few weeks of check-ins, the patterns that matter to you will show here.")
                                    .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                            } else {
                                ForEach(report.helps, id: \.self) { h in
                                    HStack(alignment: .top, spacing: 8) {
                                        Circle().fill(HS.goldFill).frame(width: 5, height: 5).padding(.top, 7)
                                        T(h).font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }
                    }

                    NavigationLink { TrendsView() } label: {
                        HStack(spacing: 4) { T("More detail").font(.hs(13, .semibold)); Image(systemName: "chevron.right").font(.scaled(11)) }
                            .foregroundStyle(HS.gold).frame(minHeight: 44)
                    }
                    T("Patterns from your own logs, not medical advice. They show what goes together for you, not what causes what.")
                        .font(.hs(11)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    Spacer().frame(height: 60)
                }
                .padding(.horizontal, 20)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .hsBackButton()
        // Keeps this week's steps and sleep for next week's comparison, even with Learning off (WholeYou keeps 120 days).
        .task { await steps.refresh(); WholeYou.keepHistory() }
        .sheet(isPresented: $checkIn) { CheckInSheet() }
        .sheet(isPresented: $showPlans) { PlansView(feature: .trends) }
    }
}
