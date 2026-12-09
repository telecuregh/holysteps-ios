import SwiftUI
import HealthKit

// The Cycle tab's cards from Android's CycleScreen.kt, TogetherCards.kt, AboutYouScreen.kt and HeadacheScreens.kt that
// the iPhone didn't have yet: fertility day by day, today's signs (temperature, mucus, sex) with the temperature line,
// "Is this normal?", the logged periods, the perimenopause and postpartum cards, the health-profile notes, the flow
// slider, the privacy card, the pregnancy ring, and the "This week" cards on the Plan tab.

private func pretty(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day().locale(I18n.shared.locale)) }

/// Android's CycleGoal.pausesPredictions: pregnant, postpartum, or the pregnancy-loss pause.
enum CycleMode {
    static var goal: String { UserDefaults.standard.string(forKey: "cycleGoal") ?? "WELLNESS" }
    static var pausesPredictions: Bool { goal == "PREGNANT" || goal == "POSTPARTUM" || PregnancyLoss.shared.pausing || userPaused }
    /// "Pause predictions" from the long-gap note: on until she logs a new period.
    static var userPaused: Bool {
        get { UserDefaults.standard.bool(forKey: "cyclePredictionsPaused") }
        set { UserDefaults.standard.set(newValue, forKey: "cyclePredictionsPaused") }
    }
    static var perimenopause: Bool { Profile.lifeStage == "PERIMENOPAUSE" }
    static var ttc: Bool { goal == "CONCEIVE" }
}

// MARK: - Fertility day by day

/// Fertility day by day around ovulation, with the ovulation-test log; for trying to conceive, the best days to try.
struct FertilityDaysCard: View {
    let predictedOvulation: Date
    @ObservedObject private var s = FertilitySigns.shared

    var body: some View {
        let ttc = CycleMode.ttc
        let est = s.ovulation(predicted: predictedOvulation)
        let ov = est.0, src = est.1
        let now = Fertility.today(ov)
        // Fertile days are gold (the one accent); period days keep their rose.
        let green = HS.goldButton
        let lhToday = s.lhPositive.contains(AppStore.dayKey())
        // Percentages and the day grid only for someone trying to conceive with no method (CycleModel); everyone else
        // sees the window and that no day is safe by dates alone.
        let chances = CycleModel.showsFertilityChances
        GlassCard(glow: HS.body) {
            VStack(alignment: .leading, spacing: 0) {
                T(ttc ? "👶 Best days to try" : "🌿 Your fertile window").font(.hs(15, .bold)).foregroundStyle(HS.text)
                if !ttc {
                    // No "avoiding pregnancy" mode: HolySteps can't tell anyone which days are safe.
                    T(Fertility.avoidingNote).font(.hs(11)).foregroundStyle(HS.textMuted).padding(.top, 4)
                }
                if chances {
                    if now.chance > 0 {
                        D(tr("Today: \(tr(now.level.label).lowercased()) fertility (about \(Int(now.chance * 100))% chance of pregnancy from sex today, in studies of couples trying)."))
                            .font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.top, 4)
                    }
                } else {
                    let w = Fertility.window(ov)
                    if let first = w.first?.date, let last = w.last?.date {
                        D(tr("Estimated window: {0} – {1}").replacingOccurrences(of: "{0}", with: pretty(first)).replacingOccurrences(of: "{1}", with: pretty(last)))
                            .font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.top, 4)
                    }
                    T("Dates alone can't tell you that any day is safe.").font(.hs(12)).foregroundStyle(HS.textMuted).padding(.top, 2)
                }
                if chances {
                HStack(spacing: 4) {
                    ForEach(Fertility.window(ov), id: \.offset) { d in
                        let isToday = Calendar.current.isDateInToday(d.date)
                        let c: Color = d.level == .peak ? green : d.level == .high ? green.opacity(0.7) : d.level == .medium ? green.opacity(0.4) : HS.overlay(0.08)
                        VStack(spacing: 1) {
                            D(d.date.formatted(.dateTime.day())).font(.hs(11, .semibold)).foregroundStyle(d.level == .peak || d.level == .high ? HS.onGold : HS.text)
                            D("\(Int(d.chance * 100))%").font(.hs(10)).foregroundStyle(d.level == .peak || d.level == .high ? HS.onGold : HS.text)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8).fill(c.opacity(isToday ? 1 : 0.8)))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(isToday ? HS.text : .clear, lineWidth: 2))
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, 10)
                }
                if ttc {
                    T("Sex every day or every other day from 5 days before ovulation through ovulation day gives the best chance. Peak days are the 2 days before ovulation and the day itself.")
                        .font(.hs(12)).foregroundStyle(HS.gold).padding(.top, 8)
                }
                Button { s.toggleLH() } label: {
                    T(lhToday ? "✓ Positive ovulation test today (tap to undo)" : "🧪 Got a positive ovulation test today? Tap to log it")
                        .font(.hs(13, .semibold)).foregroundStyle(lhToday ? green : HS.faith).padding(.vertical, 4)
                }
                .buttonStyle(.plain).padding(.top, 8)
                if src != .calendar {
                    D(tr("Ovulation estimate: \(pretty(ov)), from \(tr(src.rawValue)).")).font(.hs(11)).foregroundStyle(HS.textMuted)
                }
                if ttc { T(Fertility.boyOrGirl).font(.hs(11)).foregroundStyle(HS.textMuted).padding(.top, 8) }
                T(Fertility.notContraception).font(.hs(10)).foregroundStyle(HS.textSubtle).padding(.top, 4)
                if ttc {
                    T("Trying for 12 months (6 if you're 35 or older) without a pregnancy? It's a good time to see a doctor.")
                        .font(.hs(10)).foregroundStyle(HS.textSubtle).padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Fertility signs today

/// Today's temperature, mucus and sex, logged in a tap or two, with the last 30 temperatures as a line.
struct CycleSignsCard: View {
    @ObservedObject private var s = FertilitySigns.shared
    @State private var temp = ""

    var body: some View {
        let today = AppStore.dayKey()
        GlassCard(glow: HS.cycle) {
            VStack(alignment: .leading, spacing: 0) {
                T("🌡️ Fertility signs today").font(.hs(15, .bold)).foregroundStyle(HS.text)
                T("Temperature on waking, before getting up. Your signs sharpen the ovulation estimate.").font(.hs(12)).foregroundStyle(HS.textMuted)
                HStack(spacing: 10) {
                    TextField("°F", text: $temp).keyboardType(.decimalPad).textFieldStyle(.roundedBorder).frame(width: 110)
                        .onChange(of: temp) { _, v in
                            let f = String(v.filter { $0.isNumber || $0 == "." || $0 == "," }.prefix(5))
                            if f != v { temp = f }
                        }
                    Button { s.setTemp(Double(temp.replacingOccurrences(of: ",", with: "."))) } label: {
                        T("Save temp").font(.hs(13, .semibold)).foregroundStyle(HS.faith)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 8)
                BBTFromHealthButton()
                T("Cervical mucus").font(.hs(11, .semibold)).foregroundStyle(HS.textMuted).padding(.top, 6)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(0..<FertilitySigns.mucus.count, id: \.self) { i in
                            let on = s.mucusDay[today] == i
                            signChip(FertilitySigns.mucus[i].0, on: on, tint: HS.goldButton) { s.setMucus(on ? nil : i) }
                        }
                    }
                }
                .padding(.top, 4)
                T("Sex").font(.hs(11, .semibold)).foregroundStyle(HS.textMuted).padding(.top, 6)
                HStack(spacing: 6) {
                    ForEach(0..<FertilitySigns.sexOptions.count, id: \.self) { i in
                        let on = s.sexDay[today] == i
                        signChip(FertilitySigns.sexOptions[i], on: on, tint: Color(hex: 0xF472B6)) { s.setSex(on ? nil : i) }
                    }
                }
                .padding(.top, 4)
                let temps = s.bbt.sorted { $0.key < $1.key }.suffix(30).map(\.value)
                if temps.count >= 2 {
                    TempLine(values: Array(temps)).frame(height: 60).padding(.top, 8)
                    D(tr("Last \(temps.count) temperatures")).font(.hs(10)).foregroundStyle(HS.textSubtle)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { if let t = s.bbt[today] { temp = String(format: "%.1f", t) } }
    }

    private func signChip(_ label: String, on: Bool, tint: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            T(label).font(.hs(12)).foregroundStyle(HS.text)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 12).fill(on ? tint.opacity(0.3) : HS.overlay(0.05)))
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct TempLine: View {
    let values: [Double]
    var body: some View {
        GeometryReader { g in
            let lo = (values.min() ?? 97) - 0.1, hi = (values.max() ?? 98) + 0.1
            let dx = g.size.width / CGFloat(max(1, values.count - 1))
            Path { p in
                for (i, v) in values.enumerated() {
                    let pt = CGPoint(x: CGFloat(i) * dx, y: g.size.height * CGFloat(1 - (v - lo) / max(0.01, hi - lo)))
                    if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                }
            }
            .stroke(Color(hex: 0xF472B6), lineWidth: 2)
        }
        .accessibilityHidden(true)
    }
}

/// Android's TempFromHealthConnect, through Apple Health: waking (basal body) temperatures a ring, watch or thermometer
/// app shared fill the days that have none yet. Days typed in here are never changed.
struct BBTFromHealthButton: View {
    @State private var msg = ""
    @State private var busy = false
    private static let health = HKHealthStore()

    var body: some View {
        if HKHealthStore.isHealthDataAvailable() {
            VStack(alignment: .leading, spacing: 2) {
                Button { Task { await run() } } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "heart.fill").font(.scaled(10)).foregroundStyle(Color.red).accessibilityHidden(true)
                        T("Bring waking temperatures from Apple Health").font(.hs(12)).foregroundStyle(HS.faith)
                    }
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain).disabled(busy)
                if !msg.isEmpty { D(msg).font(.hs(11)).foregroundStyle(HS.textMuted).padding(.leading, 12) }
            }
        }
    }

    @MainActor private func run() async {
        busy = true; defer { busy = false }
        guard await AppleHealthIntro.shared.confirm() else { return }
        let type = HKQuantityType(.basalBodyTemperature)
        do { try await Self.health.requestAuthorization(toShare: [], read: [type]) } catch {
            msg = tr("HolySteps wasn't allowed to read temperature in Apple Health."); return
        }
        let samples: [HKQuantitySample] = await withCheckedContinuation { cont in
            let p = HKQuery.predicateForSamples(withStart: Date().addingTimeInterval(-120 * 86400), end: Date())
            let q = HKSampleQuery(sampleType: type, predicate: p, limit: HKObjectQueryNoLimit,
                                  sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]) { _, r, _ in
                cont.resume(returning: (r as? [HKQuantitySample]) ?? [])
            }
            Self.health.execute(q)
        }
        if samples.isEmpty {
            msg = tr("Apple Health has no waking temperatures yet. Turn on temperature sharing in your ring or watch app first."); return
        }
        let fs = FertilitySigns.shared
        var added = 0
        for s in samples {
            let k = AppStore.dayKey(s.startDate)
            let f = s.quantity.doubleValue(for: .degreeFahrenheit())
            if fs.bbt[k] == nil && (94.0...101.5).contains(f) { fs.setTemp(f, day: k); added += 1 }
        }
        msg = added == 0 ? tr("Your temperatures are already up to date.") : tr("Added \(added) days of temperature.")
    }
}

// MARK: - Is this normal?

/// "Is this normal?": her numbers beside the ranges doctors use.
struct NormalCard: View {
    @EnvironmentObject var store: AppStore
    var body: some View {
        let rows = CycleNormals.rows(starts: store.periodStarts, periodLength: store.periodLength, cycleLength: store.cycleLength)
        GlassCard(glow: HS.cycle) {
            VStack(alignment: .leading, spacing: 0) {
                T("🩺 Is this normal?").font(.hs(15, .bold)).foregroundStyle(HS.text)
                ForEach(rows, id: \.label) { r in
                    HStack(alignment: .top, spacing: 8) {
                        D(r.ok ? "✅" : "⚠️").font(.scaled(14))
                        VStack(alignment: .leading, spacing: 2) {
                            D("\(tr(r.label)): \(r.value)  ·  \(tr("typical")) \(tr(r.typical))").font(.hs(13, .semibold)).foregroundStyle(HS.text)
                            T(r.note).font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                    }
                    .padding(.top, 8)
                }
                T("Ranges for adults from ACOG and the NIH. Log each period start for a better picture. Not a diagnosis.")
                    .font(.hs(10)).foregroundStyle(HS.textSubtle).padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Logged periods

/// The period starts she has logged, newest first, each removable if it was logged by mistake.
struct PeriodHistoryCard: View {
    @EnvironmentObject var store: AppStore
    @State private var showAll = false
    @State private var confirm: Date?

    var body: some View {
        let starts = Array(Set(store.periodStarts.map { Calendar.current.startOfDay(for: $0) })).sorted(by: >)
        if !starts.isEmpty {
            GlassCard(glow: HS.cycle) {
                VStack(alignment: .leading, spacing: 0) {
                    T("🗓 Logged periods").font(.hs(15, .bold)).foregroundStyle(HS.text)
                    T("Predictions learn from these. Remove one if it was logged by mistake.").font(.hs(12)).foregroundStyle(HS.textMuted)
                    ForEach(Array((showAll ? starts : Array(starts.prefix(6))).enumerated()), id: \.offset) { i, d in
                        let gap = i + 1 < starts.count ? CycleLogic.days(starts[i + 1], d) : 0
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                D(d.formatted(.dateTime.month(.abbreviated).day().year().locale(I18n.shared.locale))).font(.hs(13, .semibold)).foregroundStyle(HS.text)
                                if gap > 0 { D(tr("\(gap)-day cycle")).font(.hs(11)).foregroundStyle(HS.textMuted) }
                            }
                            Spacer()
                            Button { confirm = d } label: { T("Remove").font(.hs(12)).foregroundStyle(HS.textMuted).frame(minHeight: 44) }
                                .buttonStyle(.plain)
                        }
                        .padding(.top, 8)
                    }
                    if starts.count > 6 {
                        Button { showAll.toggle() } label: {
                            D(showAll ? tr("Show fewer") : tr("Show all \(starts.count)")).font(.hs(13, .semibold)).foregroundStyle(HS.faith).padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .alert(tr("Remove this period?"), isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })) {
                Button(tr("Remove"), role: .destructive) {
                    if let d = confirm { for s in store.periodStarts where Calendar.current.isDate(s, inSameDayAs: d) { store.removePeriodStart(s) } }
                    confirm = nil
                }
                Button(tr("Keep"), role: .cancel) { confirm = nil }
            } message: { T("Your predictions will be worked out again without it.") }
        }
    }
}

// MARK: - Perimenopause focus

/// What helps most in perimenopause, kept short and practical, with the detailed daily log one tap away.
struct PerimenopauseFocusCard: View {
    @EnvironmentObject var store: AppStore
    @State private var openBody = false
    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 0) {
                T("🌗 Your perimenopause focus").font(.hs(16, .bold)).foregroundStyle(HS.text).padding(.bottom, 8)
                ForEach([
                    "💪 Strength work 2 days a week protects bone and muscle as estrogen drops.",
                    "🔥 Hot flashes: dress in layers, keep the bedroom cool, and note what sets them off (alcohol, caffeine, spicy food, stress).",
                    "😴 Sleep: a steady bedtime and a cool, dark room help most. Night sweats count, so log them.",
                    "🩺 See your doctor for very heavy bleeding, periods closer than 21 days apart, or bleeding after sex.",
                ], id: \.self) { T($0).font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.vertical, 3) }
                if ContentMode.isFaith {
                    T("“Even to your old age and gray hairs I am he, I am he who will sustain you.” Isaiah 46:4")
                        .font(.hs(12)).foregroundStyle(HS.textMuted).padding(.top, 6)
                }
                Button { openBody = true } label: {
                    T("Track hot flashes, sleep and energy →").font(.hs(14, .semibold)).foregroundStyle(HS.faith).frame(minHeight: 48)
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fullScreenCover(isPresented: $openBody) {
            NavigationStack { BodyEnergyView().environmentObject(store).toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Close")) { openBody = false } } } }
        }
    }
}

// MARK: - Postpartum

struct PostpartumCard: View {
    @EnvironmentObject var store: AppStore
    @State private var open = false
    var body: some View {
        GlassCard(glow: HS.cycle) {
            VStack(alignment: .leading, spacing: 0) {
                T("🍼 The months after birth").font(.hs(16, .bold)).foregroundStyle(HS.text)
                T("Your body is healing, so period predictions are paused. Rest when you can, eat and drink well, and start with short walks. Wait for your doctor's okay before harder exercise. Periods often take weeks or months to return, especially while breastfeeding.")
                    .font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.top, 6)
                T("Feeling low, anxious or not like yourself for more than two weeks is common and treatable. Tell your doctor or midwife. If you ever think about harming yourself or your baby, call your local emergency number now, or reach out to a crisis line where you live.")
                    .font(.hs(12)).foregroundStyle(HS.text).padding(.top, 8)
                Button { open = true } label: {
                    T("Open the new-parents check-in →").font(.hs(13, .semibold)).foregroundStyle(Color(hex: 0xF472B6)).padding(.vertical, 6)
                }
                .buttonStyle(.plain).padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fullScreenCover(isPresented: $open) {
            NavigationStack { PostpartumView().environmentObject(store).toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Close")) { open = false } } } }
        }
    }
}

// MARK: - Health profile notes

struct HealthProfileCareCard: View {
    var body: some View {
        let notes = HealthProfile.all.filter { HealthProfile.conditions.contains($0.id) }.compactMap { c in HealthProfile.care(c.id).map { (c, $0) } }
        if !notes.isEmpty {
            GlassCard(glow: HS.cycle) {
                VStack(alignment: .leading, spacing: 0) {
                    T("🩺 For your health profile").font(.hs(15, .bold)).foregroundStyle(HS.text)
                    ForEach(notes, id: \.0.id) { c, note in
                        D(c.emoji + " " + tr(c.label)).font(.hs(12, .semibold)).foregroundStyle(HS.textSecondary).padding(.top, 8)
                        T(note).font(.hs(13)).foregroundStyle(HS.textSecondary)
                    }
                    T("General guidance, not medical advice. Your doctor knows your situation best.").font(.hs(11)).foregroundStyle(HS.textMuted).padding(.top, 8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 20).padding(.bottom, 12)
        }
    }
}

// MARK: - Flow slider

/// Android's "Flow today": drops for the level, a four-step slider, and today's product changes. Today's flow is also
/// a period day (spotting included, which never counts as a period day), so it shows in Period days.
struct FlowSliderCard: View {
    let cycleDay: Int
    let periodLength: Int
    @EnvironmentObject var store: AppStore
    @ObservedObject private var log = CycleLog.shared
    @ObservedObject private var pp = PeriodProducts.shared
    @State private var slide: Double = 0
    @State private var touched = false
    /// Real flow today would join a period that started a few days ago: "Is this a new period?" first.
    @State private var asking: (flow: String, daysAfter: Int, start: Date)?

    /// "Flow saved · Undo" for 10 seconds: what today held before the change (the slider's flow and the period day).
    @State private var undo: (logFlow: String?, dayFlow: String?)?
    @State private var undoTick = 0

    var body: some View {
        // None (takes today's mark off) through Very heavy.
        let flows = CycleLog.sliderFlows
        let savedDay = store.periodDays[PeriodDays.key(Date())]
        let saved = savedDay.flatMap { d in flows.first { $0.lowercased() == d } } ?? log.flow[AppStore.dayKey()]
        let idx = saved.flatMap { flows.firstIndex(of: $0) }
        let step = min(flows.count - 1, max(0, Int(slide.rounded())))
        let drops = max(0, step - 1)
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    HStack(spacing: 2) {
                        if drops == 0 { Image(systemName: step == 0 ? "drop" : "drop.fill").font(.scaled(11)).foregroundStyle(Color(hex: 0xF43F5E).opacity(0.4)) }
                        else { ForEach(0..<drops, id: \.self) { _ in Image(systemName: "drop.fill").font(.scaled(16)).foregroundStyle(Color(hex: 0xF43F5E)) } }
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        T(idx == nil && !touched ? "Slide to log your flow" : flows[step]).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                        D(tr("Day \(cycleDay) of about \(periodLength)")).font(.hs(11)).foregroundStyle(HS.textMuted)
                    }
                    Spacer()
                    if undo != nil {
                        Button {
                            if let u = undo {
                                log.restoreFlow(u.logFlow)
                                store.setPeriodFlow(u.dayFlow)
                                let back = u.dayFlow.flatMap { d in flows.first { $0.lowercased() == d } } ?? u.logFlow
                                slide = Double(back.flatMap { flows.firstIndex(of: $0) } ?? 0)
                            }
                            undo = nil
                        } label: { T("Flow saved · Undo").font(.hs(12, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44) }
                        .buttonStyle(.plain)
                    }
                }
                Slider(value: $slide, in: 0...Double(flows.count - 1), step: 1, onEditingChanged: { editing in
                    if !editing {
                        touched = true
                        let before = (logFlow: log.flow[AppStore.dayKey()], dayFlow: store.periodDays[PeriodDays.key(Date())])
                        let f = flows[min(flows.count - 1, max(0, Int(slide.rounded())))]
                        if f == "None" {
                            log.restoreFlow(nil)
                            store.setPeriodFlow(nil)
                        } else {
                            log.setFlow(f)
                            if PeriodDays.isBleeding(f.lowercased()), let q = store.newPeriodQuestion() {
                                asking = (f, q.daysAfter, q.start)
                            } else {
                                store.setPeriodFlow(f.lowercased())
                            }
                        }
                        undo = before
                        undoTick += 1
                        let tick = undoTick
                        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { if undoTick == tick { undo = nil } }
                    }
                })
                .tint(Color(hex: 0xF43F5E))
                .accessibilityLabel(tr("Flow today"))
                .accessibilityValue(tr(flows[step]))
                HStack {
                    ForEach(flows, id: \.self) { f in
                        T(f).font(.hs(9)).foregroundStyle(HS.textMuted).lineLimit(1).minimumScaleFactor(0.7)
                        if f != flows.last { Spacer(minLength: 2) }
                    }
                }
                let todays = pp.changes.filter { Calendar.current.isDateInToday(Date(timeIntervalSince1970: Double($0[safe: 1] ?? "") ?? 0)) }
                let counts = Dictionary(grouping: todays.compactMap { $0.first }, by: { $0 }).mapValues(\.count)
                if !counts.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(PeriodProducts.all.filter { counts[$0.id] != nil }, id: \.id) { p in
                            D("\(tr(p.label)) · \(counts[p.id] ?? 0)× \(tr(PeriodProducts.collects(p.id) ? "Emptied" : "Changed").lowercased())").font(.hs(11)).foregroundStyle(HS.textSecondary)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(RoundedRectangle(cornerRadius: 10).fill(HS.cardFill))
                        }
                    }
                    .padding(.top, 4)
                }
            }
        }
        .onAppear { if let i = idx { slide = Double(i) } }
        .alert(tr("Is this a new period?"), isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } })) {
            if let a = asking {
                Button(tr("Yes, a new period")) { store.setPeriodFlow(a.flow.lowercased(), newPeriod: true); asking = nil }
                Button(tr("No, day \(a.daysAfter + 1) of that one")) { store.setPeriodFlow(a.flow.lowercased()); asking = nil }
            }
        } message: {
            if let a = asking { Text(tr("It's \(a.daysAfter) days after the period that started \(PeriodDaysEditor.shortDate(a.start)).")) }
        }
    }
}

// MARK: - Pregnancy ring (Today, while pregnant)

/// Pregnant: no period phases or "next period" here; lead with how far along she is.
struct PregnancyRingHero: View {
    let due: Date
    var body: some View {
        let daysLeft = CycleLogic.days(Date(), due)
        let daysIn = min(300, max(0, 280 - daysLeft))
        VStack(spacing: 0) {
            ZStack {
                Circle().stroke(HS.overlay(0.10), lineWidth: 6.3)
                Circle().trim(from: 0, to: max(0.001, min(1, Double(daysIn) / 280)))
                    .stroke(HS.isLight ? HS.cycle : HS.peachTone, style: StrokeStyle(lineWidth: 6.3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 2) {
                    D("\(daysIn / 7)w \(daysIn % 7)d").font(.hs(30)).foregroundStyle(HS.text)
                    T("of 40 weeks").font(.hs(12)).foregroundStyle(HS.textMuted)
                }
            }
            .frame(width: 150, height: 150)
            T("🤰 Pregnancy").font(.hs(20, .bold)).foregroundStyle(HS.peach).padding(.top, 10)
            D(daysLeft >= 0 ? tr("Due \(pretty(due)) · \(daysLeft) days to go") : tr("Due \(pretty(due)) · \(-daysLeft) days past"))
                .font(.hs(14)).foregroundStyle(HS.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Android's PregnancyCard: completed weeks and days the way doctors say it, the week's size, baby and you, a progress
/// bar, the due date (changeable) and the warning signs.
struct PregnancyWeekCard: View {
    @ObservedObject private var p = PregnancyMode.shared
    @State private var picking = false
    @State private var pick = Date().addingTimeInterval(200 * 86400)

    var body: some View {
        GlassCard(glow: HS.cycle) {
            VStack(alignment: .leading, spacing: 0) {
                if let due = p.due, let week = p.week {
                    let w = PregnancyMode.week(week)
                    let daysLeft = CycleLogic.days(Date(), due)
                    let daysIn = max(0, 280 - daysLeft)
                    let wk = daysIn / 7, dy = daysIn % 7
                    D("🤰 " + (wk == 0 ? tr("\(dy) days") : dy == 0 ? tr("\(wk) weeks") : tr("\(wk) weeks, \(dy) days")))
                        .font(.hs(24, .heavy)).foregroundStyle(HS.text)
                    D(tr("Baby is about the size of \(tr(w.size))") + " · " + (daysLeft >= 0 ? tr("\(daysLeft) days to your due date") : tr("\(-daysLeft) days past your due date")))
                        .font(.hs(13)).foregroundStyle(HS.peach)
                    BabyWeekArt(week: week).padding(.top, 8).padding(.bottom, 10)
                    D("👶 " + tr(w.baby)).font(.hs(14)).foregroundStyle(HS.text)
                    D("💗 " + tr(w.you)).font(.hs(14)).foregroundStyle(HS.textSecondary).padding(.top, 4)
                    ProgressView(value: min(1, max(0, Double(week) / 40))).tint(Color(hex: 0xF472B6)).padding(.top, 10)
                } else {
                    T("🤰 Pregnancy").font(.hs(16, .bold)).foregroundStyle(HS.text)
                    T("Set your due date to see your week-by-week guide.").font(.hs(13)).foregroundStyle(HS.textSecondary)
                }
                Button { pick = p.due ?? pick; picking = true } label: {
                    D(p.due.map { tr("Change due date (\(pretty($0))) ›") } ?? tr("Set due date ›")).font(.hs(13, .semibold)).foregroundStyle(HS.faith).padding(.vertical, 4)
                }
                .buttonStyle(.plain).padding(.top, 8)
                T(PregnancyMode.warning).font(.hs(11)).foregroundStyle(HS.ink(0xFCA5A5)).padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(isPresented: $picking) {
            HSSheet(title: "Due date") {
                VStack(spacing: 18) {
                    DatePicker("", selection: $pick, in: Date().addingTimeInterval(-30 * 86400)..., displayedComponents: .date)
                        .datePickerStyle(.graphical).labelsHidden().tint(HS.goldButton)
                    GoldButton(title: "Save") { p.due = Calendar.current.startOfDay(for: pick); picking = false }
                }
                .padding(20)
            }
            .presentationDetents([.large])
        }
    }
}

/// The week's baby, drawn: a soft circle that grows with the weeks and the size comparison in it. An illustration,
/// not a medical image (Android's BabyArtView loads a picture per week; the iPhone draws one so it works offline).
struct BabyWeekArt: View {
    let week: Int
    var body: some View {
        let frac = min(1, max(0.12, Double(week) / 40))
        VStack(spacing: 4) {
            ZStack {
                Circle().fill(RadialGradient(colors: [Color(hex: 0xFBCFE8), Color(hex: 0xF472B6).opacity(0.55)], center: .center, startRadius: 2, endRadius: 70))
                    .frame(width: 40 + 100 * frac, height: 40 + 100 * frac)
                D(week < 10 ? "🌱" : "👶").font(.scaled(18 + 40 * frac))
            }
            .frame(height: 150)
            .frame(maxWidth: .infinity)
            D(tr("Week \(week) · this week")).font(.hs(12, .semibold)).foregroundStyle(HS.textSecondary)
            T("An illustration, not a medical image").font(.hs(10)).foregroundStyle(HS.textSubtle)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Illustration of a baby at week \(week) of pregnancy."))
    }
}

// MARK: - Plan tab: This week

extension ComfortWords {
    private static let painWords = ["Cramps", "Headache", "Back pain", "Pelvic pain", "Nausea"]

    /// Android's ComfortWords.forCycle: the week of the cycle, unless a symptom, a short night, a low mood or a loss says
    /// more about today.
    @MainActor static func forCycle(symptoms: Set<String>, phase: CyclePhase?, cycleDay: Int?, cycleLength: Int,
                                    perimenopause: Bool, lossPausing: Bool) -> ComfortMoment {
        let words = phase == .menstrual ? painWords : ["Cramps", "Pelvic pain"]
        let pain = symptoms.contains { s in words.contains { s.range(of: $0, options: .caseInsensitive) != nil } }
        let daysLeft = cycleLength - (cycleDay ?? 0) + 1
        let anxious = symptoms.contains { $0.range(of: "Anxious", options: .caseInsensitive) != nil || $0.range(of: "Anxiety", options: .caseInsensitive) != nil }
        if lossPausing { return .loss }
        if pain { return .periodPain }
        if (StepsModel.shared.sleepLastNight ?? Int.max) < 6 * 60 { return .shortSleep }
        if (CheckInStore.shared.today?.mood ?? 5) <= 2 { return .lowMood }
        if anxious { return .anxious }
        if perimenopause && phase != .menstrual { return .perimenopause }
        switch phase {
        case .menstrual: return .period
        case .follicular: return .freshStart
        case .ovulation: return .strong
        case .luteal: return daysLeft <= 5 ? .lateLuteal : .luteal
        case nil: return .steadyDay
        }
    }

    /// Android's ComfortWords.forWellness for women past menopause (the Vitality tab).
    @MainActor static func forVitality() -> ComfortMoment {
        if (StepsModel.shared.sleepLastNight ?? Int.max) < 6 * 60 { return .shortSleep }
        if (CheckInStore.shared.today?.mood ?? 5) <= 2 { return .lowMood }
        return .laterLife
    }
}

/// What the ring or watch says about today, next to the body's rhythm. Numbers with the plan that includes sleep and
/// heart insights; a short invitation when a ring or watch is connected but they aren't included; nothing otherwise.
struct BodyTodayCard: View {
    let phase: CyclePhase?
    var postMeno = false
    @ObservedObject private var wear = WearableModel.shared
    @ObservedObject private var account = AccountStore.shared
    @State private var paywall = false

    private var rhythmNote: String? {
        if postMeno { return "Good sleep and steady movement do more for energy than any single workout." }
        switch phase {
        case .menstrual: return "Sleep can be lighter around a period. An earlier night and something warm may help."
        // The phase comes from logged dates and never sets the effort higher (patent guardrail P4, audit report 11 §3.1;
        // the same wording as Android's Daily Coach): how she feels decides.
        case .follicular: return "Some women feel more energetic this week and others notice no change. Go by how you feel."
        case .ovulation: return "Some women feel more energetic around now and others notice no change. Go by how you feel."
        case .luteal: return "Resting heart rate often runs a few beats higher in the second half of the cycle, so a small rise this week is common."
        default: return nil
        }
    }

    var body: some View {
        if wear.on, wear.sleepMinutes != nil || wear.restingHR != nil {
            let unlocked = account.canUse(.wearableInsights)
            Button { if !unlocked { paywall = true } } label: {
                GlassCard(glow: HS.body) {
                    VStack(alignment: .leading, spacing: 4) {
                        T("⌚ Your body today").font(.hs(14, .bold)).foregroundStyle(HS.text)
                        if !unlocked {
                            T("👑 Last night's sleep, your resting heart rate and what they mean for today come with the Fitness or Wellness plan.")
                                .font(.hs(12)).foregroundStyle(HS.textMuted)
                        } else {
                            if let a = readiness {
                                T(a.0).font(.hs(13, .semibold)).foregroundStyle(a.1 ? HS.body : HS.gold)
                            }
                            let parts = partsLine
                            if !parts.isEmpty { D(parts.joined(separator: "  ·  ")).font(.hs(12)).foregroundStyle(HS.textMuted) }
                            if let n = rhythmNote { T(n).font(.hs(12)).foregroundStyle(HS.textSubtle).padding(.top, 2) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $paywall) { PlansView(feature: .wearableInsights) }
        }
    }

    private var partsLine: [String] {
        var out: [String] = []
        if let m = wear.sleepMinutes { out.append("😴 \(m / 60)h \(m % 60)m " + tr("sleep")) }
        if let hr = wear.restingHR {
            var t = "❤️ \(hr) bpm " + tr("resting")
            if let u = wear.restingHRUsual { t += " (" + tr("usual") + " \(u))" }
            out.append(t)
        }
        if let v = wear.hrv {
            var t = "〰️ HRV \(v)"
            if let u = wear.hrvUsual { t += " (" + tr("usual") + " \(u))" }
            out.append(t)
        }
        return out
    }

    /// Android's HealthLogic.readiness and betterThanUsual, from the same numbers WearableModel's advice uses.
    private var readiness: (String, Bool)? {
        guard let r = wear.restingHR, let ru = wear.restingHRUsual else { return nil }
        var score = 0
        if r <= ru - 2 { score += 1 } else if r >= ru + 4 { score -= 1 }
        if let h = wear.hrv, let hu = wear.hrvUsual, hu > 0 {
            if Double(h) >= Double(hu) * 1.08 { score += 1 } else if Double(h) <= Double(hu) * 0.85 { score -= 1 }
        }
        if let s = wear.sleepMinutes, s < 330 { score -= 1 }
        if score < 0 { return ("🌿 Your body may want an easier day", false) }
        if score > 0 { return ("💪 Your numbers look better than usual", true) }
        return ("🌤️ Your numbers look like your usual", true)
    }
}

/// Today's devotional, chosen by the coach for this week of the cycle and today's signals (Faith mode).
struct PhaseDevotionalRow: View {
    let devotional: DevotionalFocus
    let label: String
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            GlassCard(glow: HS.faith) {
                HStack(spacing: 12) {
                    D("📖").font(.scaled(20))
                    VStack(alignment: .leading, spacing: 1) {
                        T(label).font(.hs(11, .semibold)).foregroundStyle(HS.textMuted)
                        T(devotional.theme).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                        if !devotional.reference.isEmpty { D(devotional.reference).font(.hs(11)).foregroundStyle(HS.peach) }
                    }
                    Spacer(minLength: 0)
                    D("›").font(.hs(20)).foregroundStyle(HS.peach)
                }
            }
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $open) {
            HSSheet(title: devotional.theme) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        D("“\(devotional.verse)”").font(.hs(17)).foregroundStyle(HS.text)
                        D("— \(devotional.reference)").font(.hs(12, .semibold)).foregroundStyle(HS.gold)
                        T(devotional.reflection).font(.hs(14)).foregroundStyle(HS.textSecondary)
                        if !devotional.prayer.isEmpty { T(devotional.prayer).font(.hs(14)).italic().foregroundStyle(HS.text) }
                    }
                    .padding(20)
                }
            }
        }
    }
}

// MARK: - Today: About you and Headaches

/// The About you card on the Cycle and Vitality tabs: the clearest thing HolySteps has learned, and one thing to try.
struct AboutYouCard: View {
    @EnvironmentObject var store: AppStore
    @State private var finding: WholeYou.Finding?
    @State private var loaded = false
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            GlassCard {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        T("About you").font(.hs(12, .semibold)).foregroundStyle(HS.gold)
                        Spacer()
                        T("See all ›").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                    }
                    D(finding.map { tr($0.title) + ". " + tr($0.detail) }
                      ?? tr(loaded ? "Keep logging for a couple of weeks and HolySteps shows what goes with your better days." : "Putting your picture together…"))
                        .font(.hs(15)).foregroundStyle(HS.text).multilineTextAlignment(.leading)
                    if let s = finding?.suggestion { D(tr("Try this:") + " " + tr(s)).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint(tr("Open About you"))
        .task {
            let rows = WholeYou.rows(store: store)
            let all = WholeYou.findings(rows)
            finding = all.first(where: { $0.lever }) ?? all.first
            loaded = true
        }
        .fullScreenCover(isPresented: $open) {
            NavigationStack { AboutYouView().environmentObject(store).toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Close")) { open = false } } } }
        }
    }
}

/// A row on the Cycle, Vitality and Wellness tabs that opens the headache screen.
struct HeadacheEntryCard: View {
    @EnvironmentObject var store: AppStore
    @State private var open = false
    var body: some View {
        let entries = Headache.entries
        let monthStart = AppStore.dayKey(Date().addingTimeInterval(-29 * 86400))
        let month = entries.filter { $0.date >= monthStart }.count
        let todayLogged = entries.contains { $0.date == AppStore.dayKey() }
        Button { open = true } label: {
            HStack(spacing: 10) {
                D("🧠").font(.scaled(22))
                VStack(alignment: .leading, spacing: 2) {
                    T("Headaches & migraines").font(.hs(15, .bold)).foregroundStyle(HS.text)
                    D(todayLogged ? tr("Logged today · \(month) in the last 30 days")
                      : month > 0 ? tr("\(month) in the last 30 days · tap to log or see what sets them off")
                      : tr("Log one and HolySteps finds your triggers"))
                        .font(.hs(12)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                D("›").font(.hs(20)).foregroundStyle(HS.textMuted)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color(hex: 0xA78BFA).opacity(0.3), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityHint(tr("Open headaches"))
        .fullScreenCover(isPresented: $open) {
            NavigationStack { HeadacheView().environmentObject(store).toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Close")) { open = false } } } }
        }
    }
}

// MARK: - Where your cycle data lives

/// Where cycle data lives, in plain words, with the lock, export and delete. Each line matches what the app does.
struct CyclePrivacyCard: View {
    @EnvironmentObject var store: AppStore
    @State private var confirmDelete = false
    @State private var status: String?
    @AppStorage("aiFeaturesOn") private var aiOn = false
    @AppStorage(AIConsent.key) private var healthOn = false
    @AppStorage("cycleGoal") private var cycleGoal = "WELLNESS"

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 0) {
                T(cycleGoal == "PREGNANT" ? "🔒 Where your pregnancy data lives"
                  : cycleGoal == "POSTPARTUM" ? "🔒 Where your postpartum data lives"
                  : "🔒 Where your cycle data lives").font(.hs(15, .bold)).foregroundStyle(HS.text).padding(.bottom, 8)
                // Exactly what the backup does now (Backup.snapshotBody): off, end-to-end, or a separately locked part.
                let where_ = Backup.cyclePrivacyLine(backupOn: Backup.code != nil, escrow: Backup.cycleLeftOut)
                line("📱", where_.0, where_.1 + " " + tr("On this phone they're sealed with a key that never leaves it, so iCloud backups and phone transfers can't read them."))
                line("🤝", "Shared only if you choose", "Partner Coaching sends only the context you choose: a daily tip and, where applicable, your phase, days until a period, pregnancy week, or fertile days while trying to conceive. It never sends dates or symptom logs. Circle posts are seen by your circle.")
                let smartContext = cycleGoal == "PREGNANT" ? "pregnancy week" : cycleGoal == "POSTPARTUM" ? "postpartum season" : "phase and cycle day (like “Luteal phase, day 22”)"
                line("💬", "Smart features", aiOn && healthOn && AIConsent.healthContext ? "You turned on \"Use my health info in coaching\", so the coach note and chats get your \(smartContext), never your dates or symptom logs. Turn it off in Profile to stop it." : "Nothing about this health season is sent to the AI service. It's only added if you turn on \"Use my health info in coaching\" in Profile.")
                CycleLockSettings().padding(.top, 8)
                VStack(alignment: .leading, spacing: 8) {
                    HealthImportButton()
                    CycleExportButton()
                    DoctorSummaryButton()
                    Button { confirmDelete = true } label: { T("Delete my data").font(.hs(13)).foregroundStyle(HS.ink(0xFCA5A5)) }.buttonStyle(.plain)
                }
                .padding(.top, 8)
                if let status { T(status).font(.hs(12)).foregroundStyle(HS.textMuted).padding(.top, 6) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .alert(tr("Delete your cycle data?"), isPresented: $confirmDelete) {
            Button(tr("Delete"), role: .destructive) {
                store.eraseCycleData(); store.cycleLength = 28; CycleLog.shared.erase()
                CycleMoodTests.shared.erase(); SeverityLog.shared.erase(); PregTools.shared.erase()
                FertilitySigns.shared.erase(); PeriodProducts.shared.erase(); BirthControl.shared.erase(); PregnancyMode.shared.end()
                PregnancyLoss.shared.clear()
                // Fertility goal and partner-shared cycle code too; BirthControl and PeriodProducts erase cancel their
                // reminders ("bc-daily", "pp-…"), cancelled again here in case either was never opened this launch.
                UserDefaults.standard.set("WELLNESS", forKey: "cycleGoal")
                HerCycleCode.save(nil); Headache.entries = []
                WomenReminders.cancel(["bc-daily"] + PeriodProducts.all.map { "pp-\($0.id)" })
                status = "Your cycle data was deleted from this phone."
            }
            Button(tr("Cancel"), role: .cancel) {}
        } message: {
            T("This removes every period date, flow and symptom log, sign, headache log, prediction, pregnancy detail, birth control and period product setting, and their reminders, from this phone. It can't be undone. Download a copy first if you might want it. To stop what Partner Coaching shares, end Partner Coaching too.")
        }
    }

    private func line(_ emoji: String, _ title: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            D(emoji).font(.scaled(16))
            VStack(alignment: .leading, spacing: 2) {
                T(title).font(.hs(13, .semibold)).foregroundStyle(HS.text)
                T(body).font(.hs(12)).foregroundStyle(HS.textMuted)
            }
        }
        .padding(.vertical, 5)
    }
}

/// Android's BirthControlCycleNote: why the Cycle tab shows no ovulation or fertile days on her method, kindly, and
/// when to call a clinician.
struct BirthControlCycleNote: View {
    let note: String
    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                D("💊 " + tr(CycleModel.method.label)).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                T(note).font(.hs(12)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
