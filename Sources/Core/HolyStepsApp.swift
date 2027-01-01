import SwiftUI
import UserNotifications
import WidgetKit

extension Notification.Name {
    static let existingAccountOpened = Notification.Name("HolySteps.existingAccountOpened")
}

@main
struct HolyStepsApp: App {
    private let profileReady = PhoneProfiles.ready
    @StateObject private var curtain = ProfileCurtain.shared
    @StateObject private var initialStore = AppStore()
    @State private var restoredStore: AppStore?
    private var store: AppStore { restoredStore ?? initialStore }
    @State private var accountEntry = false
    @State private var returningHome = false
    @StateObject private var i18n = I18n.shared
    @StateObject private var appearance = Appearance.shared
    @StateObject private var notifications = NotificationRouter.shared
    @StateObject private var updates = UpdateCheck.shared
    /// Freedom's "Need help now" home-screen quick action (FreedomModel.swift).
    @UIApplicationDelegateAdaptor(FreedomAppDelegate.self) private var freedomDelegate
    @Environment(\.scenePhase) private var phase
    /// Someone who already used the app before setup existed (a name saved) skips it.
    @State private var showSignupPlans = false
    @SealedStorage("onboarded") private var onboarded = UserDefaults.hs.object(forKey: "name") != nil
    /// The Terms and Privacy Policy version accepted on this phone (see Legal); a new version asks again.
    @SealedStorage("legalAcceptedVersion") private var legalAccepted = ""
    /// Age checks run before any account request. Under-13 blocks take precedence.
    @State private var gateOpen = true
    /// Kids mode (Kids.swift) was open when the app last closed: the child's space opens first, above the age gate and the
    /// tabs, and only the parent PIN leaves it. Kids mode opened later from Profile keeps its own full-screen cover.
    @StateObject private var kids = KidsStore.shared
    @State private var kidsFromLaunch = false
    /// Bumped when an existing install answers its age group later, so the tabs are built again for Teen Mode.
    @State private var rootEpoch = 0
    /// Launch work that may reach the server waits for the age gate and for a reopened child's space to close.
    private var held: Bool { !profileReady || PhoneProfiles.switching || gateOpen || kidsFromLaunch || accountEntry }
    /// Default to the device language. Settings can override it.
    @SealedStorage(I18n.preferenceKey) private var languageChoice = ""

    init() {
        StoreKitManager.shared.listenForPromotions()
        guard profileReady else {
            // iOS can relaunch for a pending task even while the profile is locked.
            DailyCheck.register()
            BackupSchedule.register()
            RelayRefresh.register()
            return
        }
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
        // First-run steps are for a NEW install only: an install from before this version is told apart once, here, before
        // anything reads the language, the age band or setup (FirstRunMigration.swift).
        FirstRun.migrate()
        // Personal data stays out of iCloud and computer device backups; HolySteps' own encrypted backup carries it.
        // Someone who used the app before this version is told once that an iCloud phone upgrade no longer carries it.
        // Faith Chat keeps no memory between chats: a conversation an older version saved is deleted (legal must-fix).
        FaithChatMemory.forgetSaved()
        // Someone who already said they're 18 or older (the AI age question) isn't asked the age gate again.
        AgeGate.adoptEarlierAnswer()
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-uiTestDelayedAge") { AgeGate.clear() }
        #endif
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
        AppLock.lockAtLaunch()
        RelayRefresh.register()
        // Patent design-around P2: walking-streak badges and step challenges already earned stay earned (noted once).
        RewardsView.keepWhatWasEarned()
        // AI stays on for someone who already used it; "Use my data" starts off and they are told once (FaithCoachView).
        AIConsent.noteEarlierUse()
        // Read after the test arguments and the earlier-answer check above.
        _gateOpen = State(initialValue: AgeGate.needsCheck || AgeGate.blocked)
        // Read after "-uiTestReset" cleared the saved data, so UI tests never start inside a child's space.
        _returningHome = State(initialValue: Account.signedInToExisting && (Profile.onboarded || Account.status.signedIn) && !TeenProfile.isTeen)
        _accountEntry = State(initialValue: FirstRun.install == FirstRun.new && !Profile.onboarded &&
            Account.username == nil && !AgeGate.blocked && !TeenProfile.isTeen && KidsStore.shared.active == nil)
        _kidsFromLaunch = State(initialValue: KidsStore.shared.active != nil)
    }

    @MainActor private func finishEntry(returning: Bool) {
        // Commit the destination before removing the form. Never mount setup to finish a login.
        let needsAge = AgeGate.needsCheck || AgeGate.blocked
        let accepted = Legal.accepted
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            if returning && !needsAge && accepted && Account.status.signedIn && !TeenProfile.isTeen {
                let current = AppStore()
                restoredStore = current
                TabRouter.shared.quick = nil
                ExistingAccountSetup.finish(store: current, typedName: "", gender: nil, personas: [])
                returningHome = true
                onboarded = true
                rootEpoch += 1
            }
            gateOpen = needsAge
            legalAccepted = accepted ? Legal.version : ""
            accountEntry = false
        }
    }

    var body: some Scene {
        WindowGroup {
            if !profileReady || curtain.signedOut || PhoneProfiles.switching {
                ProfileClosedView(issue: PhoneProfiles.preparationError)
            } else {
                activeProfile
                    #if DEBUG && targetEnvironment(simulator)
                    .task {
                        let args = ProcessInfo.processInfo.arguments
                        guard args.contains("-uiTestReset"), args.contains("-uiTestProfileSwitch") else { return }
                        let code = Backup.newCode()
                        let uid = "test-profile-switch"
                        let now = Date()
                        let body: [String: Any] = ["v": 1, "localProfile": PhoneProfiles.slot(uid), "defaults": ["name": "Daniel"]]
                        guard let blob = try? Backup.sealedBlob(Backup.keys(code), body: body, createdAt: now) else { return }
                        do {
                            UserDefaults.hs.set("Daniel", forKey: "name")
                            UserDefaults.hs.set(true, forKey: "onboarded")
                            try PhoneProfiles.stage(uid: uid, code: code, bytes: OwnBackup.file(sealed: blob, at: now))
                            PhoneProfiles.lockScreens()
                        } catch { assertionFailure("Failed to stage the test profile") }
                    }
                    #endif
            }
        }
    }

    private var activeProfile: some View {
            Group {
                if kidsFromLaunch, let k = kids.active { KidsModeView(kid: k) }
                else if accountEntry {
                    AccountScreen(startWithSignIn: true, onEntryDone: { finishEntry(returning: $0) })
                }
                else if gateOpen { AgeGateView { gateOpen = false } }
                else if legalAccepted != Legal.version { ConsentGateView { legalAccepted = Legal.version; Task { await AccountStore.shared.autoStartTrial() } } }
                // The recovery email is optional (Backup & restore offers it); nothing stands between anyone and the app.
                else if returningHome {
                    RootTabView().id(rootEpoch).faithModeConsent(deferUntilFaithTab: true).planStatusNotices()
                }
                else if onboarded { RootTabView().id(rootEpoch).escrowRetirePrompt().ownBackupIntro().deviceBackupNotice().faithFamilyOffers().faithModeConsent().planStatusNotices() }
                else { OnboardingView { newSetup in
                    withAnimation { onboarded = true }
                    showSignupPlans = newSetup && !TeenProfile.isTeen && !AccountStore.shared.hasAnyPlan
                    Task { await AccountStore.shared.autoStartTrial() }
                } }
            }
                .modifier(CompletePromotionPresenter(signup: $showSignupPlans,
                    eligible: !held && kids.active == nil && legalAccepted == Legal.version && (returningHome || onboarded)))
                .onReceive(NotificationCenter.default.publisher(for: .existingAccountOpened)) { _ in
                    finishEntry(returning: true)
                }
                .onAppear {
                    if languageChoice.isEmpty {
                        i18n.setChoice(.system)
                        languageChoice = I18n.Choice.system.rawValue
                    }
                }
                // An existing install answered its age group from Home or Profile: the gate is read again (an under-13
                // answer closes the app with the normal 24-hour gate; a teen answer rebuilds the tabs).
                .onReceive(NotificationCenter.default.publisher(for: .ageCatchUpChanged)) { _ in
                    gateOpen = AgeGate.needsCheck || AgeGate.blocked
                    rootEpoch += 1
                }
                // Dynamic Type and Reduce Motion for the whole app (Theme.swift).
                .modifier(AccessibilityRoot())
                // "Lock HolySteps" (AppLock): a cover only Face ID or the passcode removes.
                .appLockCover()
                .environmentObject(store)
                .environmentObject(i18n)
                .environmentObject(appearance)
                .preferredColorScheme(appearance.mode.isLight ? .light : .dark)
                // RestoreAftercare: once signed in, finish a restore from the last run (reminders) and retry a plan claim.
                // AppTelemetry: notes the version on this phone (nothing is sent any more).
                // Backup runs by itself about every hour while it's on (AutoBackup.swift): at launch, and each time the app
                // comes back or leaves the screen, when the last one is an hour old.
                .task(id: !held && phase == .active) {
                    guard !held, phase == .active else { return }
                    while !Task.isCancelled {
                        if ServerAccount.shared.uid != nil { await AccountPass.refresh(watch: true) }
                        do { try await Task.sleep(nanoseconds: 15_000_000_000) } catch { return }
                    }
                }
                .task(id: held) {
                    // Nothing reaches the server before the age gate is answered (under 13: never), or while a child's
                    // space reopened at launch is still open.
                    guard !held else { return }
                    _ = Firestore.purgeSharedURLCacheOnce
                    // The App Store plans on this phone and this install's HolySteps account (ServerAccount), then
                    // (once) the move of an older account's server-held data to this phone (LegacyAccountMigration),
                    // then the content passes (the App Store pass and, kept apart, the account pass).
                    await AccountStore.shared.start(); AppTelemetry.launched(); BackupRunner.shared.autoIfDue()
                    await LegacyAccountMigration.runIfNeeded()
                    // Remote control first (a build too old or blocked locks paid features), then the live plan check.
                    await ConfigGate.refresh(force: true)
                    await EntPass.refreshFromStore(force: true)
                    UsageEvents.appOpened()
                    UsageCounts.shared.sendIfDue()
                    Task { await DailyActivity.foreground() }
                    if phase == .active { SharedCounts.shared.foreground() }
                    // Linked usage details: only if the server says on; nothing else happens while it is off.
                    InstallCampaign.purgeIfNeeded(); LinkedUsage.shared.ageOrModeChanged()
                    await LinkedUsage.shared.checkServer(force: true)
                    await LinkedUsage.shared.flush()
                    // My Faith Family: its state is made once (first-open day), then the sealed counts sync if due.
                    if !KidsMode.active { FaithFamilyRunner.shared.appForeground() }
                }
                .task(id: kidsFromLaunch) { guard !kidsFromLaunch else { return }; await PrivacyPromise.refreshIfStale() }
                .task { StoreKitManager.shared.start() }
                .task { await updates.run() }
                .task(id: kidsFromLaunch) { guard !kidsFromLaunch else { return }; await VoicePace.sync(); await PlanOverrides.sync() }
                // The parent's PIN closed the child's space: the grown-up app takes its place.
                .onChange(of: kids.active) { k in if k == nil { kidsFromLaunch = false } }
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
                .onChange(of: phase) { p in
                    if p == .background { SharedCounts.shared.background() }
                    guard !curtain.signedOut, !PhoneProfiles.switching else { return }
                    if p != .active { shareWithWidgets() }
                    if p == .background { Task { await LinkedUsage.shared.flush(force: true); LinkedUsage.shared.persistNow() } }
                    if p == .background { AppLock.shared.didBackground(); RelaySync.shared.stopForeground(); BackupRunner.shared.autoIfDue(leaving: true); BackupSchedule.schedule(); AppTelemetry.background(); DailyCheck.schedule(); RelayRefresh.schedule() }
                    // A child's space (KidsMode) sends nothing, and nothing reaches the server before the age gate.
                    if p == .active && !KidsMode.active && !gateOpen {
                        AppTelemetry.foreground(); BackupRunner.shared.autoIfDue()
                        // The App Store plans as they are now (on the phone), and the content pass once a day.
                        // Each time the app is back and online: StoreKit, the remote config, the server's live check.
                        Task { await AccountStore.shared.refreshAccount(); await ConfigGate.refresh(); await EntPass.refreshIfDue() }
                        UsageEvents.appOpened()
                        UsageCounts.shared.sendIfDue()
                    Task { await DailyActivity.foreground() }
                        SharedCounts.shared.foreground()
                        InstallCampaign.purgeIfNeeded(); LinkedUsage.shared.ageOrModeChanged()
                        Task { await LinkedUsage.shared.checkServer(); await LinkedUsage.shared.flush() }
                        // Groups, duels and circles: new end-to-end encrypted items from the relay.
                        RelaySync.shared.startForeground()
                        FaithFamilyRunner.shared.appForeground()
                        Task {
                            await updates.run()
                            await MorningStretch.check()
                            await NotificationBudget.rebuild(store: store)
                        }
                    }
                }
    }

    /// What the widgets show (steps, prayer, streak, Faith plan), handed over each time the app goes to the background.
    @MainActor private func shareWithWidgets() {
        let days = store.prayerDays.union(store.readDays)
        var streak = 0
        var d = Date()
        if !days.contains(AppStore.dayKey(d)) { d = d.addingTimeInterval(-86400) }
        while days.contains(AppStore.dayKey(d)) { streak += 1; d = d.addingTimeInterval(-86400) }
        // Teen Mode keeps no streak (decision 8): the widget shows none.
        SharedState.save(steps: StepsModel.shared.stepsByDay[AppStore.dayKey()] ?? 0, goal: store.stepGoal,
                         prayedToday: store.prayerDays.contains(AppStore.dayKey()), streak: TeenProfile.isTeen ? 0 : streak,
                         faithUntilMs: AccountStore.shared.openUntilMs(.devotionalPlans),
                         wellness: UserDefaults.hs.string(forKey: "contentMode") == "WELLNESS", teen: TeenProfile.isTeen)
        // Daily motivation's choice, the app's language and the mode, for the verse widget.
        MotivationSettings.mirrorToWidget()
        FaithArtSettings.publish()
        WidgetCenter.shared.reloadAllTimelines()
        WatchLink.shared.send(fitnessUntilMs: AccountStore.shared.openUntilMs(.walkPlus))
    }
}
