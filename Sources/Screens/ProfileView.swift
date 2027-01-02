import SwiftUI
import PhotosUI

/// Android's ProfileScreen: the meadow header card, then settings in labeled sections, starting with the plan and account.
struct ProfileView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var i18n: I18n
    @ObservedObject private var listening = BibleListening.shared
    @Environment(\.openURL) private var openURL
    @SealedStorage(ContentMode.key) private var contentMode = ContentMode.faith.rawValue
    private var showsFaith: Bool { contentMode == ContentMode.faith.rawValue }
    @SealedStorage("focusedTab") private var focusedTab = 0
    @SealedStorage("stepGoal") private var stepGoal = 8000
    @State private var confirmErase = false
    /// Teen Mode's "Sign out of this phone" (TeenSignOut): asked first, with what it erases.
    @State private var confirmTeenSignOut = false
    @State private var genderLocked = false
    @State private var sheet: Sheet?
    @SealedStorage("faithStage") private var faithStage = "GROWING"
    @SealedStorage("distanceUnit") private var distanceUnit = "mi"
    @SealedStorage("aiFeaturesOn") private var aiOn = false
    @State private var askAI = false
    /// Android's AiAgeSwitch: the 18+ answer for AI chat (AIAge), so it can be undone.
    @SealedStorage(AIAge.okKey) private var aiAgeOk = false
    @State private var askAge = false
    @SealedStorage("sabbathDay") private var sabbathDay = 0
    @ObservedObject private var steps = StepsModel.shared
    @SealedStorage("faithTradition") private var faithTradition = "NON_DENOMINATIONAL"
    @SealedStorage("reminderTime") private var reminderTime = "MORNING"
    @ObservedObject private var bible = BibleState.shared
    @SealedStorage("dayNudgesOn") private var dayNudgesOn = true
    @SealedStorage("morningStretchOn") private var morningStretchOn = true
    @SealedStorage(StepMilestones.onKey) private var milestonesOn = true

    enum Sheet: String, Identifiable { case name, gender, language, cycleLength, periodLength, stepGoal, narrator, sermon, bibleLanguage, faithWalk, tradition, units, season, reminder, motivation, faithWidgets, healthProfile, milestones; var id: String { rawValue } }
    @SealedStorage("lifeStage") private var lifeStage = "CYCLING"

    /// Settings in four tabs, so the screen isn't one long list (Android ProfileScreen).
    /// Kept per scene so changing the look or language (which rebuilds every screen) doesn't jump back to the first tab.
    @SceneStorage("profileTab") private var profileTab = 0
    @ObservedObject private var sleepListener = SleepSoundsListener.shared
    @State private var askSleepMic = false
    @SealedStorage("checkupBirthYear") private var birthYear = 0
    @State private var showBirthYear = false
    @State private var birthYearText = ""

    var body: some View {
        NavigationStack {
            ZStack {
                HSBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ProfileHeaderCard(name: store.name, onTapName: { sheet = .name })
                            .padding(.top, 48).padding(.horizontal, 20).padding(.bottom, 12)

                        SubTabs(tabs: ["Plan & account", "You", "Settings", "Help"], selected: $profileTab).padding(.bottom, 6)
                        if profileTab == 0 {
                        group("Your plan") {
                            // While the free week is all they have: "Free week · ends Dec 17" (FreeWeekStatus), never a plan name.
                            link("crown", "Your plan", AccountStore.shared.freeWeekEnd.map { (end: Date) -> String in FreeWeekStatus.badge(end: end, spanish: i18n.spanish) }
                                 ?? tr(AccountStore.shared.planName), HS.goldEdgeHex) { AccountView() }
                            if let d = AccountStore.shared.doc, d.hasAdminGrant {
                                AdminGrantBadge(expiry: d.adminGrantExpiry)
                            }
                            link("trophy", "Rewards & Achievements", tr("\(Points.total.formatted()) pts"), 0xF59E0B) { RewardsView() }
                            link("creditcard", "Plans and pricing", tr("What's free, what each plan adds, and how paying works"), 0x8B5CF6) { PlansView() }
                            link("gift", "Invite a friend", tr("Share HolySteps with someone"), 0xF59E0B) { InviteFriendView() }
                            // My Faith Family (teens: "My groups"); hidden when the owner's switch is off.
                            if FaithFamilyFlag.isOn && !KidsMode.active && (showsFaith || TeenProfile.isTeen) {
                                link("person.3", TeenProfile.isTeen ? "My groups" : "My Faith Family",
                                     TeenProfile.isTeen ? "" : FaithFamily.headline(FaithFamily.counts(FaithFamilyStore.peek())), 0xF59E0B) { FaithFamilyView() }
                            }
                        }
                        group("Account") {
                            // Android's Account section: Account, Backup & restore, Bring your data, Language.
                            // Privacy & security holds the lock, usage counts, crash reports and consents. The HolySteps account
                            // (ServerAccount) holds only plans; what you write stays encrypted on this phone.
                            if ServerAccount.shared.available {
                                link("person.crop.circle", "Account & sign out", tr("Manage your account or sign out of this iPhone"), HS.goldEdgeHex) { AccountScreen() }
                            }
                            link("lock.shield", "Privacy & security", tr("Your data is encrypted on this phone"), HS.goldEdgeHex) { LocalPrivacyView() }
                            // Own backup (OWN-BACKUP-CONTRACT 3): a sealed file in a folder the person chooses. Not in Teen Mode (no backup).
                            if !TeenProfile.isTeen {
                                link("iphone.gen3.radiowaves.left.and.right", "Transfer between phones", tr("Copy data by QR code on the same Wi-Fi"), 0x8B5CF6) { PhoneMoveView() }
                                link("lock.shield", "Backup", tr("A sealed backup file in a folder you choose, for a new phone"), 0x8B5CF6) { OwnBackupView() }
                            }
                            link("laptopcomputer.and.iphone", "Link a computer", tr("See your HolySteps on a computer, sent straight from this phone"), 0x8B5CF6) { CycleLockGate { LinkComputerView() } }
                            link("shippingbox", "Bring your data", tr("Coming from another app? Bring your periods, journal, baby log or streak with you"), 0x8B5CF6) { CycleLockGate { BringDataView() }.environmentObject(store) }
                            item("globe", "Language", i18n.choice == .system ? tr(i18n.choice.label) : i18n.choice.label, 0x8B5CF6) { sheet = .language }
                            // Teen Mode has no account: signing out erases this iPhone's HolySteps data (TeenSignOut).
                            if TeenProfile.isTeen {
                                item("rectangle.portrait.and.arrow.right", TeenSignOut.rowTitle, tr(TeenSignOut.rowValue), 0xEF4444) { confirmTeenSignOut = true }
                            }
                        }
                        }
                        if profileTab == 2 {
                        if !TeenProfile.isTeen {
                            EditHomeButton(faith: showsFaith, focus: focusedTab, lifeStage: lifeStage)
                                .padding(.horizontal, 20).padding(.top, 8)
                        }
                        SectionHeader(title: "Appearance").padding(.top, 8)
                        ThemeModeToggle().padding(.horizontal, 20)
                        SectionHeader(title: "Voice pace").padding(.top, 8)
                        VoicePaceToggle().padding(.horizontal, 20)
                        T("How fast Grace and the other voices speak. The Bible reader has its own speed.")
                            .font(.hs(12)).foregroundStyle(HS.textMuted).padding(.horizontal, 24).padding(.top, 4)

                        }
                        if profileTab == 1 {
                        group("Personal goals") {
                            VisionBoardLauncher {
                                SettingsRow(symbol: "target", title: "Vision Board", value: tr("View your goals"), hex: 0x8B5CF6)
                            }
                        }
                        group("About you") {
                            item(store.gender == "male" ? "person" : "person", "I am",
                                 store.gender == "male" ? tr("A man") : (store.gender == "female" ? tr("A woman") : tr("Tap to choose")), 0x14B8A6) { if store.gender.isEmpty { sheet = .gender } else { genderLocked = true } }
                            AgeCatchUpRow()
                            // Android's Birth Year (shared with Checkups' year, so the two always agree).
                            item("gift", "Birth Year", birthYear > 0 ? "\(birthYear)" : tr("Optional — helps pick content for your age"), 0x14B8A6) {
                                birthYearText = birthYear > 0 ? "\(birthYear)" : ""; showBirthYear = true
                            }
                            if store.gender == "female" {
                                let season = Profile.seasons.first { $0.id == Profile.season } ?? Profile.seasons[0]
                                item("leaf", "Life Stage", "\(season.emoji) \(tr(season.label))", 0x14B8A6) { sheet = .season }
                            }
                            // Past menopause there is no cycle to set (Android hides these rows too).
                            if store.gender == "female" && lifeStage != "POSTMENOPAUSE" {
                                item("arrow.triangle.2.circlepath", "Cycle Length", tr("\(store.cycleLength) days"), 0xEC4899) { sheet = .cycleLength }
                                item("calendar", "Period Length", tr("\(store.periodLength) days"), 0xEC4899) { sheet = .periodLength }
                            }
                            let conds = HealthProfile.conditions
                            let offered = HealthProfile.offered(male: store.gender == "male")
                            item("stethoscope", "Wellness Profile",
                                 conds.isEmpty ? tr("Optional — conditions you live with")
                                               : offered.filter { conds.contains($0.id) }.map { tr($0.label) }.joined(separator: ", "),
                                 0xEC4899) { sheet = .healthProfile }
                        }
                        // Same rows, in the same order, as Android's Goals.
                        group("Goals") {
                            item("figure.walk", "Daily Step Goal", tr("\(stepGoal.formatted()) steps"), 0x8B5CF6) { sheet = .stepGoal }
                            item("ruler", "Distance Units", distanceUnit == "km" ? tr("Kilometers (km)") : tr("Miles (mi)"), 0x06B6D4) { sheet = .units }
                            // A weekly day of rest: the step goal rests too. Tapping steps through Off, Sunday, Saturday.
                            item("leaf", "Sabbath Rest", sabbathDay == 1 ? tr("Sundays: streaks and the step goal rest")
                                 : sabbathDay == 7 ? tr("Saturdays: streaks and the step goal rest") : tr("Off · tap to choose Sunday or Saturday"), 0x8B5CF6) {
                                sabbathDay = sabbathDay == 0 ? 1 : (sabbathDay == 1 ? 7 : 0)
                            }
                            item("figure.walk.motion", "Step Counter", !steps.available ? tr("Manual logging") : (steps.asked ? tr("Apple Health") : tr("Off · allow Apple Health")), 0x22C55E) {
                                if steps.available && !steps.asked { Task { await steps.request() } } else { openURL(URL(string: "x-apple-health://")!) }
                            }
                        }
                        // Guideline 2.5.1: Apple Health is named plainly, with what HolySteps reads and writes (AppleHealth.swift).
                        group("Apple Health") {
                            link("heart.fill", "Apple Health", tr("What HolySteps reads and writes, and your choices"), 0xFF3B30) { AppleHealthView() }
                        }
                        }
                        if profileTab == 2 {
                        // Same rows, in the same order, as Android's Faith and content.
                        group("Faith and content") {
                            // Android's FaithContentSwitch: Faith or Wellness, the choice setup asks first.
                            FaithContentRow()
                            // Android's AiFeaturesSwitch: one switch for everything an AI writes.
                            VStack(alignment: .leading, spacing: 6) {
                                // Turning it on goes through the consent sheet, which names what is sent and to whom.
                                Toggle(isOn: Binding(get: { aiOn }, set: { on in if on { askAI = true } else { aiOn = false } })) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        T("Use smart features").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                                        T(aiOn ? "On: Faith Chat and journal reflections are written by an AI service. Faith Chat sends only what you type; journal entries are sent only with the health switch below."
                                              : "Off: none of these run, and nothing you write is sent to the service.")
                                            .font(.hs(12)).foregroundStyle(HS.textMuted)
                                    }
                                }
                                .tint(HS.goldButton)
                                .padding(.horizontal, 16).padding(.vertical, 14)
                                .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
                                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.goldEdge.opacity(aiOn ? 0.55 : 0.22), lineWidth: 1))
                                if aiOn { AIUseMyDataRow(); AIHealthConsentRow() }
                                if aiOn {
                                    Toggle(isOn: Binding(get: { aiAgeOk && AIAge.birthYear != nil },
                                                         set: { on in if on { askAge = true } else { AIAge.clear(); aiAgeOk = false } })) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            T("I'm 18 or older").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                                            T("AI chat is for adults. Your birth year stays on this phone.").font(.hs(12)).foregroundStyle(HS.textMuted)
                                        }
                                    }
                                    .tint(HS.goldButton)
                                    .padding(.horizontal, 16).padding(.vertical, 14)
                                    .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
                                    .sheet(isPresented: $askAge) { AIAgeSheet() }
                                }
                                T("Smart features are AI, not a person, and not therapy or medical advice.").font(.hs(11)).foregroundStyle(HS.textSubtle)
                                T("Grace and Michael, the narrators, are computer voices.").font(.hs(11)).foregroundStyle(HS.textSubtle)
                            }
                            .sheet(isPresented: $askAI) { AIConsentSheet() }
                            if !TeenProfile.isTeen {
                                Picker(tr("Show in the app"), selection: $focusedTab) {
                                    T("All tabs").tag(0)
                                    if showsFaith { T("Faith only").tag(1) }
                                    T("Fitness only").tag(2)
                                    let healthLabel = store.gender == "male" ? "Men’s wellness only" :
                                        (store.gender == "female" ? "Women’s wellness only" : tr("Wellness"))
                                    Text(healthLabel).tag(3)
                                }.pickerStyle(.menu)
                                .onChange(of: focusedTab) { value in
                                    if value == 2 || value == 3 { contentMode = ContentMode.wellness.rawValue }
                                }
                            }
                            // Faith in Fitness: faith in walks and workouts only (Faith mode; Wellness already has none). Never locked.
                            if showsFaith {
                                FitnessFaithRow()
                                let now = Bible.known.first { $0.id == bible.translationId }
                                item("book", "Bible language", now.map { "\($0.language) · \($0.id)" } ?? "English", 0x0EA5E9) { sheet = .bibleLanguage }
                                let stage = Profile.faithStages.first { $0.0 == faithStage } ?? Profile.faithStages[2]
                                item("leaf", "Faith Walk", "\(stage.1) \(tr(stage.2))", 0xF59E0B) { sheet = .faithWalk }
                                let trad = Profile.traditions.first { $0.0 == faithTradition } ?? Profile.traditions[3]
                                item("building.columns", "Faith Tradition", "\(trad.1) \(tr(trad.2))", 0x8B5CF6) { sheet = .tradition }
                            }
                            item("mic", "Narrator", VoicePacks.narrators.first { $0.id == listening.narrator }?.name ?? "Grace", 0x8B5CF6) { sheet = .narrator }
                            if showsFaith {
                                item("calendar.badge.clock", "Weekly sermon", tr("Day and reminder"), 0x8B5CF6) { sheet = .sermon }
                            }
                        }
                        group("Reminders and routines") {
                            let rem = Profile.reminders.first { $0.0 == reminderTime } ?? Profile.reminders[0]
                            item("bell", "Daily reminder", "\(rem.1) \(tr(rem.2))", 0xF59E0B) { sheet = .reminder }
                        }
                        group("Phone widgets") {
                            if showsFaith && !TeenProfile.isTeen {
                                item("rectangle.on.rectangle", "Faith widgets", "Themes, prayers & art", 0x7652C8) { sheet = .faithWidgets }
                            }
                            if MotivationSettings.available {
                                item("quote.bubble", "Daily motivation widget", MotivationSettings.summary, 0xF59E0B) { sheet = .motivation }
                            }
                        }
                        group("Notifications") {
                            item("bell.badge", "Notifications", tr("App alerts"), 0xF59E0B) {
                                openURL(URL(string: "app-settings:")!)
                            }
                            link("alarm", "Wake-up alarm", WakeAlarm.on ? WakeAlarm.timeLabel : tr("Off"), 0xF59E0B) { WakeAlarmView() }
                            link("moon.stars", "Bedtime reminder", BedtimeReminder.on ? tr("On") : tr("Off"), 0x8B5CF6) { SleepView() }
                            link("calendar", "Weekly recap", RecapReminder.on ? tr("On") : tr("Off"), 0x8B5CF6) { WeeklyRecapView() }
                            item("mic", "Sleep sounds with stories",
                                 sleepListener.autoListen ? tr("On · logs snoring, talking and loud noises overnight when a sleep story starts · stays on this phone") : tr("Off"), 0x8B5CF6) {
                                if sleepListener.autoListen { sleepListener.autoListen = false } else { askSleepMic = true }
                            }
                            item("figure.walk", "Step & streak nudges",
                                 dayNudgesOn ? tr("On · at most one of each a day, never on rest days") : tr("Off"), 0xF59E0B) {
                                dayNudgesOn.toggle(); DayNudges.setEnabled(dayNudgesOn, store: store, steps: steps)
                            }
                            item("sunrise", "Morning stretch",
                                 morningStretchOn ? tr("On · offered when you start moving in the morning") : tr("Off"), 0xF59E0B) {
                                morningStretchOn.toggle(); MorningStretch.setEnabled(morningStretchOn)
                            }
                            // Step milestones and the optional walk-after-meals tip (StepMilestoneSettingsSheet).
                            item("flag.checkered", "Step milestones", milestonesOn ? tr(StepMilestones.settingsOn) : tr("Off"), 0xF59E0B) {
                                sheet = .milestones
                            }
                            link("alarm.waves.left.and.right", "My reminders", tr("Drink water, move, bedtime and medicine"), 0x8B5CF6) { MyRemindersView() }
                        }
                        // Same sections, in the same order, as Android's Profile (ProfileScreen.kt).
                        group("People and safety") {
                            link("shield.lefthalf.filled", "Safety circle", "", 0x60A5FA) { SafetyCircleView() }
                            link("person.2", "Accountability partner", tr("Someone to look out for you, and you for them"), 0x8B5CF6) { AccountabilityPartnerView() }
                            link("person.3", "Family Relay", tr("Shared streak"), HS.goldEdgeHex) { FamilyRelayView() }
                            link("figure.and.child.holdinghands", "Kids profiles", "", 0x60A5FA) { KidsProfilesView() }
                            link("hand.raised", "Blocked people", tr("See and unblock people you've blocked"), 0xF43F5E) { BlockedPeopleView() }
                        }
                        group("Devices") {
                            link("heart.fill", "Apple Health", tr("What HolySteps reads and writes"), 0xFF3B30) { AppleHealthView() }
                            link("applewatch", "Rings & watches", WearableModel.shared.on ? tr("Connected") : tr("Connect"), 0x56B892) { RingsWatchesView() }
                        }
                        }
                        if profileTab == 3 {
                        // One place for help, first on this tab (WCAG 3.2.6 Consistent Help). There's no phone line.
                        group("Get help") {
                            item("questionmark.circle", "Help center", tr("Answers to common questions"), HS.goldEdgeHex) { openURL(HelpLinks.helpCenter) }
                            // Email support opens the person's own Mail with a visible, editable diagnostic summary.
                            SupportMailRows()
                            SupportReportRow()
                            // Only while "Screens and features I use" is on: the random ID support can look up (copy on tap).
                            SupportIDRow()
                        }
                        group("About") {
                            link("questionmark.circle", "How HolySteps works", "", HS.goldEdgeHex) { HowItWorksView() }
                            link("hand.raised", "Our promises to you", "", HS.goldEdgeHex) { TrustView() }
                            item("doc.text", "Terms of Service", "", 0x9F948B) { openURL(URL(string: AppLinks.site + "/terms")!) }
                            item("lock", "Privacy Policy", "", 0x9F948B) { openURL(URL(string: AppLinks.site + "/privacy")!) }
                            // Legal notice (Germany, DDG § 5): "Impressum" in German.
                            link("building.columns", "Imprint", "", 0x9F948B) { ImprintView() }
                        }
                        }
                        if profileTab == 0 {
                        group("Your data") {
                            link("waveform.path", "Your rhythms", tr("What HolySteps has learned, and your controls"), 0x8B5CF6) { AboutYouView().environmentObject(store) }
                            link("map", "Map privacy", tr("Hide the start, end and private places on walks you share"), 0x8B5CF6) { MapPrivacyView() }
                            // Everything this phone keeps, readable, in a zip made here and saved or shared where the person chooses.
                            MyDataExportRow()
                            Button(role: .destructive) { confirmErase = true } label: {
                                T("Erase all my data on this phone").font(.hs(14, .semibold)).foregroundStyle(HS.ink(0xFCA5A5))
                                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                                    .background(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(hex: 0xFCA5A5).opacity(0.5), lineWidth: 1))
                            }
                            // "Delete my account" (Guideline 5.1.1(v)): the HolySteps account on our servers, at once. Teen Mode
                            // yes; never in a Kids Profile (it has no account).
                            if !KidsMode.active && ServerAccount.shared.available {
                                DeleteAccountRow(onErase: { eraseThisPhone() })
                            }
                        }
                        }
                        D("HolySteps \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")")
                            .font(.hs(12)).foregroundStyle(HS.textMuted).frame(maxWidth: .infinity).padding(.top, 20)
                        Spacer().frame(height: 100)
                    }
                }
                .ignoresSafeArea(edges: .top)
            }
            .toolbar(.hidden, for: .navigationBar)
            .overlay(alignment: .topTrailing) { TabSearchButton() }
            .sheet(item: $sheet) { s in sheetView(s) }
            .onChange(of: profileTab) { t in AppTelemetry.screen(t == 2 ? "settings" : "profile") }
            .sleepMicRequest($askSleepMic) { ok in sleepListener.autoListen = ok }
            .alert(tr("Birth Year"), isPresented: $showBirthYear) {
                TextField(tr("Year"), text: $birthYearText).keyboardType(.numberPad)
                Button(tr("Save")) {
                    if let y = Int(birthYearText.trimmingCharacters(in: .whitespaces)), (1900...Calendar.current.component(.year, from: Date())).contains(y) { birthYear = y }
                    else if birthYearText.trimmingCharacters(in: .whitespaces).isEmpty { birthYear = 0 }
                    Task { await ProfileSync.run(store: store, force: true) }
                }
                Button(tr("Cancel"), role: .cancel) {}
            } message: { Text(tr("Optional — helps pick content for your age")) }
            .alert(tr("Set when you signed up"), isPresented: $genderLocked) {
                Button(tr("OK"), role: .cancel) {}
            } message: {
                Text(tr("This can't be changed in the app. If it was set by mistake, email support@holysteps.org and we'll fix it."))
            }
            .alert(tr("Erase all data?"), isPresented: $confirmErase) {
                Button(tr("Erase"), role: .destructive) { eraseThisPhone() }
                Button(tr("Cancel"), role: .cancel) {}
            } message: { T("This removes your prayers, journal, cycle dates, reading streak, Bible highlights and notes from this phone.") }
            .alert(tr(TeenSignOut.title), isPresented: $confirmTeenSignOut) {
                Button(tr(TeenSignOut.confirm), role: .destructive) { TeenSignOut.run(erase: { () -> Void in eraseThisPhone() }) }
                Button(tr("Cancel"), role: .cancel) {}
            } message: { Text(TeenSignOut.message()) }
        }
    }

    /// "Erase all my data on this phone", and what "Delete my account" offers once the account is deleted (DeleteAccountRow).
    private func eraseThisPhone() {
        store.prayers = []; store.journal = []; store.eraseCycleData()
        store.readDays = []; store.name = ""
        BibleState.shared.eraseAll()
        DevotionalState.shared.eraseAll()
        SermonWeek.shared.eraseHeard()
        QuizLog.shared.erase()
        ActivityLog.shared.erase(); FirstWeek.shared.eraseAll(); CycleLog.shared.erase(); CheckInStore.shared.erase(); CoachLog.shared.erase(); WalkStore.shared.erase(); MapPrivacyStore.shared.erase()
        Task { _ = await PartnerModel.shared.leave() }
        // My Faith Family: leave the tree of whoever brought this phone (best effort), then forget it.
        Task { await FaithFamilySync.leaveAndForget() }
        BabyStore.shared.erase()
        // The campaign on file and the linked usage ID: the server is asked to delete the ID, then it is forgotten here.
        InstallCampaign.forget()
        Task { await LinkedUsage.shared.eraseData() }
        // This phone's own copy of the sealed backup file (the copy in the person's folder is theirs to keep or delete).
        try? FileManager.default.removeItem(at: OwnBackup.privateURL)
        for k in ["rewardPoints", "bodyDays", "bodyConditions", "headaches", "tempLog", "calmChecks", "breathReadings", "ppChecks", "gardenBed", PastorCare.storeKey] {
            UserDefaults.hs.removeObject(forKey: k)
        }
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: title).padding(.top, 8)
            VStack(spacing: 8) { content() }.padding(.horizontal, 20)
        }
    }

    private func item(_ symbol: String, _ title: String, _ value: String, _ hex: UInt32, action: @escaping () -> Void) -> some View {
        Button(action: action) { SettingsRow(symbol: symbol, title: title, value: value, hex: hex) }.buttonStyle(.plain)
    }

    /// Teen Mode: rows for what it leaves out (account, sign-in, backup, sharing and people) aren't listed.
    @ViewBuilder private func link<Dest: View>(_ symbol: String, _ title: String, _ value: String, _ hex: UInt32, @ViewBuilder destination: @escaping () -> Dest) -> some View {
        if TeenProfile.showsTool(title) {
            NavigationLink { destination().onAppear { AppTelemetry.screen(title: title) } } label: { SettingsRow(symbol: symbol, title: title, value: value, hex: hex) }.buttonStyle(.plain)
        }
    }

    @ViewBuilder private func sheetView(_ s: Sheet) -> some View {
        switch s {
        case .name: NameSheet()
        case .gender:
            // Set once (at sign-up, or the first time an older account chooses); after that it can't be changed in the app.
            ChoiceSheet(title: "I am", options: [("female", "A woman"), ("male", "A man")], selected: store.gender) { if store.gender.isEmpty, !$0.isEmpty { store.gender = $0 } }
        case .language:
            ChoiceSheet(title: "Language", options: i18n.availableChoices.map { ($0.rawValue, $0 == .system ? tr($0.label) : $0.label) },
                        selected: i18n.choice.rawValue, note: "Automatic follows your iPhone's language.") {
                if let c = I18n.Choice(rawValue: $0) { i18n.setChoice(c) }
            }
        case .cycleLength: NumberSheet(title: "Cycle Length", suffix: "days", range: 15...90, value: store.cycleLength) { store.cycleLength = $0 }
        case .periodLength: NumberSheet(title: "Period Length", suffix: "days", range: 1...14, value: store.periodLength) { store.periodLength = $0 }
        case .stepGoal: StepGoalSheet()
        case .narrator:
            // Grace and the other recorded voices only: the phone's own voice never reads in HolySteps.
            ChoiceSheet(title: "Narrator voice", options: VoicePacks.narrators.map { ($0.id, $0.name) },
                        selected: listening.narrator, note: "Applies to Bible listening.") { listening.narrator = $0 }
        case .sermon: SermonSettingsView()
        case .bibleLanguage:
            let langs = Bible.languages(Bible.known)
            ChoiceSheet(title: "Bible language", options: langs.map { l in
                            let n = Bible.known.filter { $0.lang == l.code }.count
                            return (l.code, "\(l.name)  ·  \(n) \(tr(n == 1 ? "Bible" : "Bibles"))")
                        },
                        selected: Bible.known.first { $0.id == bible.translationId }?.lang ?? "en") {
                bible.translationId = Bible.defaultId(phoneLang: $0, catholic: faithTradition == "CATHOLIC")
            }
        case .units:
            ChoiceSheet(title: "Distance Units", options: [("mi", tr("Miles (mi)")), ("km", tr("Kilometers (km)"))], selected: distanceUnit) { distanceUnit = $0 }
        case .faithWalk:
            ChoiceSheet(title: "Your faith walk", options: Profile.faithStages.map { ($0.0, "\($0.1)  \(tr($0.2)) — \(tr($0.3))") },
                        selected: faithStage) { faithStage = $0 }
        case .season:
            ChoiceSheet(title: "Your season", options: Profile.seasons.map { ($0.id, "\($0.emoji)  \(tr($0.label)) — \(tr($0.description))") },
                        selected: Profile.season) { Profile.setSeason($0); lifeStage = UserDefaults.hs.string(forKey: "lifeStage") ?? "CYCLING" }
        case .tradition:
            ChoiceSheet(title: "Your faith tradition", options: Profile.traditions.map { ($0.0, "\($0.1)  \(tr($0.2)) — \(tr($0.3))") },
                        selected: faithTradition) { faithTradition = $0 }
        case .reminder:
            ChoiceSheet(title: "Daily reminder", options: Profile.reminders.map { ($0.0, "\($0.1)  \(tr($0.2))") },
                        selected: reminderTime, note: "A gentle daily nudge with your verse and streak.") { picked in
                reminderTime = picked
                Task { await Profile.scheduleDaily(picked) }
            }
        case .motivation: MotivationSheet()
        case .faithWidgets: FaithWidgetStudio()
        case .healthProfile: HealthProfileSheet(male: store.gender == "male")
        case .milestones: StepMilestoneSettingsSheet()
        }
    }
}

/// Shown in Profile › Plan and account when admin has granted full access.
struct AdminGrantBadge: View {
    let expiry: Date?
    /// A gift on the account (an admin's grant or a redeemed code): "Your plans are open until …".
    private var label: String {
        if let e = expiry {
            return tr("Your plans are open until {0}").replacingOccurrences(of: "{0}", with: e.formatted(date: .long, time: .omitted))
        }
        return tr("Your plans are open.")
    }
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "gift").font(.scaled(17)).foregroundStyle(HS.gold).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                T("Gift").font(.hs(12, .semibold)).foregroundStyle(HS.gold)
                D(label).font(.hs(13)).foregroundStyle(HS.text)
            }
            Spacer()
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(HS.goldButton.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.gold.opacity(0.4), lineWidth: 1))
    }
}

/// Android's SettingsItem: a tinted icon square, the title, a short value on the right (or a longer one beneath), ›.
struct SettingsRow: View {
    let symbol: String, title: String, value: String, hex: UInt32
    var body: some View {
        let asSubtitle = value.count > 18
        HStack(spacing: 12) {
            // Gold is the one accent; only a danger row (red) keeps its color.
            let danger = [0xEF4444, 0xF43F5E, 0xDC2626, 0xF87171].contains(hex)
            let tint: Color = danger ? HS.readable(hex) : HS.gold
            Image(systemName: symbol).font(.scaled(15)).foregroundStyle(tint)
                .frame(width: 36, height: 36).background(RoundedRectangle(cornerRadius: 8).fill(tint.opacity(0.1)))
            VStack(alignment: .leading, spacing: 2) {
                T(title).font(.hs(14)).foregroundStyle(HS.text)
                if asSubtitle { D(value).font(.hs(12)).foregroundStyle(HS.textMuted) }
            }
            Spacer(minLength: 6)
            if !asSubtitle && !value.isEmpty { D(value).font(.hs(12)).foregroundStyle(HS.textMuted).lineLimit(1) }
            D("›").font(.hs(18)).foregroundStyle(HS.textMuted)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.goldEdge.opacity(0.22), lineWidth: 1))
        .contentShape(Rectangle())
    }
}

struct ChoiceSheet: View {
    let title: String
    let options: [(String, String)]
    let selected: String
    var note: String? = nil
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        HSSheet(title: title) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(options.indices, id: \.self) { i in
                    let o = options[i]
                    Button { onPick(o.0); dismiss() } label: {
                        HStack {
                            D(o.1).font(.hs(15, o.0 == selected ? .semibold : .regular)).foregroundStyle(HS.text)
                            Spacer()
                            if o.0 == selected { Image(systemName: "checkmark").foregroundStyle(HS.gold) }
                        }
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 12).fill(o.0 == selected ? HS.goldButton.opacity(0.18) : HS.cardFill))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if let note { T(note).font(.hs(12)).foregroundStyle(HS.textMuted).padding(.top, 4) }
                Spacer()
            }
            .padding(20)
        }
        .presentationDetents([.medium])
    }
}

/// Android's number dialog: − value +, then Save.
struct NumberSheet: View {
    let title: String, suffix: String
    let range: ClosedRange<Int>
    @State var value: Int
    let onSave: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        HSSheet(title: title) {
            VStack(spacing: 20) {
                HStack(spacing: 28) {
                    Button { value = max(range.lowerBound, value - 1) } label: { D("−").font(.hs(28)).foregroundStyle(HS.faith).frame(width: 44, height: 44) }
                        .accessibilityLabel(tr("Less"))
                    T("\(value) \(suffix)").font(.hs(28, .bold)).foregroundStyle(HS.text)
                    Button { value = min(range.upperBound, value + 1) } label: { D("+").font(.hs(28)).foregroundStyle(HS.faith).frame(width: 44, height: 44) }
                        .accessibilityLabel(tr("More"))
                }
                GoldButton(title: "Save") { onSave(value); dismiss() }
            }
            .padding(24)
        }
        .presentationDetents([.height(260)])
    }
}

struct NameSheet: View {
    @EnvironmentObject var store: AppStore
    @State private var name = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        HSSheet(title: "Your name") {
            VStack(spacing: 18) {
                TextField(tr("Your first name"), text: $name).textFieldStyle(.roundedBorder).textContentType(.givenName)
                GoldButton(title: "Save") { store.name = name.trimmingCharacters(in: .whitespaces); dismiss() }
                    .disabled(!ContentFilter.isClean(name))
                if !ContentFilter.isClean(name) {
                    T(ContentFilter.message).font(.hs(12)).foregroundStyle(HS.gold).multilineTextAlignment(.center)
                }
            }
            .padding(24)
        }
        .presentationDetents([.height(270)])
        .onAppear { name = store.name }
    }
}

/// Profile › Appearance (Android ProfileScreen ThemeModeToggle): Dark, Sea, Canvas Dark and Canvas Light in one
/// rounded row; the chosen one is filled gold.
struct ThemeModeToggle: View {
    @EnvironmentObject var appearance: Appearance
    var body: some View {
        HStack(spacing: 4) {
            ForEach(ThemeMode.allCases) { m in
                let on = appearance.mode == m
                Button { appearance.mode = m } label: {
                    HStack(spacing: 4) {
                        T(m.emoji).font(.scaled(13))
                        T(m.label).font(.hs(13, on ? .bold : .regular))
                    }
                    .foregroundStyle(on ? HS.onGold : HS.textMuted)
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(on ? HS.goldFill : AnyShapeStyle(Color.clear)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
                .accessibilityIdentifier("theme-\(m.rawValue)")
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HS.goldEdge.opacity(0.24), lineWidth: 1))
    }
}

/// Android's Profile header: the meadow photo is the card, under a soft shade that deepens toward the bottom, with a
/// violet-gold edge, the gold avatar with initials, and the name.
struct ProfileHeaderCard: View {
    let name: String
    let onTapName: () -> Void
    @ObservedObject private var avatar = AvatarStore.shared
    @State private var pick: PhotosPickerItem?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let initials = name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
        VStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                ZStack {
                    if HS.isSea {
                        Circle().fill(LinearGradient(colors: [Color(hex: 0xF1D7A8), HS.goldButton, Color(hex: 0xB98C52)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        Circle().strokeBorder(HS.goldEdge, lineWidth: 1.5)
                    } else {
                        GoldSatin(shape: Circle())
                        Circle().strokeBorder(HS.goldFrame, lineWidth: 1.5)
                    }
                    if let img = avatar.image {
                        Image(uiImage: img).resizable().scaledToFill().frame(width: 80, height: 80).clipShape(Circle())
                    } else {
                        fallback(initials)
                    }
                    if avatar.uploading { ProgressView().tint(.white) }
                }
                .frame(width: 80, height: 80)
                // A separate control from the name button below, not nested inside it — a picker inside another
                // tappable element's label would just have its taps swallowed by the outer control.
                PhotosPicker(selection: $pick, matching: .images) {
                    Image(systemName: "camera.fill").font(.scaled(11, weight: .semibold)).foregroundStyle(HS.onGold)
                        .frame(width: 24, height: 24).background(GoldSatin(shape: Circle()))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5))
                }
                .accessibilityLabel(tr("Change your photo"))
                .offset(x: 3, y: 3)
            }
            Button(action: onTapName) {
                D(name.isEmpty ? tr("Welcome") : name).font(.hs(22, .semibold)).foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .accessibilityHint(tr("Change your name"))
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16).padding(.vertical, 22)
        .background {
            Image("profile_bg_meadow").resizable().scaledToFill().accessibilityHidden(true)
                .overlay(LinearGradient(colors: [HS.deepInk.opacity(Double(0x38) / 255), HS.deepInk.opacity(Double(0x66) / 255),
                                                 HS.deepInk.opacity(Double(0xB3) / 255)], startPoint: .top, endPoint: .bottom))
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(HS.isRich ? AnyShapeStyle(HS.goldFrame) : AnyShapeStyle(LinearGradient(colors: [Color(hex: 0x9D7FEA), HS.goldEdge, Color(hex: 0x9D7FEA)], startPoint: .topLeading, endPoint: .bottomTrailing)), lineWidth: 1.5))
        .onChange(of: pick) { item in
            Task { if let d = try? await item?.loadTransferable(type: Data.self) { _ = await avatar.setPhoto(d) }; pick = nil }
        }
        .alert(tr("Photo"), isPresented: Binding(get: { avatar.message != nil }, set: { if !$0 { avatar.message = nil } })) {
            Button(tr("OK")) { avatar.message = nil }
        } message: { T(avatar.message ?? "") }
    }

    @ViewBuilder private func fallback(_ initials: String) -> some View {
        if initials.isEmpty { Image(systemName: "person.fill").font(.scaled(30)).foregroundStyle(HS.onGold) }
        else { D(initials).font(.hs(28, .bold)).foregroundStyle(HS.onGold) }
    }
}

/// "Delete my account" (Android: AccountDeletion; App Review Guideline 5.1.1(v)): deletes the HolySteps account on our
/// servers right away, for good (AccountDeletion.swift). There is no waiting period and nothing to undo. Before it's
/// confirmed, the person is reminded that an App Store subscription must be canceled in Settings (Apple bills it until
/// then), with Apple's Manage Subscriptions sheet a tap away. Once the server has taken it this iPhone forgets the
/// account, and the person is offered the erase of this iPhone's HolySteps data too (onErase). Teen Mode: shown. Kids
/// Profile: never shown (ProfileView).
struct DeleteAccountRow: View {
    enum Status: Equatable { case idle, sending, done(AccountDeletion.Outcome), failed }
    var onErase: () -> Void = {}
    @State private var status = Status.idle
    @State private var confirm = false
    @State private var offerErase = false
    @State private var erased = false

    private var doneOutcome: AccountDeletion.Outcome? {
        if case .done(let o) = status { return o }
        return nil
    }
    private var finished: Bool { doneOutcome != nil }

    var body: some View {
        VStack(spacing: 6) {
            Button(role: .destructive) { confirm = true } label: {
                T(finished ? "Account deleted" : status == .sending ? "Deleting your account…" : "Delete my account")
                    .font(.hs(14, .semibold)).foregroundStyle(HS.ink(0xFCA5A5))
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(hex: 0xFCA5A5).opacity(0.5), lineWidth: 1))
            }
            .disabled(status == .sending || finished)
            .accessibilityIdentifier("delete-account")
            if let o = doneOutcome {
                T(AccountDeletion.message(o))
                    .font(.hs(12)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
                if erased {
                    T("The HolySteps data on this iPhone was erased.")
                        .font(.hs(12)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
                }
            } else if status == .failed {
                T(AccountDeletion.message(.failed))
                    .font(.hs(12)).foregroundStyle(HS.ink(0xF59E0B)).multilineTextAlignment(.center)
            }
        }
        .alert(tr("Delete my account?"), isPresented: $confirm) {
            Button(tr("Manage subscriptions")) { Task { await StoreKitManager.shared.showManageSubscriptions() } }
            Button(tr("Delete now"), role: .destructive) { Task { await delete() } }
            Button(tr("Cancel"), role: .cancel) {}
        } message: {
            T("Your HolySteps account is deleted from our servers right away and this can't be undone: your Account ID, any gift or redeemed code on it, your profile, posts and group memberships are erased, and this iPhone is signed out of it. Payment records the law requires us to keep stay, without your name or email.\n\nDeleting your account doesn't cancel an App Store subscription. Cancel it in your iPhone's Settings, under your name then Subscriptions, or tap Manage subscriptions.")
        }
        .alert(tr("Also erase this iPhone's data?"), isPresented: $offerErase) {
            Button(tr("Erase"), role: .destructive) { onErase(); erased = true }
            Button(tr("Keep it on this iPhone"), role: .cancel) {}
        } message: {
            T("Your prayers, journal, cycle dates, reading streak, Bible highlights and notes are on this iPhone, not on the account. Erase them too, or keep them here. If you keep using HolySteps, it starts a new, empty account.")
        }
    }

    private func delete() async {
        status = .sending
        let outcome = await AccountDeletion.run()
        if AccountDeletion.signsOut(outcome) {
            status = .done(outcome)
            offerErase = true
        } else {
            status = .failed
        }
    }
}
