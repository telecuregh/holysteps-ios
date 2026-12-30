import SwiftUI

/// The fourth tab: Android's CycleScreen for women (Today, Plan, Insights, More), and a men's wellness rhythm for men.
struct CycleView: View {
    @EnvironmentObject var store: AppStore
    @SealedStorage("lifeStage") private var lifeStage = "CYCLING"

    // Only a cycle tracker collects cycle logs. Never ask while a profile is loading.
    var body: some View {
        if TeenProfile.isTeen {
            NavigationStack {
                if store.gender == "female" {
                    FirstUseConsentGate(area: .cycle) { CycleLockGate { TeenCycleView() } }
                } else {
                    TeenBodyMindView()
                }
            }
        } else if store.gender == "male" {
            MensWellnessView()
        } else if store.gender != "female" {
            WellnessProfileChoice()
        } else if lifeStage == "POSTMENOPAUSE" {
            VitalityView()
        } else {
            FirstUseConsentGate(area: .cycle) { CycleLockGate { WomensCycleView() } }
        }
    }
}

/// Someone signing into a new phone can bring a profile over or make the one-time
/// choice here. Opening the tab never starts cycle tracking or changes a profile.
private struct WellnessProfileChoice: View {
    @EnvironmentObject var store: AppStore
    @State private var choice: String?

    var body: some View {
        NavigationStack {
            ZStack {
                HSBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ScreenTitle(text: "Wellness")
                        T("I am").font(.hs(18, .semibold)).foregroundStyle(HS.text)
                        option("male", "A man", "dumbbell")
                        option("female", "A woman", "leaf")
                        T("This can't be changed in the app. If it was set by mistake, email support@holysteps.org and we'll fix it.")
                            .font(.hs(14)).foregroundStyle(HS.textSecondary)
                        GoldButton(title: "Continue") {
                            guard let choice, store.gender.isEmpty else { return }
                            store.gender = choice
                        }
                        .accessibilityIdentifier("wellness-save-choice")
                        .disabled(choice == nil)
                        .opacity(choice == nil ? 0.5 : 1)
                        if !KidsMode.active && !TeenProfile.isTeen {
                            NavigationLink {
                                PhoneMoveView()
                            } label: {
                                Label(tr("Transfer between phones"), systemImage: "iphone.gen3.radiowaves.left.and.right")
                                    .frame(maxWidth: .infinity, minHeight: 48)
                            }
                            .foregroundStyle(HS.goldText)
                        }
                    }
                    .frame(maxWidth: 540)
                    .padding(24)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func option(_ value: String, _ label: String, _ symbol: String) -> some View {
        Button { choice = value } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol).foregroundStyle(HS.goldText)
                T(label).font(.hs(17, .semibold)).foregroundStyle(HS.text)
                Spacer()
                Image(systemName: choice == value ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(choice == value ? HS.goldText : HS.textSecondary)
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 18).fill(HS.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(choice == value ? HS.goldEdge : HS.cardRim))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(tr(label)))
        .accessibilityAddTraits(choice == value ? .isSelected : [])
    }
}

private func prettyDate(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day().locale(I18n.shared.locale)) }

struct WomensCycleView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var log = CycleLog.shared
    @ObservedObject private var preg = PregnancyMode.shared
    @ObservedObject private var loss = PregnancyLoss.shared
    @State private var tab = 0
    @State private var planTab = 0
    @State private var showLog = false
    /// "Saved. You're on day N of your cycle", after Period days is saved.
    @State private var savedNote: String?
    /// While set, "Undo" next to the saved note puts back exactly what was saved before.
    @State private var undoUntil: Date?
    /// Redraws after "Pause predictions" (kept in UserDefaults).
    @State private var pauseTick = 0
    private var isStaleNow: Bool { store.periodStarts.last.map { CycleLogic.isStale(lastStart: $0, length: store.cycleLength) } ?? false }
    @State private var confirmDelete = false
    @State private var showPrivacyMore = false
    @ObservedObject private var eng = EngagementStore.shared
    @State private var showAllTools = false
    /// Android's "New parents, sharing and loss" entry: those cards stay folded until she opens them.
    @State private var moreSupport = false
    /// Android's "Signs, history and cycle facts" entry: open from the start for someone trying to conceive.
    @State private var moreInsights = UserDefaults.hs.string(forKey: "cycleGoal") == "CONCEIVE"
    @State private var showMoreSymptoms = false
    @ObservedObject private var account = AccountStore.shared
    @State private var insightsPaywall = false
    @SealedStorage("cycleGoal") private var cycleGoal = "WELLNESS"
    @SealedStorage("lifeStage") private var lifeStage = "CYCLING"
    @SealedStorage("stepGoal") private var stepGoal = 8000
    @SealedStorage("sabbathDay") private var sabbathDay = 0

    // Progressive disclosure: cards appear as the user engages. Existing history counts,
    // a symptom-focused goal shows Severity at once, and every hidden card stays one tap away.
    private var periodCount: Int { max(eng.periodLogCount, store.periodStarts.count) }
    /// Android: PCOS, endometriosis or PMDD in the health profile shows Severity at once.
    private var severityCondition: Bool { !HealthProfile.conditions.isDisjoint(with: ["PCOS", "ENDOMETRIOSIS", "PMDD"]) }
    private var showSeverity: Bool { showAllTools || severityCondition || periodCount >= 3 }
    private var showPartner: Bool  { showAllTools || periodCount >= 7 }
    private var showCircles: Bool  { showAllTools || eng.moodCheckCount >= 5 }
    private var showSkin: Bool     { showAllTools || periodCount >= 10 }
    private var hiddenToolCount: Int { [showSeverity, showPartner, showCircles, showSkin].filter { !$0 }.count }
    /// The tab and its header stay "Cycle" in every season; only the line under it follows the season.
    private var seasonSubtitle: String {
        cycleGoal == "CONCEIVE" ? "fertility & support"
            : cycleGoal == "PREGNANT" ? "your pregnancy & support"
            : cycleGoal == "POSTPARTUM" ? "recovery & new-parent support"
            : lifeStage == "PERIMENOPAUSE" ? "your changing rhythm"
            : "your rhythm & season"
    }

    var body: some View { TeenGuard(screen: "WomensCycleView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        let rhythm = Rhythm(store: store)
        NavigationStack {
            ZStack {
                HSBackground()
                ScrollViewReader { scroll in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            if HS.mode == .dark && !TeenProfile.isTeen {
                                SignatureBanner(name:"bloom") {
                                    VStack(alignment:.leading,spacing:8) {
                                        T("Women’s Wellness").font(.system(size:32,weight:.semibold,design:.serif))
                                        T(seasonSubtitle).font(.accent(18))
                                    }.foregroundStyle(.white).padding(.trailing,74)
                                }
                            } else {
                                ScreenPhoto(name: "screen_cycle")
                            VStack(alignment: .leading, spacing: 0) {
                                T("Cycle").font(.hs(28)).foregroundStyle(HS.text)
                                ItalicAccent(text: seasonSubtitle, size: 19)
                            }
                            .padding(.top, 40).padding(.horizontal, 20).padding(.bottom, 12)
                            }
                            CycleModeChips()
                            // Four tabs (Android's CycleScreen): Mental Health opens from More, on its own screen.
                            SubTabs(tabs: cycleGoal == "PREGNANT" ? ["Today", "Plan", "Pregnancy", "More"]
                                    : cycleGoal == "POSTPARTUM" ? ["Today", "Plan", "Recovery", "More"]
                                    : ["Today", "Plan", "Insights", "More"], selected: $tab)
                            switch tab {
                            case 0:
                                if !loss.isActive { WellnessFocus(name: store.name, stage: lifeStage == "PERIMENOPAUSE" ? "PERIMENOPAUSE" : (["CONCEIVE", "PREGNANT", "POSTPARTUM"].contains(cycleGoal) ? cycleGoal : "PERIODS"), low: (CheckInStore.shared.today?.energy ?? 6) <= 3) }
                                today(rhythm)
                            case 1: plan(rhythm)
                            case 2: insights(rhythm)
                            default: more
                            }
                            Spacer().frame(height: 100)
                        }
                    }
                    .ignoresSafeArea(edges: .top)
                    .fullScreenCover(isPresented: $showLog, onDismiss: {
                        // Saving replaces a short setup card with the full cycle ring.
                        // Keep the result in view after dismissal, without jumping on Cancel.
                        if savedNote != nil && tab == 0 {
                            scroll.scrollTo("cycle-today-result", anchor: .center)
                        }
                    }) { periodEditor }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .overlay(alignment: .topTrailing) { TabSearchButton() }
        }
    }

    /// On her period today (a logged period still going, or a start logged the old way within her period length).
    private var onPeriod: Bool {
        PeriodDays.isOnPeriod(days: store.periodDays, starts: store.periodStarts, periodLength: store.periodLength, confirmed: store.confirmedStarts)
    }

    /// Period days: mark the days she bled, then Save. When she isn't on her period, today comes marked already.
    private var periodEditor: some View {
        PeriodDaysEditor(days: store.periodDays,
                         legacy: store.legacyStarts,
                         confirmed: store.confirmedStarts, periodLength: store.periodLength, cycleLength: store.cycleLength,
                         premark: !onPeriod, showPredictions: !CycleMode.pausesPredictions) { days, legacy, confirmed in
            let added = store.savePeriodDaysFromEditor(days, legacy: legacy, confirmed: confirmed)
            if !added.isEmpty { CycleMode.userPaused = false }   // a new period ends the pause
            for start in added { loss.periodLogged(start) }
            if let day = Rhythm(store: store).cycleDay {
                savedNote = tr("Saved. You're on day \(day) of your cycle")
            } else {
                savedNote = tr("Saved")
            }
            // Undo stays for 10 seconds, then the save is final.
            undoUntil = Date().addingTimeInterval(10)
            Task { try? await Task.sleep(nanoseconds: 10_000_000_000); if let u = undoUntil, u <= Date() { undoUntil = nil; store.forgetUndo() } }
        }
    }

    // MARK: Today

    private var goal: String { cycleGoal }
    private var pregnantDue: Date? { goal == "PREGNANT" ? preg.due : nil }

    @ViewBuilder private func today(_ r: Rhythm) -> some View {
        let hasData = !store.periodStarts.isEmpty
        let peri = CycleMode.perimenopause
        let postpartum = goal == "POSTPARTUM"
        let _ = pauseTick
        Spacer().frame(height: 12)
        PrivacyPromiseBar { tab = 3 }.padding(.horizontal, 20)
        Spacer().frame(height: 10)
        if loss.isActive {
            PregnancyLossCard().padding(.horizontal, 20).padding(.bottom, 12)
        }
        // Soft gold glow; on period days a quiet rose (kept, at a lower strength).
        let periodGlow: Bool = hasData && r.phase == .menstrual && !CycleMode.pausesPredictions
        GlassCard(glow: periodGlow ? HS.cycle : HS.goldButton, warm: true, glowOpacity: periodGlow ? 0.10 : nil, keepGlowColor: periodGlow) {
            VStack(spacing: 0) {
                if goal == "PREGNANT" && pregnantDue == nil {
                    D("🤰").font(.scaled(56))
                    T("Pregnancy mode").font(.hs(20, .bold)).foregroundStyle(HS.text).padding(.top, 8)
                    T("Add your due date for week-by-week notes and pregnancy-safe movement. Period predictions stay off.")
                        .font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
                } else if postpartum {
                    D("🍼").font(.scaled(56))
                    T("Postpartum recovery").font(.hs(20, .bold)).foregroundStyle(HS.text).padding(.top, 8)
                    T("Gentle recovery, rest, mood check-ins and new-parent support. Period predictions stay off until you log that they returned.")
                        .font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
                } else if !hasData && goal != "PREGNANT" {
                    D("🌸").font(.scaled(56))
                    T(goal == "CONCEIVE" ? "Set up fertility tracking" : "Let's set up your cycle")
                        .font(.hs(20, .bold)).foregroundStyle(HS.text).padding(.top, 8)
                    T(goal == "CONCEIVE" ? "Log the first day of your last period to estimate your fertile window and begin recording fertility signs."
                      : "Log the first day of your last period to unlock your phase, predictions, and daily wellness plan.")
                        .font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
                } else if let due = pregnantDue {
                    PregnancyRingHero(due: due)
                } else if let day = r.cycleDay, let phase = r.phase, let last = store.periodStarts.max() {
                    let pred = CycleLogic.predict(lastStart: last, length: store.cycleLength, periodLength: store.periodLength)
                    let stale = CycleLogic.isStale(lastStart: last, length: store.cycleLength)
                    if !CycleMode.pausesPredictions && !stale {
                        // The phase ring: period, follicular, fertile window and luteal days from her own cycle and
                        // period length and the predicted ovulation day, with a dot on today.
                        let ringLength: Int = max(day, max(1, store.cycleLength))
                        let ringPeriod: Int = max(1, min(store.periodLength, ringLength))
                        let ovDay: Int? = CycleModel.showsOvulation
                            ? CycleModel.ovulationDay(cycleLength: ringLength, periodLength: ringPeriod, luteal: CycleModel.luteal) : nil
                        let caption: String = tr("of {0}").replacingOccurrences(of: "{0}", with: "\(store.cycleLength)")
                            + (peri || CycleModel.hormonal ? "" : " · " + tr(phase.label).lowercased())
                        CycleRing(day: day, length: ringLength, periodLength: ringPeriod, ovulation: ovDay,
                                  lineWidth: 12, showsLuteal: true, caption: caption)
                            .frame(width: 184, height: 184)
                            .background { if HS.mode == .dark { SignaturePetals() } }
                        CycleRingLegend(showsOvulation: CycleModel.showsOvulation).padding(.top, 12)
                    } else {
                        ZStack {
                            Circle().stroke(HS.overlay(0.10), lineWidth: 6.3)
                            Circle().trim(from: 0, to: max(0.001, min(1, Double(day) / Double(max(1, store.cycleLength)))))
                                .stroke(HS.isLight ? HS.cycle : HS.peachTone, style: StrokeStyle(lineWidth: 6.3, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            VStack(spacing: 2) {
                                T("Day \(day)").font(.hs(30)).foregroundStyle(HS.text)
                                T(phase == .menstrual ? "period · of \(store.cycleLength)" : "of \(store.cycleLength)").font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                        }
                        .frame(width: 150, height: 150)
                    }
                    // Perimenopause: cycles shift, so the screen leads with the life stage, not a confident phase.
                    // On a hormonal method no phase name: "On birth control", or "Bleeding days".
                    D(peri ? tr("🌗 Perimenopause") : CycleModel.hormonal ? (phase == .menstrual ? tr("🌹 Bleeding days") : tr("💊 On birth control"))
                      : "\(phase.emoji) \(tr(phase.label)) " + tr("phase")).font(.hs(20, .bold)).foregroundStyle(HS.peach).padding(.top, 10)
                    if peri {
                        T("Day \(day) since your last period · cycles can shift now, so dates are a rough guide")
                            .font(.hs(12)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center).padding(.horizontal, 12)
                    }
                    if postpartum {
                        T("After a birth, periods can take weeks or months to come back, especially while breastfeeding. You can get pregnant before your first period returns.")
                            .font(.hs(13)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center).padding(.horizontal, 12)
                    } else if loss.pausing {
                        T("Predictions are paused while you heal. Log your period when it returns.")
                            .font(.hs(13)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center).padding(.horizontal, 12)
                    } else if CycleMode.userPaused {
                        T("Day \(day) since your last period. Predictions are paused until you log your next period.")
                            .font(.hs(13)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center).padding(.horizontal, 12)
                    } else if stale {
                        // A long gap: no made-up cycle, no due date, no "late".
                        T("Day \(day) since your last period").font(.hs(14)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center)
                        T("It's been a while. Log your last period, or pause predictions")
                            .font(.hs(13)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center).padding(.horizontal, 12).padding(.top, 4)
                        if day > CycleModel.longCycleDays {
                            T(CycleModel.longCycleNote).font(.hs(12)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center).padding(.horizontal, 12).padding(.top, 4)
                        }
                        Button { CycleMode.userPaused = true; pauseTick += 1 } label: {
                            T("Pause predictions").font(.hs(13, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                    } else if !peri {
                        // An irregular cycle's due date is a rough guess, so it isn't called "late".
                        T(pred.daysLate > 0 && store.cycleRegularity == "IRREGULAR" ? "Day \(day) since your last period. Log it when it starts"
                          : pred.daysLate == 1 ? "Period is 1 day late. Log it when it starts"
                          : pred.daysLate > 1 ? "Period is \(pred.daysLate) days late. Log it when it starts" + (pred.daysLate >= 7 ? ", or consider a pregnancy test" : "")
                          : pred.daysUntil == 0 ? "Period expected today" : pred.daysUntil == 1 ? "Period expected tomorrow" : "Next period in \(pred.daysUntil) days")
                            .font(.hs(14)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center)
                    }
                }
                if goal != "PREGNANT" {
                    Button { savedNote = nil; undoUntil = nil; store.forgetUndo(); showLog = true } label: {
                        T((postpartum || loss.pausing || CycleMode.userPaused) ? "🌹 Log when your period returns" : (!hasData || isStaleNow) ? "🌹 Log my last period"
                          : onPeriod ? "🌹 Edit period days" : "🌹 Log period")
                            .font(.hs(15, .bold)).foregroundStyle(HS.onGold)
                            .padding(.horizontal, 22).padding(.vertical, 12)
                            .background(GoldSatin(shape: RoundedRectangle(cornerRadius: 14)))
                    }
                    .buttonStyle(.plain).padding(.top, 14)
                    if let savedNote {
                        HStack(spacing: 12) {
                            D(savedNote).font(.hs(13)).foregroundStyle(HS.goldText).multilineTextAlignment(.center)
                            if undoUntil != nil && store.beforeLastSave != nil {
                                Button { store.undoLastSave(); undoUntil = nil; self.savedNote = tr("Your last change was undone.") } label: {
                                    T("Undo").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.top, 10)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 20)
        .id("cycle-today-result")

        AboutYouCard().padding(.horizontal, 20).padding(.top, 12)
        HeadacheEntryCard().padding(.horizontal, 20).padding(.top, 12)
        Spacer().frame(height: 12)
        if peri {
            PeriStageCard(starts: store.periodStarts) { lifeStage = "POSTMENOPAUSE" }.padding(.horizontal, 20).padding(.bottom, 12)
            PerimenopauseFocusCard().padding(.horizontal, 20).padding(.bottom, 12)
        }
        if postpartum {
            PostpartumCard().padding(.horizontal, 20).padding(.bottom, 12)
        }
        HealthProfileCareCard()
        if goal == "PREGNANT" {
            PregnancyWeekCard().padding(.horizontal, 20)
            CoverCard(emoji: "🤰", title: "Pregnancy tools", subtitle: "Kick counter, contraction timer and your appointments", tint: 0xF472B6) { PregnancyToolsView() }
                .padding(.horizontal, 20).padding(.top, 8)
            NewParentsEntryCard(title: "After the birth", subtitle: "Baby blues or postpartum depression? A private check-in, tips for you and your partner, and free 24/7 help")
                .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 12)
        }

        // ── Flow (during period) ──
        if hasData && r.phase == .menstrual && !CycleMode.pausesPredictions {
            SectionHeader(title: "Flow today")
            FlowSliderCard(cycleDay: r.cycleDay ?? 1, periodLength: store.periodLength).padding(.horizontal, 20)
            PeriodProductsCard(periodDay: r.cycleDay ?? 1).padding(.horizontal, 20).padding(.top, 10)
        }
        // ── Birth control ──
        if !CycleMode.pausesPredictions && goal != "CONCEIVE" { BirthControlCard().padding(.horizontal, 20).padding(.top, 12) }

        // Pregnancy and postpartum use their dedicated check-ins and safety flows above. Cycle symptom and
        // birth-control cards would be misleading in those seasons, so they are omitted completely.
        if goal != "PREGNANT" && goal != "POSTPARTUM" {
        // ── Symptoms ──
        SectionHeader(title: "How do you feel today?").padding(.top, 8)
        let selected = log.today
        T(selected.isEmpty ? "Tap everything that applies — first log of the day earns +5 pts" : "✓ \(selected.count) logged for today · saved to your history")
            .font(.hs(12)).foregroundStyle(selected.isEmpty ? HS.textMuted : HS.body).padding(.horizontal, 20)
        VStack(alignment: .leading, spacing: 0) {
            if peri {
                T("🌗 Perimenopause").font(.hs(11, .semibold)).foregroundStyle(HS.textMuted).padding(.bottom, 4)
                chipRows(Perimenopause.symptoms, selected: selected)
                let cares = selected.filter { Perimenopause.symptoms.contains($0) }.sorted().compactMap { Perimenopause.care($0) }
                    .reduce(into: [String]()) { acc, c in if !acc.contains(c) { acc.append(c) } }
                ForEach(cares, id: \.self) { care in
                    D("💡 " + tr(care)).font(.hs(12)).foregroundStyle(HS.textSecondary).padding(.top, 6)
                }
                T("Everything else").font(.hs(11, .semibold)).foregroundStyle(HS.textMuted).padding(.top, 18).padding(.bottom, 4)
            }
            chipRows(CycleLog.common, selected: selected)
            // Picked "Headache" or "Migraine": one tap to log it properly, so it joins the headache diary and its patterns.
            if selected.contains(where: { $0.contains("Headache") || $0.contains("Migraine") }) && !Headache.entries.contains(where: { $0.date == AppStore.dayKey() }) {
                HeadacheCheckInRow().padding(.top, 8)
            }
            let moreCount = CycleLog.more.reduce(0) { $0 + $1.1.count }
            Button { showMoreSymptoms.toggle() } label: {
                D(showMoreSymptoms ? tr("Fewer symptoms") + " ▴" : tr("More symptoms") + " (\(moreCount)) ▾")
                    .font(.hs(13, .semibold)).foregroundStyle(HS.readable(0x9D7FEA)).padding(.vertical, 4)
            }
            .buttonStyle(.plain).padding(.vertical, 8)
            if showMoreSymptoms {
                ForEach(CycleLog.more, id: \.0) { kind, list in
                    T(kind).font(.hs(11, .semibold)).foregroundStyle(HS.textMuted).padding(.top, 6).padding(.bottom, 4)
                    chipRows(list, selected: selected)
                }
            }
            if peri {
                Button { TabRouter.shared.open(tab: 4) } label: {
                    T("Cycle predictions are less certain while periods are changing. Once you've gone 12 months without a period, switch your life stage in Profile to get the Vitality plan.")
                        .font(.hs(11)).foregroundStyle(HS.textMuted).multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
            }
            let conditions = HealthProfile.conditions
            if conditions.contains("PCOS") {
                T("🔄 PCOS-related").font(.hs(11, .semibold)).foregroundStyle(HS.textMuted).padding(.top, 10).padding(.bottom, 4)
                chipRows(CycleLog.pcosSymptoms, selected: selected)
            }
            if conditions.contains("ENDOMETRIOSIS") {
                T("🎗️ Endometriosis-related").font(.hs(11, .semibold)).foregroundStyle(HS.textMuted).padding(.top, 10).padding(.bottom, 4)
                chipRows(CycleLog.endoSymptoms, selected: selected)
            }
            ForEach(HealthProfile.all.filter { conditions.contains($0.id) && HealthProfile.symptoms[$0.id] != nil }) { c in
                D(c.emoji + " " + tr(c.label)).font(.hs(11, .semibold)).foregroundStyle(HS.textMuted).padding(.top, 10).padding(.bottom, 4)
                chipRows(HealthProfile.symptoms[c.id] ?? [], selected: selected)
            }
            if conditions.isEmpty {
                Button { TabRouter.shared.open(tab: 4) } label: {
                    T("Living with PCOS, endometriosis, PMDD, thyroid or another condition? Personalize your tracker in Profile → Wellness Profile.")
                        .font(.hs(11)).foregroundStyle(HS.textMuted).multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain).padding(.top, 10)
            }
        }
        .padding(.horizontal, 20).padding(.top, 8)
        // Instant relief for what was just logged
        let reliefFor = selected.sorted().filter { CycleLog.relief($0) != nil }
        if !reliefFor.isEmpty {
            GlassCard(glow: HS.cycle) {
                VStack(alignment: .leading, spacing: 0) {
                    T("💗 Care for today").font(.hs(14, .bold)).foregroundStyle(HS.peach)
                    ForEach(reliefFor, id: \.self) { s in
                        D(tr(s)).font(.hs(13, .semibold)).foregroundStyle(HS.text).padding(.top, 10)
                        T(CycleLog.relief(s) ?? "").font(.hs(12)).foregroundStyle(HS.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 20).padding(.top, 10)
        }
        }
        Spacer().frame(height: 8)
    }

    // MARK: Plan

    @ViewBuilder private func plan(_ r: Rhythm) -> some View {
        let phase = r.phase ?? .follicular
        Spacer().frame(height: 16)
        if goal == "PREGNANT" || goal == "POSTPARTUM" {
            perinatalPlan
        } else {
        if let p = PhasePlan.forPhase(phase) {
            // Android: on a hormonal method (outside bleeding days) the phase isn't real, so the plan is just today's.
            SectionHeader(title: CycleModel.hormonal && phase != .menstrual ? "Your plan for today" : "Your \(phase.label) plan")
            // Sold in the Cycle plan as "Every cycle phase insight" and open to everyone until now.
            // Selling a feature the build does not enforce is the same 2.3.1 exposure as showing the wrong price,
            // and it is what blocks the yearly reprice: "forced premium subscription" is 42% of this category's
            // negative reviews, so most-expensive-and-least-gated is the worst combination to ship.
            Gated(feature: .cycleInsights) {
            GlassCard(glow: HS.cycle) {
                VStack(alignment: .leading, spacing: 12) {
                    T(p.whyFeel).font(.hs(12, .medium)).foregroundStyle(HS.textMuted)
                    HStack(spacing: 8) {
                        ForEach(Array(["🏃 Move", "🥗 Nourish", "🧠 Mind"].enumerated()), id: \.offset) { i, label in
                            Button { planTab = i } label: {
                                T(label).font(.hs(12, .semibold)).foregroundStyle(planTab == i ? HS.peach : HS.text)
                                    .frame(maxWidth: .infinity).padding(.vertical, 9)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(planTab == i ? HS.goldButton.opacity(0.25) : HS.overlay(0.04)))
                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(planTab == i ? HS.goldEdge : .clear, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    switch planTab {
                    case 0:
                        T(p.move).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                        bullets(p.moveIdeas)
                        T(stepLine).font(.hs(13, .bold)).foregroundStyle(HS.peach)
                        Button { TabRouter.shared.open(tab: 2) } label: { T("Start a walk →").font(.hs(13, .semibold)).foregroundStyle(HS.faith) }
                    case 1:
                        T(p.nourish).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                        T("Eat more").font(.hs(11, .bold)).foregroundStyle(HS.peach)
                        bullets(p.eatMore)
                        if !p.limitFoods.isEmpty {
                            T("Ease up on").font(.hs(11, .bold)).foregroundStyle(HS.textMuted)
                            bullets(p.limitFoods)
                        }
                        D("🍽️ " + tr("Try:") + " " + tr(p.mealIdea)).font(.hs(12)).foregroundStyle(HS.text)
                            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10).fill(HS.overlay(0.05)))
                    default:
                        T(p.mind).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                        T("Reflect on").font(.hs(11, .bold)).foregroundStyle(HS.peach)
                        bullets(p.journalPrompts)
                        D("💡 " + tr(p.mindsetTip)).font(.hs(12, .medium)).foregroundStyle(HS.text)
                            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10).fill(HS.overlay(0.05)))
                    }
                }
            }
            .padding(.horizontal, 20)
            }
            if r.phase == nil {
                T("Log your last period and this plan follows your cycle.").font(.hs(12)).foregroundStyle(HS.textMuted).padding(.horizontal, 20).padding(.top, 8)
            }
        }
        Spacer().frame(height: 8)
        // ── This week: a word, the ring or watch next to the rhythm, today's devotional ──
        SectionHeader(title: "This week")
        VStack(spacing: 10) {
            let moment = ComfortWords.forCycle(symptoms: log.today, phase: r.phase, cycleDay: r.cycleDay, cycleLength: store.cycleLength,
                                               perimenopause: CycleMode.perimenopause, lossPausing: loss.pausing)
            ComfortCard(word: ComfortWords.word(moment, daySeed: PhasePlan.epochDay), faith: ContentMode.isFaith)
            BodyTodayCard(phase: r.phase)
            if ContentMode.isFaith, let d = Coach.plan(store: store).devotional {
                PhaseDevotionalRow(devotional: d, label: r.phase != nil ? "Today's devotional for your \(phase.label.lowercased()) week" : "Today's devotional")
            }
        }
        .padding(.horizontal, 20)
        }
        Spacer().frame(height: 16)
    }

    /// The same target as Fitness and the step goal: the rhythm, today's check-in and Body & energy, and the rest day.
    private var stepLine: String {
        let sabbath = sabbathDay != 0 && Calendar.current.component(.weekday, from: Date()) == sabbathDay
        let adjust = BodyEnergy.todayAdjust
        if sabbath { return ContentMode.isFaith ? "Sabbath rest: no step goal today" : "Rest day: no step goal today" }
        if adjust.rest { return "Body & energy rest day: no step goal today" }
        let target = max(1, Int((Double(stepGoal) * Coach.plan(store: store).stepMultiplier * max(0.0001, adjust.multiplier)).rounded()))
        return tr("Suggested steps today: \(target.formatted())")
    }

    /// Shared two-per-row tappable symptom chip grid (Android's SymptomChipRows), used for the general list,
    /// the "More symptoms" categories, and the opt-in condition-specific extras.
    @ViewBuilder private func chipRows(_ symptoms: [String], selected: Set<String>) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<((symptoms.count + 1) / 2), id: \.self) { row in
                HStack(spacing: 10) {
                    ForEach(Array(symptoms[(row * 2)..<min(row * 2 + 2, symptoms.count)]), id: \.self) { s in
                        let on = selected.contains(s)
                        Button { log.toggle(s) } label: {
                            D((on ? "✓ " : "") + tr(s)).font(.hs(12)).foregroundStyle(on ? HS.text : HS.textSecondary)
                                .frame(maxWidth: .infinity).padding(.vertical, 11).padding(.horizontal, 10)
                                .background(RoundedRectangle(cornerRadius: 10).fill(on ? HS.goldButton.opacity(0.22) : HS.cardFill))
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? HS.goldEdge : HS.goldEdge.opacity(0.22), lineWidth: 1))
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func bullets(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(items, id: \.self) { item in
                HStack(alignment: .top, spacing: 8) {
                    D("•").font(.hs(14, .bold)).foregroundStyle(HS.peach)
                    T(item).font(.hs(13)).foregroundStyle(HS.text)
                }
            }
        }
    }

    // MARK: Insights

    @ViewBuilder private func insights(_ r: Rhythm) -> some View {
        let hasData = !store.periodStarts.isEmpty
        Spacer().frame(height: 16)
        if goal == "PREGNANT" || goal == "POSTPARTUM" {
            perinatalFocus
        } else {
        if let last = store.periodStarts.max() {
            let pred = CycleLogic.predict(lastStart: last, length: store.cycleLength, periodLength: store.periodLength)
            if !CycleMode.pausesPredictions && !CycleLogic.isStale(lastStart: last, length: store.cycleLength) {
                let ttc = CycleMode.ttc
                SectionHeader(title: "Predictions")
                // On a hormonal method: no ovulation date, no fertile window (CycleModel); the pill, patch and ring
                // show "Next bleed".
                let window = PredictionRange.forNext(starts: store.periodStarts, predictedNext: pred.nextPeriod,
                                                     isIrregular: store.cycleRegularity == "IRREGULAR",
                                                     perimenopause: Profile.lifeStage == "PERIMENOPAUSE")
                HStack(spacing: 12) {
                    predCard("drop", CycleModel.nextBleedLabel, prettyDate(pred.nextPeriod),
                             tr("Likely {0}").replacingOccurrences(of: "{0}", with: dayRange(window.earliest, window.latest)))
                    if CycleModel.showsOvulation {
                        predCard("circle.circle", "Ovulation", prettyDate(pred.ovulation),
                                 tr("Fertile {0}").replacingOccurrences(of: "{0}", with: dayRange(pred.fertileStart, pred.fertileEnd)))
                    }
                }
                .padding(.horizontal, 20)
                PredictionRangeCard(starts: store.periodStarts, cycleLength: store.cycleLength, predictedNext: pred.nextPeriod,
                                    isIrregular: store.cycleRegularity == "IRREGULAR")
                    .padding(.horizontal, 20).padding(.top, 10)
                // HolySteps never marks days as safe for avoiding pregnancy: that is a contraceptive claim. Estimate only.
                if CycleModel.showsOvulation {
                GlassCard(glow: ttc ? HS.body : HS.cycle) {
                    HStack(spacing: 12) {
                        D("🌿").font(.scaled(22))
                        VStack(alignment: .leading, spacing: 1) {
                            T("Fertile window (estimate)").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                            D("\(prettyDate(pred.fertileStart)) – \(prettyDate(pred.fertileEnd))").font(.hs(13)).foregroundStyle(HS.textSecondary)
                            if ttc { T("Your most fertile days are the 2 days before ovulation and ovulation day itself.").font(.hs(11)).foregroundStyle(HS.body) }
                            else { T("Dates alone can't tell you that any day is safe.").font(.hs(11)).foregroundStyle(HS.textMuted) }
                        }
                        Spacer(minLength: 0)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 10)
                }
                D((store.cycleRegularity == "IRREGULAR" ? tr("Your cycle varies, so treat dates as rough estimates.") + " " : "")
                  + tr("Estimates get better each time you log a period. Not a method of birth control."))
                    .font(.hs(10)).foregroundStyle(HS.textSubtle).padding(.horizontal, 24).padding(.top, 6)
                Spacer().frame(height: 8)
            }
            SectionHeader(title: "Your cycle history")
            CycleHistoryCard(onLog: openLog).padding(.horizontal, 20).padding(.bottom, 12)
            if let note = CycleModel.method.cycleNote { BirthControlCycleNote(note: note).padding(.horizontal, 20).padding(.bottom, 12) }
            insightsMoreEntry
            if moreInsights {
                if CycleModel.showsOvulation { FertilityDaysCard(predictedOvulation: pred.ovulation).padding(.horizontal, 20).padding(.bottom, 12) }
                CycleSignsCard().padding(.horizontal, 20)
                NormalCard().padding(.horizontal, 20).padding(.top, 12)
                PeriodHistoryCard().padding(.horizontal, 20).padding(.top, 12)
                Spacer().frame(height: 12)
            }
        } else {
            SectionHeader(title: "Your cycle history")
            CycleHistoryCard(onLog: openLog).padding(.horizontal, 20).padding(.bottom, 12)
            insightsMoreEntry
        }
        if moreInsights {
            CycleFactsCard().padding(.horizontal, 20)
            Spacer().frame(height: 12)
        }
        // ── Cycle calendar strip ──
        if hasData, let day = r.cycleDay {
            SectionHeader(title: "Your cycle map")
            cycleStrip(today: day)
            Spacer().frame(height: 8)
        }
        // ── First Cycle Report: a goal for the first two weeks of logging ──
        FirstCycleReportCard().padding(.horizontal, 20)
        Spacer().frame(height: 16)
        // ── Pattern insights ──
        SectionHeader(title: "Your patterns 📊")
        if account.canUse(.cycleInsights) {
            CheckInComparison(log: log, allowed: CycleLog.common + CycleLog.more.flatMap { $0.1 } + Perimenopause.symptoms)
        }
        let history = CycleLogic.symptomHistory(log.symptoms, periodStarts: store.periodStarts)
        let patternInsights = CycleLogic.buildInsights(history, conditions: HealthProfile.conditions, periodLength: store.periodLength)
        GlassCard(glow: HS.cycle) {
            VStack(alignment: .leading, spacing: 4) {
                D("\(history.count) " + tr("days logged")).font(.hs(12)).foregroundStyle(HS.textMuted)
                if patternInsights.isEmpty {
                    T("Log how you feel for a few days and HolySteps will show which symptoms show up in which part of your cycle — so you can plan ahead.")
                        .font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.top, 4)
                } else {
                    let hasPlan = account.canUse(.cycleInsights)
                    let visible = hasPlan ? patternInsights : Array(patternInsights.prefix(1))
                    ForEach(visible, id: \.self) { line in
                        HStack(alignment: .top, spacing: 8) {
                            D("•").font(.hs(14)).foregroundStyle(HS.peach)
                            D(line).font(.hs(13)).foregroundStyle(HS.text)
                        }
                        .padding(.top, 4)
                    }
                    if !hasPlan && patternInsights.count > 1 {
                        Button { insightsPaywall = true } label: {
                            D("👑 " + tr("{0} more insights with a plan →").replacingOccurrences(of: "{0}", with: "\(patternInsights.count - 1)"))
                                .font(.hs(13, .bold)).foregroundStyle(HS.peach).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 10).fill(HS.goldButton.opacity(0.18)))
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(HS.goldEdge.opacity(0.4), lineWidth: 1))
                        }
                        .buttonStyle(.plain).padding(.top, 4)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 20)
        .sheet(isPresented: $insightsPaywall) { PlansView(feature: .cycleInsights) }
        // ── Recent history ──
        let recent = history.sorted { $0.date > $1.date }.prefix(7)
        if !recent.isEmpty {
            SectionHeader(title: "Recent logs").padding(.top, 8)
            VStack(spacing: 0) {
                ForEach(Array(recent), id: \.date) { entry in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            D(AppStore.date(fromKey: entry.date).map(prettyDate) ?? entry.date).font(.hs(12, .semibold)).foregroundStyle(HS.text)
                            D(tr("Day \(entry.cycleDay)")).font(.hs(10)).foregroundStyle(HS.textMuted)
                        }
                        .frame(width: 64, alignment: .leading)
                        D(entry.symptoms.sorted().map { tr($0) }.joined(separator: "  ")).font(.hs(12)).foregroundStyle(HS.textSecondary)
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(HS.cardFill))
                    .padding(.vertical, 4)
                }
            }
            .padding(.horizontal, 20)
        }
        }
        Spacer().frame(height: 16)
    }

    /// A prediction: a small gold symbol and label, the date big, and the likely range as one short line.
    private func predCard(_ symbol: String, _ label: String, _ value: String, _ range: String) -> some View {
        CyclePredCard(symbol: symbol, label: label, value: value, range: range)
    }

    /// "Mar 3–7", or "Mar 30 – Apr 3" across months (and in Spanish, where the day comes first).
    private func dayRange(_ a: Date, _ b: Date) -> String {
        let cal = Calendar.current
        if I18n.shared.language == "en" && cal.isDate(a, equalTo: b, toGranularity: .month) {
            return prettyDate(a) + "–" + "\(cal.component(.day, from: b))"
        }
        return prettyDate(a) + " – " + prettyDate(b)
    }

    /// Opens Period days, the same way the Today card's button does.
    private func openLog() { savedNote = nil; undoUntil = nil; store.forgetUndo(); showLog = true }

    private func cycleStrip(today: Int) -> some View {
        let len = store.cycleLength
        return VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(1...max(1, len), id: \.self) { d in
                    let c = Color(hex: CyclePhase.forDay(d, periodLength: store.periodLength, cycleLength: len, luteal: CycleModel.luteal, hormonal: CycleModel.hormonal).colorHex)
                    RoundedRectangle(cornerRadius: 3).fill(d == today ? c : c.opacity(0.4))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(d == today ? HS.text : .clear, lineWidth: 1))
                        .frame(height: d == today ? 34 : 22)
                }
            }
            HStack {
                // On a hormonal method the legend shows bleeding days only.
                let legend: [CyclePhase] = CycleModel.hormonal ? [.menstrual] : [.menstrual, .follicular, .ovulation, .luteal]
                ForEach(legend, id: \.self) { p in
                    HStack(spacing: 4) {
                        Circle().fill(Color(hex: p.colorHex)).frame(width: 8, height: 8)
                        T(CycleModel.hormonal ? "Bleeding days" : p.label).font(.hs(10)).foregroundStyle(HS.textMuted)
                    }
                    if p != legend.last { Spacer() }
                }
            }
        }
        .padding(.horizontal, 20)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Day \(today) of \(len)"))
    }

    /// Android's MoreEntry "Signs, history and cycle facts": the fertility signs, period history, what's normal and
    /// cycle facts sit behind one row so Insights starts with what changes day to day.
    private var insightsMoreEntry: some View {
        Button { withAnimation { moreInsights.toggle() } } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    T(moreInsights ? "Show less" : "Signs, history and cycle facts").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    if !moreInsights {
                        T("Fertility signs, your period history, what's normal, and cycle facts").font(.hs(12)).foregroundStyle(HS.textMuted)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer()
                Image(systemName: moreInsights ? "chevron.up" : "chevron.down").font(.system(size: 14, weight: .semibold)).foregroundStyle(HS.gold)
            }
            .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 48)
            .background(RoundedRectangle(cornerRadius: 14).fill(HS.overlay(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.gold.opacity(0.25)))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityHint(tr(moreInsights ? "Show less" : "Show more"))
        .padding(.horizontal, 20).padding(.bottom, 12)
    }

    // MARK: More

    @ViewBuilder private var more: some View {
        Spacer().frame(height: 16)
        if goal == "CONCEIVE" || goal == "PREGNANT" || goal == "POSTPARTUM" {
            seasonMore
        } else {
        // ── More, in three clear groups like Android (CycleScreen.kt): your cycle, your body, and support ──
        ToolSection(title: "Your cycle", items: (showSkin ? [
            ToolItem(symbol: "face.smiling", color: Color(hex: 0xF9A8D4), title: "Skin Journal", sub: "A private photo a day, matched to your cycle",
                     destination: AnyView(Gated(feature: .cycleInsights) { SkinJournalView().environmentObject(store) })),
        ] : []) + [
            ToolItem(symbol: "brain.head.profile", color: Color(hex: 0xF472B6), title: "Headaches", sub: "See if they line up with your period", destination: AnyView(HeadachesCycleView().environmentObject(store))),
        ] + (showSeverity ? [
            ToolItem(symbol: "waveform.path.ecg", color: HS.cycle, title: "Symptom severity", sub: "Rate pain and mood daily, and compare the week before your period",
                     destination: AnyView(SeverityView().environmentObject(store))),
        ] : []) + [
            ToolItem(symbol: "heart", color: HS.cycle, title: "Mood and tests", sub: "A daily mood scale and a pregnancy-test log", destination: AnyView(CycleMoodTestsView())),
            ToolItem(symbol: "checklist", color: Color(hex: 0xF9A8D4), title: "Medicines & supplements", sub: "Reminders for pills, vitamins and supplements",
                     destination: AnyView(HealthHelperView().environmentObject(store))),
        ], visible: 8)
        Spacer().frame(height: 14)
        ToolSection(title: "Body and health", items: [
            ToolItem(symbol: "cross.case", color: HS.cycle, title: "Checkups & self-checks", sub: "Screenings and vaccines for your age",
                     destination: AnyView(CheckupsView(women: true))),
            ToolItem(symbol: "heart.fill", color: HS.cycle, title: "Blood pressure", sub: "Log, trends, reminders and warning signs", destination: AnyView(BloodPressureView())),
            ToolItem(symbol: "heart.text.square", color: HS.cycle, title: "Know your numbers", sub: "Blood pressure, weight and check-ups",
                     destination: AnyView(BodyBasicsView(part: .numbers).environmentObject(store))),
            ToolItem(symbol: "fork.knife", color: HS.body, title: "Food & water", sub: "Water, protein and real food", destination: AnyView(BodyBasicsView(part: .food).environmentObject(store))),
            ToolItem(symbol: "checklist", color: HS.faith, title: "Habits", sub: "Drinks, caffeine, screens and smoking", destination: AnyView(BodyBasicsView(part: .habits).environmentObject(store))),
        ])
        Spacer().frame(height: 14)
        ToolSection(title: "Support", items: [
            // Android lists Mental health first under Support.
            ToolItem(symbol: "brain.head.profile", color: Color(hex: 0xA78BFA), title: "Mental health", sub: "Sessions, talks and Bible stories for what you're carrying",
                     destination: AnyView(ZStack { HSBackground(); ScrollView { MentalHealthTab(men: false).padding(.bottom, 40) } })),
        ] + (showPartner ? [
            ToolItem(symbol: "heart", color: Color(hex: 0xF472B6), title: "Partner Coaching", sub: "Daily tips for your partner, no raw data",
                     destination: AnyView(PartnerCoachingView().environmentObject(store)),
                     locked: account.canUse(.partnerCoaching) ? nil : Feature.partnerCoaching.lockLabel, lockedFeature: .partnerCoaching),
        ] : []) + (showCircles ? [
            ToolItem(symbol: "person.3", color: HS.cycle, title: "Cycle Circles", sub: "A small, moderated support group", destination: AnyView(CycleCirclesView().environmentObject(store))),
        ] : []) + [
            ToolItem(symbol: "figure.mind.and.body", color: Color(hex: 0xA78BFA), title: "Mind tracks", sub: "Carrying everything, comparison, becoming a mom, saying no",
                     destination: AnyView(MindTracksView().environmentObject(store))),
        ], visible: 8)
        if hiddenToolCount > 0 {
            Button { withAnimation { showAllTools = true } } label: {
                T("\(hiddenToolCount) more tools").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(HS.overlay(0.06)))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20).padding(.top, 12)
        }
        Spacer().frame(height: 20)
        // Moving periods from another app is reached from here on the iPhone (Android has it in Profile and onboarding).
        CoverCard(emoji: "📥", title: "Bring your data", subtitle: "Move your period history from Flo, Clue or Apple Health", tint: 0xF472B6) { BringDataView().environmentObject(store) }
            .padding(.horizontal, 20).padding(.bottom, 12)
        // ── New parents, sharing with your partner, pregnancy loss: behind one entry, as on Android; privacy stays in view ──
        Button { withAnimation { moreSupport.toggle() } } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    T(moreSupport ? "Show less" : "Sharing and pregnancy loss").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    if !moreSupport {
                        T("Share useful cycle context with your partner, or pause the tracker after a loss").font(.hs(12)).foregroundStyle(HS.textMuted)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer()
                Image(systemName: moreSupport ? "chevron.up" : "chevron.down").font(.system(size: 14, weight: .semibold)).foregroundStyle(HS.gold)
            }
            .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 48)
            .background(RoundedRectangle(cornerRadius: 14).fill(HS.overlay(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.gold.opacity(0.25)))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityHint(tr(moreSupport ? "Show less" : "Show more"))
        .padding(.horizontal, 20)
        Spacer().frame(height: 16)
        if moreSupport {
            InsightBubble(text: "Your cycle is a vital sign. Tracking it helps you understand your energy, mood and health — and gives your doctor useful information.")
                .padding(.horizontal, 20)
            Spacer().frame(height: 16)
            if !CycleMode.pausesPredictions { SharePartnerCycleCard().padding(.horizontal, 20).padding(.bottom, 12) }
            if !loss.isActive {
                PregnancyLossEntry { _ in
                    // Android's endPregnancyAfterLoss: the pregnancy goal ends and the due date goes.
                    if cycleGoal == "PREGNANT" { cycleGoal = "TRACK" }
                    preg.end()
                }
                .padding(.horizontal, 20).padding(.bottom, 12)
            }
        }
        CyclePrivacyCard().padding(.horizontal, 20)
        }
    }

    /// Pregnancy and postpartum never fall through to a menstrual-phase plan.
    @ViewBuilder private var perinatalPlan: some View {
        let pregnant = goal == "PREGNANT"
        let sections: [(String, String, String)] = pregnant ? [
            ("🤰 Move", "Choose gentle movement your prenatal clinician has cleared.", "Walking, mobility and light strength can be enough. Stop and get medical advice for pain, bleeding, dizziness, fluid leakage, chest pain or trouble breathing."),
            ("🥗 Nourish", "Follow your prenatal clinician's vitamin and food-safety advice.", "Keep water and simple balanced meals within reach. Use Food & water for practical reminders, not calorie pressure."),
            ("🧠 Mind", "Notice stress, mood and sleep without judging the day.", "Ask for practical help early. Persistent anxiety, low mood or frightening thoughts deserve prompt professional support."),
        ] : [
            ("🌿 Recover", "Healing comes before a streak or workout target.", "Start with rest, breathing and short walks when comfortable. Follow your clinician's advice before returning to harder exercise."),
            ("🥗 Refill", "Regular food and water matter when sleep is broken.", "Put easy meals, water and medicines where support people can help you keep up with them."),
            ("🧠 Check in", "Your mood and sense of safety are part of recovery.", "Use the private new-parent check-in. If you might harm yourself or the baby, call emergency help now and tell someone you trust."),
        ]
        SectionHeader(title: pregnant ? "Your pregnancy plan" : "Your postpartum recovery plan")
        GlassCard(glow: HS.cycle) {
            VStack(alignment: .leading, spacing: 12) {
                T(pregnant ? "Built around pregnancy-safe movement, steady nourishment and support — not period phases."
                  : "Built around healing, protected rest and mood support — not period predictions.")
                    .font(.hs(13)).foregroundStyle(HS.textMuted)
                ForEach(Array(sections.enumerated()), id: \.offset) { _, item in
                    VStack(alignment: .leading, spacing: 3) {
                        D(item.0).font(.hs(14, .bold)).foregroundStyle(HS.text)
                        D(item.1).font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                        D(item.2).font(.hs(12)).foregroundStyle(HS.textSecondary)
                    }
                }
                if ContentMode.isFaith {
                    T("Your devotional and prayer tools stay available without changing this wellness guidance.")
                        .font(.hs(11)).foregroundStyle(HS.textSubtle)
                }
            }
        }
        .padding(.horizontal, 20)
        if pregnant {
            CoverCard(emoji: "🤰", title: "Pregnancy tools", subtitle: "Kick counter, contraction timer and appointments", tint: 0xF472B6) { PregnancyToolsView() }
                .padding(.horizontal, 20).padding(.top, 12)
        } else {
            CoverCard(emoji: "🍼", title: "Open new-parent support", subtitle: "Private mood and safety check-ins, helpers and night shifts", tint: 0x38BDF8) { PostpartumView() }
                .padding(.horizontal, 20).padding(.top, 12)
        }
        T("General wellness education only. Your obstetric, midwifery or postpartum care team should guide medical decisions.")
            .font(.hs(11)).foregroundStyle(HS.textSubtle).padding(.horizontal, 24).padding(.top, 10)
    }

    /// The third tab follows the selected season instead of showing cycle-history cards during pregnancy or postpartum.
    @ViewBuilder private var perinatalFocus: some View {
        if goal == "PREGNANT" {
            SectionHeader(title: "Your pregnancy")
            PregnancyWeekCard().padding(.horizontal, 20)
            ToolSection(title: "This season", items: [
                ToolItem(symbol: "figure.and.child.holdinghands", color: HS.cycle, title: "Pregnancy tools", sub: "Kick counter, contraction timer and appointments", destination: AnyView(PregnancyToolsView())),
                ToolItem(symbol: "fork.knife", color: HS.body, title: "Food & water", sub: "Hydration and simple meal reminders", destination: AnyView(BodyBasicsView(part: .food).environmentObject(store))),
                ToolItem(symbol: "checklist", color: Color(hex: 0xF9A8D4), title: "Medicines & supplements", sub: "Keep prenatal vitamins and medicines on schedule", destination: AnyView(HealthHelperView().environmentObject(store))),
                ToolItem(symbol: "brain.head.profile", color: Color(hex: 0xA78BFA), title: "Mental health", sub: "Support for worry, change and asking for help", destination: AnyView(ZStack { HSBackground(); ScrollView { MentalHealthTab(men: false).padding(.bottom, 40) } })),
            ]).padding(.top, 12)
            NewParentsEntryCard(title: "Prepare for after the birth", subtitle: "Set up support, night shifts and a private postpartum check-in before you need them")
                .padding(.horizontal, 20).padding(.top, 12)
        } else {
            SectionHeader(title: "Your recovery")
            PostpartumCard().padding(.horizontal, 20)
            ToolSection(title: "New-parent support", items: [
                ToolItem(symbol: "brain.head.profile", color: Color(hex: 0xA78BFA), title: "Private check-in", sub: "Mood, anxiety, safety and practical next steps", destination: AnyView(PostpartumView())),
                ToolItem(symbol: "figure.and.child.holdinghands", color: Color(hex: 0x38BDF8), title: "Baby log", sub: "Feeds, sleep, diapers and growth", destination: AnyView(Gated(feature: .babyTracker, legacyKey: "baby") { BabyView() })),
                ToolItem(symbol: "person.2", color: HS.cycle, title: "Help list", sub: "Turn offers of help into meals, chores and rest", destination: AnyView(HelpListView())),
                ToolItem(symbol: "moon.zzz", color: Color(hex: 0x818CF8), title: "Night shifts", sub: "Plan protected sleep with a partner or helper", destination: AnyView(NightShiftView())),
            ]).padding(.top, 12)
        }
    }

    /// Tool shelves for the selected goal. Period-only tools are absent in pregnancy/postpartum; baby tools are absent
    /// while trying to conceive, so changing the season changes the real experience rather than just the heading.
    @ViewBuilder private var seasonMore: some View {
        if goal == "CONCEIVE" {
            ToolSection(title: "Trying to conceive", items: [
                ToolItem(symbol: "heart", color: HS.cycle, title: "Mood and tests", sub: "Pregnancy-test and mood log", destination: AnyView(CycleMoodTestsView())),
                ToolItem(symbol: "checklist", color: Color(hex: 0xF9A8D4), title: "Medicines & supplements", sub: "Reminders for prenatal vitamins and medicines", destination: AnyView(HealthHelperView().environmentObject(store))),
                ToolItem(symbol: "cross.case", color: HS.cycle, title: "Preconception checkups", sub: "Screenings, vaccines and questions for your clinician", destination: AnyView(CheckupsView(women: true))),
                ToolItem(symbol: "fork.knife", color: HS.body, title: "Food & water", sub: "Hydration, protein and regular meals", destination: AnyView(BodyBasicsView(part: .food).environmentObject(store))),
            ])
            Spacer().frame(height: 14)
            ToolSection(title: "Body and support", items: [
                ToolItem(symbol: "brain.head.profile", color: Color(hex: 0xA78BFA), title: "Mental health", sub: "Support for waiting, worry and disappointment", destination: AnyView(ZStack { HSBackground(); ScrollView { MentalHealthTab(men: false).padding(.bottom, 40) } })),
                ToolItem(symbol: "heart", color: HS.cycle, title: "Partner Coaching", sub: "Share useful context without raw private data", destination: AnyView(PartnerCoachingView().environmentObject(store)), locked: account.canUse(.partnerCoaching) ? nil : Feature.partnerCoaching.lockLabel, lockedFeature: .partnerCoaching),
                ToolItem(symbol: "heart.fill", color: HS.cycle, title: "Blood pressure", sub: "Log readings, trends and warning signs", destination: AnyView(BloodPressureView())),
                ToolItem(symbol: "figure.mind.and.body", color: Color(hex: 0xA78BFA), title: "Mind tracks", sub: "Support for identity, waiting and boundaries", destination: AnyView(MindTracksView().environmentObject(store))),
            ])
        } else if goal == "PREGNANT" {
            ToolSection(title: "Pregnancy", items: [
                ToolItem(symbol: "figure.and.child.holdinghands", color: HS.cycle, title: "Pregnancy tools", sub: "Kick counter, contraction timer and appointments", destination: AnyView(PregnancyToolsView())),
                ToolItem(symbol: "checklist", color: Color(hex: 0xF9A8D4), title: "Medicines & supplements", sub: "Prenatal vitamin and medicine reminders", destination: AnyView(HealthHelperView().environmentObject(store))),
                ToolItem(symbol: "fork.knife", color: HS.body, title: "Food & water", sub: "Hydration and regular meal support", destination: AnyView(BodyBasicsView(part: .food).environmentObject(store))),
                ToolItem(symbol: "cross.case", color: HS.cycle, title: "Checkups", sub: "Preventive care alongside prenatal care", destination: AnyView(CheckupsView(women: true))),
            ])
            Spacer().frame(height: 14)
            ToolSection(title: "Prepare and feel supported", items: [
                ToolItem(symbol: "brain.head.profile", color: Color(hex: 0xA78BFA), title: "Mental health", sub: "Support for worry, sleep and big changes", destination: AnyView(ZStack { HSBackground(); ScrollView { MentalHealthTab(men: false).padding(.bottom, 40) } })),
                ToolItem(symbol: "person.2", color: HS.cycle, title: "New-parent support", sub: "Prepare help, nights and postpartum check-ins", destination: AnyView(PostpartumView())),
                ToolItem(symbol: "moon.zzz", color: Color(hex: 0x818CF8), title: "Plan night shifts", sub: "Agree how protected sleep will work", destination: AnyView(NightShiftView())),
                ToolItem(symbol: "figure.and.child.holdinghands", color: Color(hex: 0x38BDF8), title: "Baby log", sub: "Ready for feeds, sleep and diapers after birth", destination: AnyView(Gated(feature: .babyTracker, legacyKey: "baby") { BabyView() })),
            ])
        } else {
            ToolSection(title: "Recovery and support", items: [
                ToolItem(symbol: "brain.head.profile", color: Color(hex: 0xA78BFA), title: "Private check-in", sub: "Mood, anxiety, safety and practical next steps", destination: AnyView(PostpartumView())),
                ToolItem(symbol: "person.2", color: HS.cycle, title: "Help list", sub: "Meals, chores and protected rest", destination: AnyView(HelpListView())),
                ToolItem(symbol: "moon.zzz", color: Color(hex: 0x818CF8), title: "Night shifts", sub: "Share overnight care so both adults sleep", destination: AnyView(NightShiftView())),
                ToolItem(symbol: "figure.mind.and.body", color: HS.body, title: "Five minutes for you", sub: "Short one-handed sessions, even mid-feed", destination: AnyView(NpSessionsView())),
            ])
            Spacer().frame(height: 14)
            ToolSection(title: "Baby and body", items: [
                ToolItem(symbol: "figure.and.child.holdinghands", color: Color(hex: 0x38BDF8), title: "Baby log", sub: "Feeds, sleep, diapers and growth", destination: AnyView(Gated(feature: .babyTracker, legacyKey: "baby") { BabyView() })),
                ToolItem(symbol: "thermometer.medium", color: Color(hex: 0xF97316), title: "Temperature", sub: "Fever guidance and a private log", destination: AnyView(TemperatureView())),
                ToolItem(symbol: "fork.knife", color: HS.body, title: "Food & water", sub: "Hydration and regular meals during recovery", destination: AnyView(BodyBasicsView(part: .food).environmentObject(store))),
                ToolItem(symbol: "checklist", color: Color(hex: 0xF9A8D4), title: "Medicines & supplements", sub: "Keep recovery medicines and vitamins on schedule", destination: AnyView(HealthHelperView().environmentObject(store))),
            ])
        }
        Spacer().frame(height: 16)
        CyclePrivacyCard().padding(.horizontal, 20)
    }
}

/// Android's LogPeriodDialog: pick the day it started (up to today).
struct LogPeriodSheet: View {
    let onLog: (Date) -> Void
    @State private var date = Date()
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        HSSheet(title: "When did it start?") {
            VStack(spacing: 18) {
                DatePicker("", selection: $date, in: ...Date(), displayedComponents: .date)
                    .datePickerStyle(.graphical).labelsHidden().tint(HS.goldButton)
                GoldButton(title: "Log period start") { onLog(date); dismiss() }
            }
            .padding(20)
        }
        .presentationDetents([.large])
    }
}

/// Stepped horizontal track picker for menstrual flow: Spotting → Light → Medium → Heavy.
/// Circles grow in size and fill with the rose accent when selected; labels sit underneath.
struct FlowBandPicker: View {
    let selected: String?
    let onSelect: (String) -> Void
    private let flows = CycleLog.flows           // ["Spotting", "Light", "Medium", "Heavy", "Very heavy"]
    private let dotSizes: [CGFloat] = [13, 17, 21, 26, 30]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(flows.enumerated()), id: \.offset) { i, f in
                let on = selected == f
                Button { onSelect(f) } label: {
                    VStack(spacing: 7) {
                        ZStack {
                            Circle()
                                .fill(on ? HS.goldEdge : HS.goldEdge.opacity(0.18))
                                .frame(width: dotSizes[i], height: dotSizes[i])
                                .shadow(color: on ? HS.goldEdge.opacity(0.5) : .clear, radius: 4)
                            if on {
                                Circle()
                                    .strokeBorder(Color(hex: 0xEDC9AE), lineWidth: 1.5)
                                    .frame(width: dotSizes[i] + 4, height: dotSizes[i] + 4)
                            }
                        }
                        .frame(width: 32, height: 32)
                        T(f)
                            .font(.hs(10, on ? .semibold : .regular))
                            .foregroundStyle(on ? HS.text : HS.textMuted)
                            .multilineTextAlignment(.center)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
            }
        }
        .background(alignment: .top) {
            Rectangle()
                .fill(HS.goldEdge.opacity(0.28))
                .frame(height: 2)
                .padding(.horizontal, 28)
                .padding(.top, 15)
        }
    }
}

/// Android's MensHealthScreen: the week's rhythm (push Monday and Tuesday, build midweek, rest Friday, reset at the
/// weekend), today's energy and focus, and the phase's move and nourish plan (the whole plan comes with Wellness).
struct MensWellnessView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var checkIns = CheckInStore.shared
    @ObservedObject private var cycle = CycleLog.shared
    @ObservedObject private var account = AccountStore.shared
    @ObservedObject private var steps = StepsModel.shared
    @State private var tab = 0
    @State private var planTab = 0
    @State private var energy = 0
    @State private var focus: Set<String> = []
    @State private var paywall = false

    var body: some View { TeenGuard(screen: "MensWellnessView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        let phase = MensPhase.today()
        // Gold for every phase: the one accent (the phase's name and day tell them apart).
        let color = HS.gold
        NavigationStack {
            ZStack {
                HSBackground()
                ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if HS.mode == .dark && !TeenProfile.isTeen {
                            SignatureBanner(name:"pine") {
                                HStack(alignment:.top) {
                                    T("Men’s Wellness").font(.system(size:32,weight:.semibold,design:.serif))
                                        .foregroundStyle(.white).frame(maxWidth:220,alignment:.leading)
                                    Spacer()
                                    HeaderSearchButton()
                                }
                            }.id("top")
                        } else {
                            ScreenPhoto(name: ScreenPhoto.daily("screen_wellness_men")).id("top")
                        // The same layout as the Women tab (and Android's Men tab): photo, title, five sub tabs.
                        ZStack(alignment: .topTrailing) {
                            VStack(alignment: .leading, spacing: 0) {
                                T("Men").font(.hs(28)).foregroundStyle(HS.text)
                                ItalicAccent(text: "your rhythm & strength", size: 19)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            // Same search button as Home: opens the app-wide feature search.
                            HeaderSearchButton()
                        }
                        .padding(.top, 40).padding(.horizontal, 20).padding(.bottom, 12)
                        }
                        SubTabs(tabs: ["Today", "Plan", "Insights", "Mental Health", "More"], selected: $tab)
                        switch tab {
                        case 0:
                            if HS.mode == .dark { ReadinessCard().padding(.horizontal,20).padding(.top,12) }
                            WellnessFocus(name: store.name, stage: "MEN", low: (checkIns.today?.energy ?? 6) <= 3)
                            today(phase, color)
                        case 1: plan(phase, color)
                        case 2: insights(color)
                        case 3: MentalHealthTab(men: true)
                        default: moreTab
                        }
                        Spacer().frame(height: 100)
                    }
                }
                .ignoresSafeArea(edges: .top)
                .onChange(of: tab) { _ in withAnimation { proxy.scrollTo("top", anchor: .top) } }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $paywall) { PlansView(feature: .mensHealth) }
            .onAppear { if energy == 0, let c = checkIns.today { energy = min(5, max(1, c.energy - 1)) } }
        }
    }

    /// Everything else, one tap each (the Women tab's More). Men's Mental Health and the mood check have their own tab.
    @ViewBuilder private var moreTab: some View {
        Spacer().frame(height: 16)
        // Android's Men › More: "Track your body", then "Mind and family" (Men's Mental Health has its own tab).
        ToolSection(title: "Track your body", items: [
            ToolItem(symbol: "fork.knife", color: HS.goldEdge, title: "Food & water", sub: "Water, protein and real food, in a few taps",
                     destination: AnyView(BodyBasicsView(part: .food).environmentObject(store))),
            ToolItem(symbol: "dumbbell", color: Color(hex: 0xF59E0B), title: "Strength log", sub: "Sets, reps, weight and your bests", destination: AnyView(StrengthLogView())),
            ToolItem(symbol: "checkmark.shield", color: Color(hex: 0x34D399), title: "Checkups & self-checks", sub: "What's due for your age, vaccines, warning signs",
                     destination: AnyView(CheckupsView(women: false))),
            ToolItem(symbol: "heart.fill", color: HS.cycle, title: "Blood pressure", sub: "Log, trends, reminders and warning signs", destination: AnyView(BloodPressureView())),
            ToolItem(symbol: "waveform.path.ecg", color: Color(hex: 0xE57A9E), title: "Know your numbers", sub: "Blood pressure, cholesterol, weight and check-ups",
                     destination: AnyView(BodyBasicsView(part: .numbers).environmentObject(store))),
            ToolItem(symbol: "checklist", color: HS.faith, title: "Habits", sub: "Drinks, caffeine, screens and smoking", destination: AnyView(BodyBasicsView(part: .habits).environmentObject(store))),
        ])
        Spacer().frame(height: 14)
        ToolSection(title: "Mind and family", items: [
            ToolItem(symbol: "heart", color: Color(hex: 0xF472B6), title: "Support your partner's cycle", sub: "Your partner's phase and how to support them this week",
                     destination: AnyView(SupportHerCycleView())),
            ToolItem(symbol: "brain.head.profile", color: Color(hex: 0xA78BFA), title: "Mind tracks", sub: "Work pressure, anger, becoming a dad, purpose",
                     destination: AnyView(MindTracksView().environmentObject(store))),
            ToolItem(symbol: "chart.xyaxis.line", color: Color(hex: 0x38BDF8), title: "About you", sub: "What all of it says about you",
                     destination: AnyView(AboutYouView().environmentObject(store))),
        ])
                        CoverCard(emoji: "💊", title: "Medicines & supplements", subtitle: "Private reminders for pills and vitamins", tint: 0x8B5CF6) { HealthHelperView().environmentObject(store) }
                            .padding(.horizontal, 20).padding(.top, 16)

                        // ── HEALTH SCREENINGS ──────────────────────────────
                        MensTabSectionHeader(emoji: "🩺", title: "Health Screenings", subtitle: "Most men skip these. Your age-based checklist.")
                            .padding(.top, 24)
                        CoverCard(emoji: "🏴", title: "Know your body: testicles", subtitle: "Optional awareness, not a screening test. Know what's normal for you.", tint: 0x10B981) { MensScreeningDetailView(item: "testicular") }
                            .padding(.horizontal, 20).padding(.top, 8)
                        CoverCard(emoji: "🔬", title: "PSA + Prostate", subtitle: "Start at 40 (Black men) or 50. Log your last test and when to recheck.", tint: 0x10B981) { MensScreeningDetailView(item: "psa") }
                            .padding(.horizontal, 20).padding(.top, 8)
                        CoverCard(emoji: "🩻", title: "Colorectal screening", subtitle: "Colonoscopy at 45. Earlier if family history. Catches cancer before symptoms.", tint: 0x10B981) { MensScreeningDetailView(item: "colorectal") }
                            .padding(.horizontal, 20).padding(.top, 8)
                        CoverCard(emoji: "☀️", title: "Skin mole check", subtitle: "Annual. ABCDE: Asymmetry, Border, Color, Diameter, Evolving.", tint: 0xF59E0B) { MensScreeningDetailView(item: "skin") }
                            .padding(.horizontal, 20).padding(.top, 8)
                        CoverCard(emoji: "🩸", title: "BP · Cholesterol · A1c", subtitle: "Log your numbers and when to recheck. Heart disease is the #1 killer of men.", tint: 0xF43F5E) { MensVitalsLogView() }
                            .padding(.horizontal, 20).padding(.top, 8)
                        CoverCard(emoji: "⚡", title: "Testosterone awareness", subtitle: "Symptoms of low T and when to test. Best tested in the morning.", tint: 0xF59E0B) { MensScreeningDetailView(item: "testosterone") }
                            .padding(.horizontal, 20).padding(.top, 8)

                        // ── MENTAL HEALTH ──────────────────────────────────
                        // ── RELATIONSHIPS & IDENTITY ───────────────────────
                        MensTabSectionHeader(emoji: "🤝", title: "Relationships & Identity", subtitle: "Who you are when no one is watching.")
                            .padding(.top, 24)
                        CoverCard(emoji: "💍", title: "Partners check-in", subtitle: "Weekly prompt across 5 areas: connection, conflict, intimacy, teamwork, fun.", tint: 0xF472B6) { MensMarriageCheckInView() }
                            .padding(.horizontal, 20).padding(.top, 8)
                        CoverCard(emoji: "👨‍👦", title: "Fatherhood coaching", subtitle: "What your kid needs from you at their exact age and stage.", tint: 0xF59E0B) { MensFatherhoodView() }
                            .padding(.horizontal, 20).padding(.top, 8)
                        CoverCard(emoji: "🤜", title: "Brotherhood", subtitle: "Men's friendships drop after 30. Build your 2–3 close connections.", tint: 0x10B981) { MensBrotherhoodView() }
                            .padding(.horizontal, 20).padding(.top, 8)
                        CoverCard(emoji: "🧭", title: "Purpose & calling", subtitle: "Identity audit for career transitions, job loss, or a season of waiting.", tint: 0x8B5CF6) { MensPurposeView() }
                            .padding(.horizontal, 20).padding(.top, 8)

                        // ── PHYSICAL SPECIFICS ─────────────────────────────
                        MensTabSectionHeader(emoji: "💪", title: "Physical Health", subtitle: "Things apps never tell men about their own bodies.")
                            .padding(.top, 24)
                        CoverCard(emoji: "🌡️", title: "Fertility health", subtitle: "Sperm quality and the lifestyle factors you can actually control.", tint: 0x10B981) { MensFertilityView() }
                            .padding(.horizontal, 20).padding(.top, 8)
                        CoverCard(emoji: "😴", title: "Sleep apnea risk", subtitle: "Men are 2–3x more likely. Log snoring, gasping, fatigue. Know your risk.", tint: 0x8B5CF6) { MensSleepApneaView() }
                            .padding(.horizontal, 20).padding(.top, 8)
                        CoverCard(emoji: "🦴", title: "Back pain & posture", subtitle: "#1 reason men miss work. Daily posture check and stretch reminders.", tint: 0xF59E0B) { MensBackPainView() }
                            .padding(.horizontal, 20).padding(.top, 8)
                        CoverCard(emoji: "👂", title: "Hearing protection", subtitle: "Men lose hearing earlier from noise. Reminders and check schedule.", tint: 0xF59E0B) { MensScreeningDetailView(item: "hearing") }
                            .padding(.horizontal, 20).padding(.top, 8)
                        CoverCard(emoji: "❤️", title: "ED and heart health", subtitle: "A new or persistent change is worth a health conversation.", tint: 0xF43F5E) { MensEDHeartView() }
                            .padding(.horizontal, 20).padding(.top, 8)

                        // ── FAITH-SPECIFIC ─────────────────────────────────
                        if account.runningPlans.contains(.faith) {
                            MensTabSectionHeader(emoji: "✝️", title: "Faith & Integrity", subtitle: "Built for men of faith. No other app touches this.")
                                .padding(.top, 24)
                            CoverCard(emoji: "🤝", title: "Accountability partner", subtitle: "Weekly spiritual check-in with another man. Iron sharpens iron.", tint: 0x10B981) { MensAccountabilityView() }
                                .padding(.horizontal, 20).padding(.top, 8)
                            CoverCard(emoji: "⏳", title: "Fasting tracker", subtitle: "Track fast type, purpose, and duration. Tied to your weekly rhythm.", tint: 0x8B5CF6) { MensFastingView() }
                                .padding(.horizontal, 20).padding(.top, 8)
                            CoverCard(emoji: "🔐", title: "Sexual integrity journal", subtitle: "Private and encrypted. Struggles, victories, prayer, progress.", tint: 0xA78BFA) { MensIntegrityJournalView() }
                                .padding(.horizontal, 20).padding(.top, 8)
                            CoverCard(emoji: "📖", title: "Biblical identity", subtitle: "Who am I in Christ — especially in hard seasons. Daily prompt.", tint: 0xF59E0B) { MensBiblicalIdentityView() }
                                .padding(.horizontal, 20).padding(.top, 8)
                        }
        MensTabSectionHeader(emoji: "💞", title: "Partner & family", subtitle: "Love her well, and know what to watch for")
            .padding(.top, 24)
        CoverCard(emoji: "💌", title: "Partner coaching", subtitle: "Enter her code to get her daily tip on how to support her", tint: 0xF472B6) { PartnerCoachingView().environmentObject(store) }
            .padding(.horizontal, 20).padding(.top, 8)
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return h < 12 ? "Good morning" : h < 17 ? "Good afternoon" : "Good evening"
    }

    /// Android's MEN_CHECKIN_SYMPTOMS.
    static let symptoms = ["😴 Tired", "🤕 Headache", "🔙 Back pain", "💪 Sore muscles", "😰 Stressed",
                           "😤 Irritable", "🌙 Poor sleep", "🤒 Run down", "✨ Energetic", "😊 Happy"]

    /// Practical, non-diagnostic care for what was logged (Android's mensSymptomCare); warning signs say when to get help.
    static func care(_ s: String) -> String? {
        if s.contains("Tired") { return "An earlier bedtime, a short walk in daylight and water through the day help most. Tiredness that lasts for weeks is worth a check-up." }
        if s.contains("Headache") { return "Drink water, rest your eyes from screens and try a cool cloth on your forehead. A sudden, severe headache, or one with weakness or confusion, means call your local emergency number." }
        if s.contains("Back pain") { return "Keep moving gently: a short walk and easy stretches usually help more than bed rest. See a doctor for numbness, leg weakness or pain after a fall." }
        if s.contains("Sore muscles") { return "Light movement, a warm shower and protein with your next meal help recovery. Keep today's training easy." }
        if s.contains("Stressed") { return "Breathe in for 4 and out for 6, for two minutes. A 10-minute walk lowers stress for hours afterward." }
        if s.contains("Irritable") { return "Give yourself extra margin today. Food, water and a short walk often take the edge off. Ask what's underneath it." }
        if s.contains("Poor sleep") { return "Keep the same wake time tomorrow, get daylight early, have caffeine before noon only and put the phone away 30 minutes before bed." }
        if s.contains("Run down") { return "Rest, fluids and simple food. If you have a fever over 100.4°F or it lasts more than a few days, check in with your doctor." }
        return nil
    }

    @ViewBuilder private func today(_ phase: MensPhase, _ color: Color) -> some View {
        let date = Date()
        Spacer().frame(height: 12)
        GlassCard(glow: color, warm: true) {
            VStack(spacing: 0) {
                D(date.formatted(.dateTime.weekday(.wide).locale(I18n.shared.locale)))
                    .font(.hs(28, .semibold)).foregroundStyle(HS.text)
                D(date.formatted(.dateTime.month(.wide).day().locale(I18n.shared.locale)))
                    .font(.hs(15)).foregroundStyle(HS.textMuted).padding(.top, 3)
                D("\(phase.emoji) " + tr(phase.label)).font(.hs(20, .bold)).foregroundStyle(HS.peach).padding(.top, 10)
                T("Today's energy mode").font(.hs(12)).foregroundStyle(HS.textMuted)
                T(phase.tip).font(.hs(14)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center).padding(.top, 8)
                HStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { i in
                        let d = Calendar.current.date(byAdding: .day, value: i, to: startOfWeek) ?? Date()
                        let on = Calendar.current.isDateInToday(d)
                        let c = HS.goldButton
                        VStack(spacing: 4) {
                            D(String(d.formatted(.dateTime.weekday(.narrow).locale(I18n.shared.locale)))).font(.hs(10, on ? .bold : .regular)).foregroundStyle(on ? HS.text : HS.textMuted)
                            Capsule().fill(on ? c : c.opacity(0.3)).frame(height: 6)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 14)
                T("Energy today").font(.hs(14, .semibold)).foregroundStyle(HS.text).padding(.top, 16)
                HStack(spacing: 8) {
                    ForEach(Array([("🪫", "Low"), ("😐", "OK"), ("💪", "Good"), ("⚡", "Peak"), ("🔥", "On Fire")].enumerated()), id: \.offset) { i, e in
                        let sel = energy == i + 1
                        Button { energy = i + 1 } label: {
                            VStack(spacing: 2) { D(e.0).font(.scaled(18)); T(e.1).font(.hs(10, .medium)).foregroundStyle(sel ? HS.text : HS.textMuted) }
                                .frame(maxWidth: .infinity).padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 12).fill(sel ? HS.goldButton.opacity(0.22) : HS.cardFill))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.goldEdge.opacity(sel ? 1 : 0.22), lineWidth: 1))
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(sel ? .isSelected : [])
                    }
                }
                .padding(.top, 8)
                Button { save() } label: {
                    T(checkIns.today != nil ? "✓ Checked in today · Update" : energy == 0 ? "Pick your energy to check in" : "⚡ Save today's check-in · +5 pts")
                        .font(.hs(15, .bold)).foregroundStyle(HS.onGold)
                        .padding(.horizontal, 22).padding(.vertical, 12)
                        .background(GoldSatin(shape: RoundedRectangle(cornerRadius: 14)))
                }
                .disabled(energy == 0).padding(.top, 14)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 20)
        AboutYouCard().padding(.horizontal, 20).padding(.top, 12)
        HeadacheEntryCard().padding(.horizontal, 20).padding(.top, 12)

        SectionHeader(title: "How do you feel today?").padding(.top, 8)
        let selected = cycle.today
        T(selected.isEmpty ? "Tap everything that applies — first log of the day earns +5 pts" : "✓ \(selected.count) logged for today · saved to your history")
            .font(.hs(12)).foregroundStyle(selected.isEmpty ? HS.textMuted : HS.body).padding(.horizontal, 20)
        VStack(spacing: 0) {
            ForEach(0..<(Self.symptoms.count / 2), id: \.self) { row in
                HStack(spacing: 10) {
                    ForEach(Self.symptoms[(row * 2)...(row * 2 + 1)], id: \.self) { s in
                        let on = selected.contains(s)
                        Button { cycle.toggle(s) } label: {
                            D((on ? "✓ " : "") + tr(s)).font(.hs(12)).foregroundStyle(on ? HS.text : HS.textSecondary)
                                .frame(maxWidth: .infinity).padding(.vertical, 11).padding(.horizontal, 10)
                                .background(RoundedRectangle(cornerRadius: 10).fill(on ? HS.goldButton.opacity(0.22) : HS.cardFill))
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? HS.goldEdge : HS.goldEdge.opacity(0.22), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(.horizontal, 20).padding(.top, 8)
        // Picked "Headache": one tap to log it properly, so it joins the headache diary and its patterns.
        if selected.contains(where: { $0.contains("Headache") }) && !Headache.entries.contains(where: { $0.date == AppStore.dayKey() }) {
            HeadacheCheckInRow().padding(.horizontal, 20).padding(.top, 8)
        }
        let tips = Self.symptoms.filter { selected.contains($0) }.compactMap { s in Self.care(s).map { (s, $0) } }
        if !tips.isEmpty {
            GlassCard(glow: color) {
                VStack(alignment: .leading, spacing: 8) {
                    T("💪 Care for today").font(.hs(14, .bold)).foregroundStyle(HS.peach)
                    ForEach(tips, id: \.0) { s, tip in
                        D(tr(s)).font(.hs(13, .semibold)).foregroundStyle(HS.text)
                        T(tip).font(.hs(12)).foregroundStyle(HS.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 20).padding(.top, 12)
        }

        SectionHeader(title: "Today's focus").padding(.top, 8)
        VStack(spacing: 8) {
            ForEach(Self.focusOptions(phase), id: \.self) { item in
                let sel = focus.contains(item)
                Button { if sel { focus.remove(item) } else { focus.insert(item) } } label: {
                    HStack(spacing: 12) {
                        Image(systemName: sel ? "checkmark.circle.fill" : "circle").foregroundStyle(sel ? HS.gold : HS.textMuted)
                        T(item).font(.hs(14)).foregroundStyle(sel ? HS.text : HS.textSecondary)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(sel ? HS.goldButton.opacity(0.18) : HS.cardFill))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.goldEdge.opacity(sel ? 1 : 0.22), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
    }

    @ViewBuilder private func plan(_ phase: MensPhase, _ color: Color) -> some View {
        let pools = Coach.mens[phase.rawValue]
        let seed = PhasePlan.epochDay
        let full = account.canUse(.mensHealth)
        let ideas = planTab == 0 ? PhasePlan.rotation(pools?.move ?? [], 4, seed) : PhasePlan.rotation(pools?.nourish ?? [], 3, seed)
        Spacer().frame(height: 8)
        SectionHeader(title: tr("Your \(phase.label) plan"))
        GlassCard(glow: color) {
            VStack(alignment: .leading, spacing: 12) {
                T(phase.tip).font(.hs(12, .medium)).foregroundStyle(HS.textMuted)
                HStack(spacing: 8) {
                    ForEach(Array(["🏃 Move", "🥗 Nourish", "🧠 Mind"].enumerated()), id: \.offset) { i, l in
                        Button { planTab = i } label: {
                            T(l).font(.hs(12, .semibold)).foregroundStyle(planTab == i ? HS.peach : HS.text).frame(maxWidth: .infinity).padding(.vertical, 9)
                                .background(RoundedRectangle(cornerRadius: 10).fill(planTab == i ? HS.goldButton.opacity(0.25) : HS.overlay(0.04)))
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(planTab == i ? HS.goldEdge : .clear, lineWidth: 1))
                        }.buttonStyle(.plain)
                    }
                }
                if planTab < 2 {
                    ForEach(full ? ideas : Array(ideas.prefix(1)), id: \.self) { idea in
                        HStack(alignment: .top, spacing: 8) { D("•").font(.hs(14, .bold)).foregroundStyle(color); T(idea).font(.hs(13)).foregroundStyle(HS.text) }
                    }
                } else if full, let tip = PhasePlan.rotation(pools?.mindset ?? [], 1, seed).first {
                    D("💡 " + tr(tip)).font(.hs(13, .medium)).foregroundStyle(HS.text)
                }
                if !full {
                    Button { paywall = true } label: {
                        T("👑 See your whole plan: every move, meal and mindset idea, each day. Comes with Wellness.").font(.hs(12, .semibold)).foregroundStyle(HS.text)
                            .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 10).fill(HS.goldButton.opacity(0.18)))
                    }.buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 20)
        NewParentsEntryCard(title: "New dad, or a baby on the way?", subtitle: "Postpartum depression in moms and dads, how to care for her, and for yourself")
            .padding(.horizontal, 20).padding(.top, 16)
    }

    /// This week (the Women tab's Insights): what HolySteps has learned, energy and the numbers.
    @ViewBuilder private func insights(_ color: Color) -> some View {
        Spacer().frame(height: 8)
        SectionHeader(title: "This week")
        if account.canUse(.mensHealth) {
            CheckInComparison(log: cycle, allowed: Self.symptoms)
        }
        // Android's Men › Insights: a word for today, the body today, readiness, the quick log, then the numbers.
        VStack(spacing: 10) {
            ComfortCard(word: ComfortWords.word(ComfortWords.forMen(MensPhase.today()), daySeed: ComfortWords.epochDay))
            BodyTodayCard(phase: nil)
        }
        .padding(.horizontal, 20)
        ReadinessCard().padding(.horizontal, 20).padding(.top, 12)
        QuickLogCard().padding(.horizontal, 20).padding(.top, 12)
        VStack(spacing: 12) {
            CoverCard(emoji: "📅", title: "Your week", subtitle: "Steps, sleep, check-ins and workouts at a glance", tint: 0x38BDF8) { WeeklyRecapView().environmentObject(store) }
            CoverCard(emoji: "📈", title: "Life & wellness trends", subtitle: "Mood, energy, sleep and steps over time", tint: 0x8B5CF6) { TrendsView().environmentObject(store) }
            BodyEnergyEntryCard()
        }
        .padding(.horizontal, 20).padding(.top, 12)
        SectionHeader(title: "Your numbers").padding(.top, 8)
        if steps.today == 0 && walkStreak == 0 && Points.total == 0 {
            // No wall of zeros on a first open: the next step instead.
            InsightBubble(text: "Your first walk starts here")
        } else {
            HStack(spacing: 12) {
                stat("👟", "Steps", steps.today.formatted(), color)
                stat("⚡", "Walk streak", "\(walkStreak)d", color)
                stat("🏆", "Points", Points.total.formatted(), color)
            }
            .padding(.horizontal, 20)
        }
        if steps.available && steps.asked {
            AppleHealthBadge(text: "Steps from Apple Health").frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 6)
        }
    }

    /// Days in a row at the step goal (today counts once it's reached).
    private var walkStreak: Int {
        let goal = max(1, UserDefaults.hs.object(forKey: "stepGoal") as? Int ?? 8000)
        var n = 0
        for offset in 0..<7 {
            guard let d = Calendar.current.date(byAdding: .day, value: -offset, to: Date()) else { break }
            let s = offset == 0 ? steps.today : (steps.stepsByDay[AppStore.dayKey(d)] ?? 0)
            if s >= goal { n += 1 } else if offset > 0 { break }
        }
        return n
    }

    private func stat(_ emoji: String, _ label: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            D(emoji).font(.scaled(20))
            D(value).font(.hs(18, .bold)).foregroundStyle(color)
            T(label).font(.hs(11)).foregroundStyle(HS.textMuted)
        }
        .frame(maxWidth: .infinity).padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(HS.overlay(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.overlay(0.07), lineWidth: 1))
    }

    private func save() {
        var c = checkIns.today ?? CheckIn(date: AppStore.dayKey(), mood: 3, energy: 3, clarity: 3, peace: 3, sleep: "")
        c.energy = min(5, energy + 1)
        checkIns.save(c)
    }

    static func focusOptions(_ p: MensPhase) -> [String] {
        switch p {
        case .peak: ["Hit my step goal — no excuses", "One hard conversation I've been avoiding", "Deep work block — 90 minutes, no distractions", "Train with intensity today"]
        case .build: ["Consistent, steady pace on all tasks", "Invest in a relationship that matters", "Build a habit — repeat yesterday's discipline", "Morning routine + evening wind-down"]
        case .rest: ["Active recovery — walk, stretch, breathe", "Listen more than I speak today", "Journal — what this week taught me", "Be fully present with family or friends"]
        case .reset: ["Full rest — no striving today", "Reflect on the week: wins and lessons", "Recharge — music, time outdoors, gratitude", "Plan next week with priorities first"]
        }
    }

    private var startOfWeek: Date {
        let cal = Calendar(identifier: .gregorian)
        let today = cal.startOfDay(for: Date())
        let wd = cal.component(.weekday, from: today)   // Sunday 1 … Saturday 7; the week starts Monday
        return cal.date(byAdding: .day, value: -((wd + 5) % 7), to: today) ?? today
    }
}


/// A small challenge for new trackers: log how you feel for 14 days and your first cycle report is ready. The 30-day
/// summary to share with a doctor is free for everyone; every phase insight and the 90-day report come with the Cycle plan.
private struct FirstCycleReportCard: View {
    static let days = 14
    @EnvironmentObject var store: AppStore
    @ObservedObject private var log = CycleLog.shared
    @ObservedObject private var account = AccountStore.shared
    @State private var paywall = false

    private var logged: Int { log.symptoms.filter { !$0.value.isEmpty }.count }

    /// Plain text, built on this phone, shared only with the app the person picks.
    private var summary: String {
        var out = ["My cycle summary (last 30 days), from HolySteps"]
        let df = DateFormatter(); df.dateStyle = .medium
        if let last = store.periodStarts.max() { out.append("Last period start: " + df.string(from: last)) }
        let lens = CycleLogic.cycleLengths(store.periodStarts)
        if !lens.isEmpty { out.append("Average cycle length: \(lens.reduce(0, +) / lens.count) days (\(lens.count) cycles)") }
        let cutoff = AppStore.dayKey(Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date())
        var counts: [String: Int] = [:]
        var days = 0
        for (k, v) in log.symptoms where k >= cutoff && !v.isEmpty { days += 1; for s in v { counts[s, default: 0] += 1 } }
        out.append("Days logged: \(days)")
        let top = counts.sorted { $0.value > $1.value }.prefix(6).map { "\($0.key) (\($0.value) days)" }
        if !top.isEmpty { out.append("Most logged: " + top.joined(separator: ", ")) }
        out.append("Made with HolySteps. This is not a diagnosis.")
        return out.joined(separator: "\n")
    }

    var body: some View {
        let ready = logged >= Self.days
        let hasPlan = account.canUse(.cycleInsights)
        GlassCard(glow: Color(hex: 0xE57A9E)) {
            VStack(alignment: .leading, spacing: 8) {
                T("🌸 YOUR FIRST CYCLE REPORT").font(.hs(12, .bold)).foregroundStyle(HS.gold)
                if !ready {
                    D(tr("Log how you feel for \(Self.days) days")).font(.hs(17, .bold)).foregroundStyle(HS.text)
                    D(tr("\(logged) of \(Self.days) days logged. When you get there, you can share a summary with your doctor and see which patterns show up in your cycle."))
                        .font(.hs(13)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    HSProgressBar(progress: Double(logged) / Double(Self.days))
                } else {
                    T("Your first report is ready").font(.hs(17, .bold)).foregroundStyle(HS.text)
                    D(tr("You logged \(logged) days. Share a summary with your doctor, made on your phone, shared only with the app you pick.") + (hasPlan ? "" : " " + tr("The Cycle plan adds every phase insight and a 90-day report.")))
                        .font(.hs(13)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    ShareLink(item: summary) {
                        T("Share my cycle summary").font(.hs(16, .semibold)).foregroundStyle(HS.onGold)
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(GoldSatin(shape: Capsule()))
                    }
                    if !hasPlan {
                        Button { paywall = true } label: {
                            T("See every pattern with the Cycle plan").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                                .frame(maxWidth: .infinity).padding(.vertical, 8)
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $paywall) { PlansView(feature: .cycleInsights) }
    }
}

// MARK: - Cycle privacy detail sheet

struct CyclePrivacySheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        HSSheet(title: "Your data, your phone") {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    let where_ = Backup.cyclePrivacyLine(backupOn: Backup.code != nil, escrow: Backup.cycleLeftOut)
                    privRow(icon: "lock.fill", title: where_.0, body: where_.1)
                    privRow(icon: "hand.raised.fill", title: "Never sold, never used for ads",
                            body: "Your cycle data is not monetized. It never reaches advertisers, data brokers, or analytics platforms.")
                    privRow(icon: "person.2.slash", title: "Shared only when you choose",
                            body: "Partner Coaching sends only a phase-level tip to your partner — never raw dates or symptoms. Cycle Circles share nothing automatically.")
                    privRow(icon: "heart.fill", title: "Loss records are always private",
                            body: "Pregnancy loss data is fully isolated. It is never sent to your partner, circle, or any AI feature — including the HolySteps coach.")
                    privRow(icon: "brain", title: "AI never sees health data",
                            body: "The HolySteps coach does not receive your period dates, symptoms, or loss history unless you explicitly paste them into chat.")
                    T("HolySteps is not a medical device. Talk to a doctor about heavy bleeding, severe pain, or missed periods.")
                        .font(.hs(11))
                        .foregroundStyle(HS.textSubtle)
                }
                .padding(20)
            }
        }
        .presentationDetents([.large])
    }

    private func privRow(icon: String, title: String, body: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.scaled(16))
                .foregroundStyle(HS.faith)
                .frame(width: 24)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                Text(body).font(.hs(12)).foregroundStyle(HS.textMuted)
            }
        }
    }
}

/// Android's CycleModeChips: a one-tap mode switch at the top of the Cycle tab. Reads and writes the same
/// lifeStage/cycleGoal settings as Profile › Your season (via Profile.setSeason), so both always agree.
/// Pregnant and Postpartum pause predictions, so those ask first.
struct CycleModeChips: View {
    @SealedStorage("lifeStage") private var lifeStage = "CYCLING"
    @SealedStorage("cycleGoal") private var cycleGoal = "WELLNESS"
    @State private var confirm: String?

    static func label(_ id: String) -> String {
        switch id {
        case "PERIODS": return "Period"
        case "CONCEIVE": return "Trying to conceive"
        case "PREGNANT": return "Pregnant"
        case "POSTPARTUM": return "Postpartum"
        case "PERIMENOPAUSE": return "Perimenopause"
        default: return "Menopause"
        }
    }
    static func confirms(_ id: String) -> Bool { id == "PREGNANT" || id == "POSTPARTUM" }

    /// Profile.season's mapping, read from the observed settings so the chips follow Profile changes too.
    private var current: String {
        switch lifeStage {
        case "POSTMENOPAUSE": return "MENOPAUSE"
        case "PERIMENOPAUSE": return "PERIMENOPAUSE"
        default:
            switch cycleGoal { case "CONCEIVE", "PREGNANT", "POSTPARTUM": return cycleGoal; default: return "PERIODS" }
        }
    }

    /// Android's seasonsOffered: perimenopause is rare under 35, so it stays back unless already chosen or her
    /// age isn't known (the only birth year iOS keeps is Checkups').
    private var showsPeri: Bool {
        let y = UserDefaults.hs.integer(forKey: "checkupBirthYear")
        return current == "PERIMENOPAUSE" || y < 1900 || Calendar.current.component(.year, from: Date()) - y >= 35
    }

    private func pick(_ id: String) {
        Profile.setSeason(id)
        // Perimenopause carries no goal of its own: clear any pregnancy/postpartum goal so predictions resume.
        if id == "PERIMENOPAUSE" { UserDefaults.hs.set("SYMPTOMS", forKey: "cycleGoal") }
    }

    var body: some View {
        if lifeStage != "POSTMENOPAUSE" {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Profile.seasons.filter { $0.id != "MENOPAUSE" && ($0.id != "PERIMENOPAUSE" || showsPeri) }, id: \.id) { s in
                        let on = s.id == current
                        Button {
                            guard !on else { return }
                            if Self.confirms(s.id) { confirm = s.id } else { pick(s.id) }
                        } label: {
                            T("\(s.emoji) \(Self.label(s.id))")
                                .font(.hs(13, .semibold)).lineLimit(1)
                                .foregroundStyle(on ? HS.peach : HS.textSecondary)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 48)
                                .background(Capsule().fill(on ? HS.goldButton.opacity(0.24) : HS.card))
                                .overlay(Capsule().stroke(on ? HS.gold : HS.gold.opacity(0.22), lineWidth: 1))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(tr("\(Self.label(s.id)) mode")))
                        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 8)
            .alert(confirm == "PREGNANT" ? tr("Switch to pregnancy mode?") : tr("Switch to postpartum mode?"),
                   isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })) {
                Button(tr("Switch")) { if let c = confirm { pick(c) }; confirm = nil }
                Button(tr("Cancel"), role: .cancel) { confirm = nil }
            } message: {
                Text(confirm == "PREGNANT"
                     ? tr("Period and fertile-window predictions will pause, and this tab will show your week-by-week pregnancy guide instead. Your logs are kept, and you can switch back anytime.")
                     : tr("Period predictions will pause until your period returns, and this tab will focus on recovery after birth. Your logs are kept, and you can switch back anytime."))
            }
        }
    }
}

private struct CheckInComparison: View {
    @ObservedObject var log: CycleLog
    let allowed: [String]
    private var rows: [String] {
        let today = AppStore.dayKey()
        let tags = Set(allowed)
        func window(_ offsets: Range<Int>) -> [Set<String>] {
            offsets.compactMap { offset in
                let entries = tags.intersection(log.symptoms[BodyEnergy.plus(today, -offset)] ?? [])
                return entries.isEmpty ? nil : entries
            }
        }
        let recent = window(0..<14), prior = window(14..<28)
        guard recent.count >= 3 && prior.count >= 3 else { return [] }
        func times(_ tag: String) -> Int { recent.filter { $0.contains(tag) }.count }
        let top = allowed.filter { times($0) >= 2 }.sorted { times($0) > times($1) }
        return top.prefix(3).map { tag in
            let before = prior.filter { $0.contains(tag) }.count
            return tr(tag) + " · \(times(tag))/\(recent.count) vs \(before)/\(prior.count)"
        }
    }
    var body: some View {
        let lines = rows
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                T("Days logged · latest 14 vs previous 14").font(.hs(14,.semibold))
                ForEach(lines.indices, id: \.self) { n in D(lines[n]).font(.hs(13)) }
                T("Only days with check-ins are counted.").font(.hs(12))
            }.padding(.horizontal,20).foregroundStyle(HS.textSecondary)
        }
    }
}
