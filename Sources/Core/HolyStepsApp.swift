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
    @SealedStorage("onboarded") private var onboarded = UserDefaults.hs.object(forKey: "name") != nil
    /// The Terms and Privacy Policy version accepted on this phone (see Legal); a new version asks again.
    @SealedStorage("legalAcceptedVersion") private var legalAccepted = ""
    /// The neutral age gate (Teen Mode, AgeGateView) comes before everything else, once; under 13 it stays.
    @State private var gateOpen = true
    /// Kids mode (Kids.swift) was open when the app last closed: the child's space opens first, above the age gate and the
    /// tabs, and only the parent PIN leaves it. Kids mode opened later from Profile keeps its own full-screen cover.
    @StateObject private var kids = KidsStore.shared
    @State private var kidsFromLaunch = false
    /// Launch work that may reach the server waits for the age gate and for a reopened child's space to close.
    private var held: Bool { gateOpen || kidsFromLaunch }
    /// Empty only until the person confirms the language suggested from their phone on first launch.
    @SealedStorage(I18n.preferenceKey) private var languageChoice = ""

    init() {
        // UI tests start each run from a fresh install's data (the arguments themselves live in their own domain).
        if ProcessInfo.processInfo.arguments.contains("-uiTestReset"), let id = Bundle.main.bundleIdentifier {
            UserDefaults.hs.removePersistentDomain(forName: id)
            #if DEBUG
            // UI tests that start past setup accept the current Terms here, so a new Legal.version never has to be copied
            // into the tests. Only with both test arguments, and only in Debug builds.
            if ProcessInfo.processInfo.arguments.contains("-uiTestAcceptLegal") {
                Legal.accept()
                // The age gate is answered as an adult, or "-uiTestTeen" for Teen Mode.
                AgeGate.record(ProcessInfo.processInfo.arguments.contains("-uiTestTeen") ? .teen : .adult, source: .typed)
            }
            #endif
        }
        // Teen Mode's "Sign out of this phone": its erase runs once more before anything reads a setting (TeenSignOut).
        TeenSignOut.finishIfPending()
        // Personal data stays out of iCloud and computer device backups; HolySteps' own encrypted backup carries it.
        // Someone who used the app before this version is told once that an iCloud phone upgrade no longer carries it.
        // Faith Chat keeps no memory between chats: a conversation an older version saved is deleted (legal must-fix).
        FaithChatMemory.forgetSaved()
        // Someone who already said they're 18 or older (the AI age question) isn't asked the age gate again.
        AgeGate.adoptEarlierAnswer()
        DeviceBackupNotice.decide()
        OwnBackupIntro.decide()
        DeviceBackupExclusion.apply()
        BackupReminder.cancelIfDone()
        I18n.shared.warmUp()
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        SelfCare.registerCategories()
        DailyCheck.register()
        BackupSchedule.register()   // the hourly backup's background refresh (AutoBackup.swift)
        AppIntegrity.check()
        ReviewPrompt.noteLaunch()
        CrashReports.start()
        // Patent design-around P2: walking-streak badges and step challenges already earned stay earned (noted once).
        RewardsView.keepWhatWasEarned()
        // AI stays on for someone who already used it; "Use my data" starts off and they are told once (FaithCoachView).
        AIConsent.noteEarlierUse()
        // People who already added a recovery email never see the one-time "Add your email" step.
        if Recovery.hasEmail { UserDefaults.hs.set(true, forKey: Recovery.askedKey) }
        // Read after the test arguments and the earlier-answer check above.
        _gateOpen = State(initialValue: AgeGate.needsCheck || AgeGate.blocked)
        // Read after "-uiTestReset" cleared the saved data, so UI tests never start inside a child's space.
        _kidsFromLaunch = State(initialValue: KidsStore.shared.active != nil)
    }

    var body: some Scene {
        WindowGroup {
            Group {
                // The age gate first (under 13: nothing else, and no account is made), then setup and the Terms: the free
                // week only starts once both are done (AccountStore.autoStartTrial). A child's space reopened at launch
                // comes before everything; then the language, so every first-run choice after it is understandable.
                if kidsFromLaunch, let k = kids.active { KidsModeView(kid: k) }
                else if languageChoice.isEmpty {
                    FirstRunLanguageView { choice in
                        i18n.setChoice(choice)
                        languageChoice = choice.rawValue
                    }
                }
                else if gateOpen { AgeGateView { gateOpen = false } }
                else if legalAccepted != Legal.version { ConsentGateView { legalAccepted = Legal.version; Task { await AccountStore.shared.autoStartTrial() } } }
                // The recovery email is optional (Backup & restore offers it); nothing stands between anyone and the app.
                else if onboarded { RootTabView().escrowRetirePrompt().ownBackupIntro().deviceBackupNotice().duelChallengeFirstLaunch().faithFamilyOffers() }
                else { OnboardingView { withAnimation { onboarded = true }; Task { await AccountStore.shared.autoStartTrial() } } }
            }
                // Dynamic Type and Reduce Motion for the whole app (Theme.swift).
                .modifier(AccessibilityRoot())
                .environmentObject(store)
                .environmentObject(i18n)
                .environmentObject(appearance)
                .preferredColorScheme(appearance.mode.isLight ? .light : .dark)
                // RestoreAftercare: once signed in, finish a restore from the last run (reminders) and retry a plan claim.
                // AppTelemetry: notes the version on this phone (nothing is sent any more).
                // Backup runs by itself about every hour while it's on (AutoBackup.swift): at launch, and each time the app
                // comes back or leaves the screen, when the last one is an hour old.
                .task(id: held) {
                    // Nothing reaches the server before the age gate is answered (under 13: never), or while a child's
                    // space reopened at launch is still open.
                    guard !held else { return }
                    await AccountStore.shared.start(); AppTelemetry.launched(); BackupRunner.shared.autoIfDue(); Task.detached(priority: .utility) { await PlanRecord.sendIfDue() }; await Legal.syncIfNeeded(); await ProfileSync.run(store: store); await RestoreAftercare.launch()
                    await TeenServer.sendBandIfNeeded()
                    if TeenProfile.isTeen { await TeenServer.refreshContentProfile() }
                    // My Faith Family: its state is made once (first-open day), then the sealed counts sync if due.
                    if !KidsMode.active { FaithFamilyRunner.shared.appForeground() }
                }
                .task(id: held) { guard !held else { return }; await Account.sync() }
                .task(id: kidsFromLaunch) { guard !kidsFromLaunch else { return }; await PrivacyPromise.refreshIfStale() }
                .task(id: held) { guard !held else { return }; await AppActive.sendIfDue() }
                .task { StoreKitManager.shared.start() }
                .task { await updates.run() }
                .task(id: kidsFromLaunch) { guard !kidsFromLaunch else { return }; await VoicePace.sync(); await PlanOverrides.sync(); FeatureUse.shared.appForeground() }
                // The parent's PIN closed the child's space: the grown-up app takes its place.
                .onChange(of: kids.active) { _, k in if k == nil { kidsFromLaunch = false } }
                // Day/night nudges (#544): recomputed fresh at launch, same as every later foreground.
                .task {
                    await MorningStretch.check()
                    // Every reminder re-armed from its setting (the rolling ones get today's and tomorrow's), day nudges
                    // and the weekly recap included, then trimmed to what iOS keeps (NotificationBudget).
                    await NotificationBudget.rebuild(store: store)
                    DailyCheck.schedule()
                }
                // A version too old to keep working asks to update before anything else; a newer one is just offered.
                .overlay { if updates.required { UpdateRequiredView().environmentObject(i18n) } }
                .alert(tr("A new version is ready"), isPresented: Binding(get: { UpdateCheck.asksToUpdate(offered: updates.offered, required: updates.required, kidsOpen: kids.active != nil) }, set: { if !$0 { updates.later() } })) {
                    Button(tr("Update")) { updates.openStore(); updates.later() }
                    Button(tr("Later"), role: .cancel) { updates.later() }
                } message: { Text(updates.notes.isEmpty ? tr("Update HolySteps to get the latest improvements.") : updates.notes) }
                // Links into the app (DeepLinks): universal links on holysteps.org (/get, /s/…, /join…, /sermon/…, /link)
                // and the holysteps:// scheme (the join page's "Open in HolySteps"), as on Android.
                .onOpenURL { url in DeepLinks.open(url) }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL { DeepLinks.open(url) }
                }
                .fullScreenCover(isPresented: $notifications.ringing) { WakeRingView { notifications.ringing = false }.environmentObject(i18n) }
                .onChange(of: phase) { _, p in
                    if p != .active { shareWithWidgets() }
                    if p == .background { BackupRunner.shared.autoIfDue(leaving: true); BackupSchedule.schedule(); FeatureUse.shared.appBackground(); AppTelemetry.background(); DailyCheck.schedule() }
                    // A child's space (KidsMode) sends nothing, and nothing reaches the server before the age gate.
                    if p == .active && !KidsMode.active && !gateOpen {
                        FeatureUse.shared.appForeground(); AppTelemetry.foreground(); BackupRunner.shared.autoIfDue()
                        // The plan-recovery record, at most weekly (or a code change that couldn't be sent yet).
                        Task.detached(priority: .utility) { await PlanRecord.sendIfDue() }
                        // The account as it is now, then the free week starts by itself if it still can (AccountStore.autoStartTrial).
                        Task { await AccountStore.shared.refreshAccount(); await AccountStore.shared.autoStartTrial() }
                        Task { await AppActive.sendIfDue() }
                        FaithFamilyRunner.shared.appForeground()
                        Task {
                            await ProfileSync.run(store: store); await updates.run()
                            await MorningStretch.check()
                            await NotificationBudget.rebuild(store: store)
                        }
                    }
                }
        }
    }

    /// CI-only stand-in for local-only's AccountStore.openUntilMs (not committed on 6ac0897): open now = a day ahead.
    @MainActor private static func openUntilMs(_ f: Feature) -> Int64 {
        AccountStore.shared.canUse(f) ? Int64((Date().timeIntervalSince1970 + 86_400) * 1000) : 0
    }

    /// What the widgets show (steps, prayer, streak, Faith plan), handed over each time the app goes to the background.
    @MainActor private func shareWithWidgets() {
        let days = store.prayerDays.union(store.readDays)
        var streak = 0
        var d = Date()
        if !days.contains(AppStore.dayKey(d)) { d = d.addingTimeInterval(-86400) }
        while days.contains(AppStore.dayKey(d)) { streak += 1; d = d.addingTimeInterval(-86400) }
        SharedState.save(steps: StepsModel.shared.stepsByDay[AppStore.dayKey()] ?? 0, goal: store.stepGoal,
                         prayedToday: store.prayerDays.contains(AppStore.dayKey()), streak: TeenProfile.isTeen ? 0 : streak,
                         faithUntilMs: Self.openUntilMs(.devotionalPlans),
                         wellness: UserDefaults.hs.string(forKey: "contentMode") == "WELLNESS", teen: TeenProfile.isTeen)
        WidgetCenter.shared.reloadAllTimelines()
        WatchLink.shared.send(fitnessUntilMs: Self.openUntilMs(.walkPlus))
    }
}
