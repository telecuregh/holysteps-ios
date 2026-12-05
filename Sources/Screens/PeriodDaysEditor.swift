import SwiftUI

/// "Period days", as Flo's "Edit period dates" and Clue's calendar work: a month calendar (Sunday first) from this
/// month back two years, where she taps each day she bled. Logged days are filled rose, the predicted next period has a
/// dashed outline, today is ringed and future days can't be tapped. Tapping the first day of a new period marks the days
/// after it up to her usual period length (never after today), and she can tap any of them off again. A small flow
/// chooser sets the selected day's flow (Medium unless she picks another). Periods logged earlier by their first day only
/// show lighter, start plus her period length; tapping one of their days turns that period into its days. Nothing is
/// written until Save; leaving with changes asks first. The rules for what counts as a period are in PeriodDays.swift.
struct PeriodDaysEditor: View {
    let cycleLength: Int
    /// Off while predictions are paused (pregnancy, after a birth or a loss).
    let showPredictions: Bool
    let onSave: (_ days: [String: String], _ legacy: [Date], _ confirmed: Set<String>) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: PeriodDays.Draft
    /// What the editor opened with, to tell whether anything changed.
    @State private var original: PeriodDays.Draft
    @State private var selected: Date
    @State private var askSave = false
    /// "Is this a new period?" for this day, before it is marked.
    @State private var asking: Asking?
    /// A period logged earlier by its first day, long-pressed for "Remove this period".
    @State private var removing: Date?

    struct Asking: Identifiable {
        let day: Date
        let daysAfter: Int
        let start: Date
        var id: Date { day }
    }

    /// [premark]: today is marked when the editor opens (she isn't on her period yet), so logging today is one tap: Save.
    init(days: [String: String], legacy: [Date], confirmed: Set<String> = [], periodLength: Int, cycleLength: Int, premark: Bool,
         showPredictions: Bool, onSave: @escaping (_ days: [String: String], _ legacy: [Date], _ confirmed: Set<String>) -> Void) {
        let today = Calendar.current.startOfDay(for: Date())
        var d = PeriodDays.Draft(days: days, legacy: legacy, periodLength: periodLength, today: today, confirmed: confirmed)
        let k = PeriodDays.key(today)
        var ask: Asking?
        if premark, d.days[k] == nil, d.legacyShown[k] == nil {
            // Today would quietly join a period that started a few days ago: ask first instead of marking it.
            if let q = d.newPeriodQuestion(today) { ask = Asking(day: today, daysAfter: q.daysAfter, start: q.start) }
            else { d.tap(today, flow: PeriodDays.defaultFlow) }
        }
        _draft = State(initialValue: d)
        _original = State(initialValue: d)
        _asking = State(initialValue: ask)
        _selected = State(initialValue: today)
        self.cycleLength = cycleLength
        self.showPredictions = showPredictions
        self.onSave = onSave
    }

    static let rose = Color(hex: 0xF43F5E)
    /// The chooser's words: "Light", "Heavy" alone mean other things elsewhere in the app's Spanish.
    static let flowLabels = ["spotting": "Spotting", "light": "Light flow", "medium": "Medium flow", "heavy": "Heavy flow", "very heavy": "Very heavy flow"]

    private static var gregorian: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    private var today: Date { draft.today }
    private var changed: Bool { draft.days != original.days || draft.legacy != original.legacy }

    var body: some View {
        let marks = Marks(draft: draft, cycleLength: cycleLength, showPredictions: showPredictions)
        NavigationStack {
            VStack(spacing: 0) {
                header(marks)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        ForEach(0...24, id: \.self) { back in month(back, marks) }
                    }
                    .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 20)
                }
                bottomBar
            }
            .background(HS.solidSurface.ignoresSafeArea())
            .navigationTitle(D(tr("Period days")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(HS.solidSurface, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .presentationBackground(HS.solidSurface)
        .alert(tr("Save your changes?"), isPresented: $askSave) {
            Button(tr("Save")) { save() }
            Button(tr("Discard"), role: .destructive) { dismiss() }
        }
        .alert(tr("Is this a new period?"), isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { a in
            Button(tr("Yes, a new period")) { draft.tap(a.day, flow: PeriodDays.defaultFlow, newPeriod: true); asking = nil }
            Button(tr("No, day \(a.daysAfter + 1) of that one")) { draft.tap(a.day, flow: PeriodDays.defaultFlow); asking = nil }
            Button(tr("Cancel"), role: .cancel) { asking = nil }
        } message: { a in
            Text(tr("It's \(a.daysAfter) days after the period that started \(Self.shortDate(a.start))."))
        }
        .alert(tr("Remove this period?"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { start in
            Button(tr("Remove"), role: .destructive) { draft.removeLegacy(start); removing = nil }
            Button(tr("Cancel"), role: .cancel) { removing = nil }
        } message: { _ in
            Text(tr("It was logged earlier by its first day. It's removed when you tap Save."))
        }
    }

    static func shortDate(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day().locale(I18n.shared.locale)) }

    // MARK: Actions

    private func tapped(_ d: Date) {
        guard d <= today else { return }
        selected = d
        let k = PeriodDays.key(d)
        if draft.days[k] == nil, draft.legacyShown[k] == nil, let q = draft.newPeriodQuestion(d) {
            asking = Asking(day: d, daysAfter: q.daysAfter, start: q.start)
            return
        }
        draft.tap(d, flow: PeriodDays.defaultFlow)
    }

    private func cancel() {
        if changed { askSave = true } else { dismiss() }
    }

    private func save() {
        onSave(draft.days, draft.legacy, draft.confirmed)
        dismiss()
    }

    // MARK: What each day shows

    private struct Marks {
        let legacyShown: Set<String>
        let predicted: Set<String>

        init(draft: PeriodDays.Draft, cycleLength: Int, showPredictions: Bool) {
            legacyShown = Set(draft.legacyShown.keys)
            var p = Set<String>()
            let starts = draft.starts
            if showPredictions, let last = starts.last {
                let length = CycleLogic.predictedLength(starts, fallback: cycleLength)
                let periodLength = PeriodDays.learnedPeriodLength(PeriodDays.periods(draft.days), fallback: draft.periodLength, today: draft.today)
                let next = CycleLogic.predict(lastStart: last, length: length, periodLength: periodLength, today: draft.today).nextPeriod
                for i in 0..<max(1, periodLength) { p.insert(PeriodDays.key(CycleLogic.plus(next, i))) }
            }
            predicted = p
        }
    }

    // MARK: Header

    private func header(_ m: Marks) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            T("Tap each day you bled. Nothing is saved until you tap Save.").font(.hs(13)).foregroundStyle(HS.textSecondary)
            if !m.legacyShown.isEmpty {
                T("Lighter days are periods you logged earlier by their first day. Tap one to mark that period day by day.")
                    .font(.hs(12)).foregroundStyle(HS.textMuted)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 6) {
                legendItem("Period") { Circle().fill(Self.rose) }
                legendItem("Spotting") {
                    ZStack {
                        Circle().strokeBorder(HS.textMuted.opacity(0.4), lineWidth: 1)
                        Circle().fill(Self.rose).frame(width: 5, height: 5)
                    }
                }
                if !m.legacyShown.isEmpty { legendItem("Logged earlier") { Circle().fill(Self.rose.opacity(0.3)) } }
                if showPredictions {
                    legendItem("Predicted") { Circle().strokeBorder(Self.rose.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])) }
                }
                legendItem("Today") { Circle().strokeBorder(HS.text.opacity(0.75), lineWidth: 1.5) }
            }
            HStack(spacing: 4) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, s in
                    D(s).font(.hs(11, .semibold)).foregroundStyle(HS.textMuted).frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 4)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(HS.goldEdge.opacity(0.2)).frame(height: 1) }
    }

    private func legendItem<S: View>(_ label: String, @ViewBuilder swatch: () -> S) -> some View {
        HStack(spacing: 6) {
            swatch().frame(width: 14, height: 14)
            T(label).font(.hs(11)).foregroundStyle(HS.textSecondary).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    /// Sunday first, the way US calendars are laid out; the letters follow the app's language.
    private var weekdaySymbols: [String] {
        var c = Calendar(identifier: .gregorian)
        c.locale = I18n.shared.locale
        return c.veryShortStandaloneWeekdaySymbols
    }

    // MARK: Months

    private func monthStart(_ back: Int) -> Date {
        let c = Self.gregorian
        let first = c.date(from: c.dateComponents([.year, .month], from: today)) ?? today
        return c.date(byAdding: .month, value: -back, to: first) ?? first
    }

    private func monthTitle(_ first: Date) -> String {
        let s = first.formatted(.dateTime.month(.wide).year().locale(I18n.shared.locale))
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    private func month(_ back: Int, _ m: Marks) -> some View {
        let c = Self.gregorian
        let first = monthStart(back)
        let count = c.range(of: .day, in: .month, for: first)?.count ?? 30
        let lead = max(0, c.component(.weekday, from: first) - 1)
        return VStack(alignment: .leading, spacing: 8) {
            D(monthTitle(first)).font(.hs(16, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                ForEach(0..<(lead + count), id: \.self) { i in
                    if i < lead {
                        Color.clear.frame(height: 44)
                    } else {
                        dayCell(c.date(byAdding: .day, value: i - lead, to: first) ?? first, m)
                    }
                }
            }
        }
    }

    private func dayCell(_ d: Date, _ m: Marks) -> some View {
        let k = PeriodDays.key(d)
        let future = d > today
        let flow = draft.days[k]
        let bleeding = PeriodDays.isBleeding(flow)
        let spotting = flow == "spotting"
        let earlier = flow == nil && m.legacyShown.contains(k)
        let predicted = flow == nil && !earlier && m.predicted.contains(k)
        let isToday = k == PeriodDays.key(today)
        let isSelected = k == PeriodDays.key(selected)
        var says = [d.formatted(.dateTime.weekday(.wide).month(.wide).day().locale(I18n.shared.locale))]
        if bleeding, let f = flow { says.append(tr(Self.flowLabels[f] ?? "Period")) }
        else if spotting { says.append(tr("Spotting")) }
        else if earlier { says.append(tr("Logged earlier")) }
        else if predicted { says.append(tr("Predicted")) }
        if isToday { says.append(tr("Today")) }
        return ZStack {
                if bleeding {
                    Circle().fill(Self.rose).frame(width: 34, height: 34)
                } else if earlier {
                    Circle().fill(Self.rose.opacity(0.3)).frame(width: 34, height: 34)
                } else if predicted {
                    Circle().strokeBorder(Self.rose.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])).frame(width: 34, height: 34)
                }
                if isSelected {
                    Circle().strokeBorder(HS.goldEdge, lineWidth: 2).frame(width: 41, height: 41)
                } else if isToday {
                    Circle().strokeBorder(HS.text.opacity(0.75), lineWidth: 1.5).frame(width: 41, height: 41)
                }
                VStack(spacing: 1) {
                    D("\(Self.gregorian.component(.day, from: d))")
                        .font(.hs(14, isToday ? .bold : .regular))
                        .foregroundStyle(bleeding ? Color.white : future ? HS.textMuted.opacity(0.45) : HS.text)
                    if spotting { Circle().fill(Self.rose).frame(width: 5, height: 5) }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
            .onTapGesture { if !future { tapped(d) } }
            // A period logged earlier by its first day: long-press to remove it (asks first).
            .onLongPressGesture(minimumDuration: 0.5) { if earlier, let s = draft.legacyShown[k] { removing = s } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(says.joined(separator: ", "))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { if !future { tapped(d) } }
            .accessibilityAction(named: Text(tr("Remove this period"))) { if earlier, let s = draft.legacyShown[k] { removing = s } }
    }

    // MARK: Flow and Save

    @ViewBuilder private var bottomBar: some View {
        let current = draft.days[PeriodDays.key(selected)]
        let day = selected.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().locale(I18n.shared.locale))
        VStack(alignment: .leading, spacing: 10) {
            D(tr("Flow on \(day)")).font(.hs(13, .semibold)).foregroundStyle(HS.text)
            HStack(spacing: 6) {
                ForEach(PeriodDays.flows, id: \.self) { f in
                    let on = current == f
                    Button { draft.setFlow(f, on: selected) } label: {
                        VStack(spacing: 3) {
                            drops(f)
                            T(Self.flowLabels[f] ?? f)
                                .font(.hs(11, on ? .semibold : .regular)).foregroundStyle(on ? HS.text : HS.textSecondary)
                                .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, minHeight: 50).padding(.vertical, 4).padding(.horizontal, 2)
                        .background(RoundedRectangle(cornerRadius: 12).fill(on ? HS.goldButton.opacity(0.22) : HS.cardFill))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on ? HS.goldEdge : HS.goldEdge.opacity(0.22), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            if current == nil {
                T("Not marked. Pick a flow to mark it.").font(.hs(11)).foregroundStyle(HS.textMuted)
            } else if current == "spotting" {
                T("Spotting isn't counted as a period day.").font(.hs(11)).foregroundStyle(HS.textMuted)
            }
            HStack(spacing: 12) {
                Button { cancel() } label: {
                    T("Cancel").font(.hs(16, .semibold)).foregroundStyle(HS.text)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .overlay(Capsule().strokeBorder(HS.goldEdge.opacity(0.55), lineWidth: 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                Button { save() } label: {
                    T("Save").font(.hs(16, .semibold)).foregroundStyle(HS.onGold)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(GoldSatin(shape: Capsule()))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 8)
        .background(HS.solidSurface)
        .overlay(alignment: .top) { Rectangle().fill(HS.goldEdge.opacity(0.2)).frame(height: 1) }
    }

    /// One outlined drop for spotting, then one, two and three drops.
    private func drops(_ f: String) -> some View {
        let n = max(1, PeriodDays.flows.firstIndex(of: f) ?? 1)
        return HStack(spacing: 1) {
            ForEach(0..<n, id: \.self) { _ in
                Image(systemName: f == "spotting" ? "drop" : "drop.fill").font(.system(size: 10))
            }
        }
        .foregroundStyle(Self.rose)
        .accessibilityHidden(true)
    }
}
