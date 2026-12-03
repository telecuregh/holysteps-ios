import SwiftUI
import UserNotifications
import WidgetKit

@main
struct HolyStepsApp: App {
    @StateObject private var store = AppStore()
    @StateObject private var i18n = I18n.shared
    @StateObject private var appearance = Appearance.shared
    @StateObject private var notifications = NotificationRouter.shared
    @StateObject private var updates = UpdateCheck.shared
    /// Freedom's "Need help now" home-screen quick action (FreedomModel.swift).
    @UIApplicationDelegateAdaptor(FreedomAppDelegate.self) private var freedomDelegate
    @Environment(\.scenePhase) private var phase
    /// Someone who already used the app before setup existed (a name saved) skips it.
    @AppStorage("onboarded") private var onboarded = UserDefaults.standard.object(forKey: "name") != nil
    /// The Terms and Privacy Policy version accepted on this phone (see Legal); a new version asks again.
    @AppStorage("legalAcceptedVersion") private var legalAccepted = ""
    /// The person has given an email (sign-up, onboarding, or the one-time "Add your email" step).
    @AppStorage(Recovery.askedKey) private var emailAsked = false

    init() {
        // UI tests start each run from a fresh install's data (the arguments themselves live in their own domain).
        if ProcessInfo.processInfo.arguments.contains("-uiTestReset"), let id = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: id)
        }
        I18n.shared.warmUp()
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        SelfCare.registerCategories()
        DailyCheck.register()
        AppIntegrity.check()
        // People who already added a recovery email never see the one-time "Add your email" step.
        if Recovery.hasEmail { UserDefaults.standard.set(true, forKey: Recovery.askedKey) }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if legalAccepted != Legal.version { ConsentGateView { legalAccepted = Legal.version } }
                else if onboarded {
                    if emailAsked { RootTabView() }
                    // Used HolySteps before it asked for an email: add one once (confirming it can wait).
                    else { AddEmailGate { withAnimation { emailAsked = true } } }
                }
                else { OnboardingView { withAnimation { onboarded = true } } }
            }
                .environmentObject(store)
                .environmentObject(i18n)
                .environmentObject(appearance)
                .preferredColorScheme(appearance.mode.isLight ? .light : .dark)
                .task { await AccountStore.shared.start(); await Legal.syncIfNeeded(); await ProfileSync.run(store: store) }
                .task { await Account.sync() }
                .task { StoreKitManager.shared.start() }
                // After a restore: re-arm reminders and widgets from the restored data, and bring the plan back.
                .task { await rearmAfterRestore(); await PlanClaim.start() }
                .task { await updates.run() }
                .task { SecurityLog.opened(); await VoicePace.sync(); await PlanOverrides.sync(); FeatureUse.shared.appForeground() }
                // Day/night nudges (#544): recomputed fresh at launch, same as every later foreground.
                .task {
                    await DayNudges.refresh(store: store, steps: StepsModel.shared)
                    await MorningStretch.check()
                    await RecapReminder.refresh(store: store, steps: StepsModel.shared)
                    DailyCheck.schedule()
                }
                // A version too old to keep working asks to update before anything else; a newer one is just offered.
                .overlay { if updates.required { UpdateRequiredView().environmentObject(i18n) } }
                .alert(tr("A new version is ready"), isPresented: Binding(get: { updates.offered != nil && !updates.required }, set: { if !$0 { updates.later() } })) {
                    Button(tr("Update")) { updates.openStore(); updates.later() }
                    Button(tr("Later"), role: .cancel) { updates.later() }
                } message: { Text(updates.notes.isEmpty ? tr("Update HolySteps to get the latest improvements.") : updates.notes) }
                // Invite links: the join page's "Open in HolySteps" (holysteps://join?c=…), as on Android.
                .onOpenURL { url in
                    guard url.host == "join" || url.path.hasPrefix("/join") else { return }
                    TabRouter.shared.quick = .invite(InviteInbox.parse(url))
                }
                .fullScreenCover(isPresented: $notifications.ringing) { WakeRingView { notifications.ringing = false }.environmentObject(i18n) }
                .onChange(of: phase) { _, p in
                    if p != .active { shareWithWidgets() }
                    if p == .background { Backup.maybeAuto(); FeatureUse.shared.appBackground(); SecurityLog.closed(); DailyCheck.schedule() }
                    if p == .active {
                        FeatureUse.shared.appForeground(); SecurityLog.opened()
                        Task {
                            await ProfileSync.run(store: store); await updates.run()
                            await DayNudges.refresh(store: store, steps: StepsModel.shared)
                            await MorningStretch.check()
                            await RecapReminder.refresh(store: store, steps: StepsModel.shared)
                        }
                    }
                }
        }
    }

    /// The first launch after a restore: every store has loaded the restored data, so set each reminder the person
    /// had turned on again (notifications don't travel with a backup) and refresh the widgets.
    @MainActor private func rearmAfterRestore() async {
        let ud = UserDefaults.standard
        guard ud.bool(forKey: Backup.rearmKey) else { return }
        ud.removeObject(forKey: Backup.rearmKey)
        await Profile.scheduleDaily(Profile.reminderTime)
        for k in SelfCare.Kind.allCases { SelfCare.schedule(k, SelfCare.setting(k)) }
        ListenPlanner.schedule()
        BreathAdvisor.schedule()
        SermonReminder.schedule()
        _ = await WakeAlarm.schedule()
        Medicines.shared.reschedule()
        BloodPressureStore.shared.schedule()
        BirthControl.shared.reschedule()
        BabyFeedReminder.reschedule(BabyStore.shared.data.entries, baby: BabyStore.shared.baby)
        DailyCheck.schedule()
        shareWithWidgets()
    }

    /// What the widgets show (steps, prayer, streak, Faith plan), handed over each time the app goes to the background.
    @MainActor private func shareWithWidgets() {
        let days = store.prayerDays.union(store.readDays)
        var streak = 0
        var d = Date()
        if !days.contains(AppStore.dayKey(d)) { d = d.addingTimeInterval(-86400) }
        while days.contains(AppStore.dayKey(d)) { streak += 1; d = d.addingTimeInterval(-86400) }
        SharedState.save(steps: StepsModel.shared.stepsByDay[AppStore.dayKey()] ?? 0, goal: store.stepGoal,
                         prayedToday: store.prayerDays.contains(AppStore.dayKey()), streak: streak,
                         faith: AccountStore.shared.canUse(.devotionalPlans))
        WidgetCenter.shared.reloadAllTimelines()
        WatchLink.shared.send(fitness: AccountStore.shared.canUse(.walkPlus))
    }
}
