import SwiftUI

// Step milestones on screen (STEP-MILESTONES-CONTRACT.md): the ladder on the Fitness tab, the study card (from a
// tapped notification or a ladder row) and the settings sheet (milestones on or off, and the walk-after-meals tip).
// Nothing here opens by itself: the card and the sheet open only when tapped.

private typealias SM = StepMilestones

/// The Fitness tab's ladder: one row per milestone this person qualifies for, checked once reached today.
struct StepMilestoneLadderCard: View {
    @ObservedObject private var steps = StepsModel.shared
    @SealedStorage(StepMilestones.onKey) private var on = true
    @State private var open: String?
    @State private var settings = false

    var body: some View {
        if on {
            GlassCard(padding: 14) { content }
                .sheet(item: Binding(get: { open.map(CardID.init) }, set: { open = $0?.id })) { c in
                    NavigationStack { StepStudyCard(id: c.id) }
                }
                .sheet(isPresented: $settings) { StepMilestoneSettingsSheet() }
        }
    }

    private struct CardID: Identifiable { let id: String }

    private var content: some View {
        let person = SM.currentPerson
        let rows = SM.ladder(for: person)
        return VStack(alignment: .leading, spacing: 10) {
            T(SM.ladderTitle).font(.hs(15, .semibold)).foregroundStyle(HS.text)
            ForEach(rows) { m in row(m, person: person) }
            if !person.teen && person.age == nil { unknownAgeRow }
            Button { settings = true } label: {
                D(tr(SM.turnOff)).font(.hs(12, .semibold)).foregroundStyle(HS.gold)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("milestonesTurnOff")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func subtitle(_ m: StepMilestones.Milestone, age: Int?) -> String? {
        if m.id == "mAge" { return tr(SM.rangeForAge).replacingOccurrences(of: "{0}", with: SM.range(age: age)) }
        return m.ref.map { tr($0) }
    }

    @ViewBuilder
    private func row(_ m: StepMilestones.Milestone, person: StepMilestones.Person) -> some View {
        let reached = steps.today >= m.steps
        let line = HStack(spacing: 10) {
            Image(systemName: reached ? "checkmark.circle.fill" : "circle")
                .font(.scaled(16)).foregroundStyle(reached ? HS.gold : HS.textMuted)
                .accessibilityLabel(tr(reached ? "Reached today" : "Not yet"))
            VStack(alignment: .leading, spacing: 2) {
                D(tr(SM.cardTitleTemplate).replacingOccurrences(of: "{0}", with: m.steps.formatted(.number.locale(Locale(identifier: "en_US")))))
                    .font(.hs(14, .semibold)).foregroundStyle(HS.text)
                if let s = subtitle(m, age: person.age) { D(s).font(.hs(11)).foregroundStyle(HS.textMuted) }
            }
            Spacer(minLength: 0)
            if !person.teen { Image(systemName: "chevron.right").font(.scaled(11)).foregroundStyle(HS.textMuted) }
        }
        if person.teen {
            line
        } else {
            Button { open = m.id } label: { line.contentShape(Rectangle()) }.buttonStyle(.plain)
        }
    }

    /// No birth year on this phone: the age row shows both ranges and isn't checked.
    private var unknownAgeRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "circle.dashed").font(.scaled(16)).foregroundStyle(HS.textMuted)
            VStack(alignment: .leading, spacing: 2) {
                D(tr(SM.unknownAgeRange)).font(.hs(13, .semibold)).foregroundStyle(HS.text)
                D(tr(SM.mAge(olderThan60: false).ref ?? "")).font(.hs(11)).foregroundStyle(HS.textMuted)
            }
            Spacer(minLength: 0)
        }
    }
}

/// The study card: "<n> steps", when it was reached, what the research found, the citation and the footer.
/// [id] is a milestone ("m4000", its main message) or one of its messages ("m4000.mood").
struct StepStudyCard: View {
    let id: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        let person = SM.currentPerson
        let pick = person.teen ? nil : SM.card(id, person: person)
        return ZStack {
            HSBackground()
            ScrollView {
                if let pick { content(pick, age: person.age).padding(20) }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(tr("Close")) { dismiss() } }
        }
    }

    private var weekly: Bool { id.hasPrefix(SM.m8200avg.id) }

    private func heading(_ m: StepMilestones.Milestone) -> String {
        if weekly { return tr(SM.weeklyTitle) }
        return tr(SM.cardTitleTemplate).replacingOccurrences(of: "{0}", with: m.steps.formatted(.number.locale(Locale(identifier: "en_US"))))
    }

    private func reachedLine(_ m: StepMilestones.Milestone) -> String {
        let s = SM.load()
        guard s.day == AppStore.dayKey(), let t = s.reached[m.id] else { return tr(SM.notReached) }
        let time = Date(timeIntervalSince1970: t).formatted(.dateTime.hour().minute().locale(I18n.shared.locale))
        return tr(SM.reachedAt).replacingOccurrences(of: "{0}", with: time)
    }

    private func content(_ p: StepMilestones.Pick, age: Int?) -> some View {
        let main = p.message.key.hasSuffix(".main")
        let mood = p.message.kind == .mood
        return VStack(alignment: .leading, spacing: 14) {
            D(heading(p.milestone)).font(.hs(26)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
            if !weekly { D(reachedLine(p.milestone)).font(.hs(13)).foregroundStyle(HS.textMuted) }
            GlassCard(padding: 14) { findings(p, age: age) }
            source(p.message.citation, link: p.message.link)
            if main && p.milestone.id == "m4000" { source(SM.bizzozeroCitation, link: SM.bizzozeroLink) }
            if mood { source(SM.xuCitation, link: SM.xuLink) }
            D(tr(SM.footer)).font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func findings(_ p: StepMilestones.Pick, age: Int?) -> some View {
        let main = p.message.key.hasSuffix(".main")
        let list = p.milestone.id == "m7000" && p.message.kind != .mood
        return VStack(alignment: .leading, spacing: 8) {
            T(SM.researchHeader).font(.hs(15, .semibold)).foregroundStyle(HS.text)
            if list {
                D(tr(SM.m7000ListHeader)).font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                ForEach(SM.m7000List, id: \.self) { line in bullet(tr(line)) }
            } else {
                bullet(SM.findingText(p.message, age: age))
            }
            if main { ForEach(p.milestone.extras, id: \.self) { line in bullet(tr(line)) } }
            if p.message.kind == .mood { bullet(tr(SM.xuLine)) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bullet(_ s: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("•").font(.hs(13)).foregroundStyle(HS.gold)
            D(s).font(.hs(13)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func source(_ citation: String?, link: String?) -> some View {
        if let citation {
            VStack(alignment: .leading, spacing: 4) {
                D(citation).font(.hs(11)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                if let link, let url = URL(string: link) {
                    Button { openURL(url) } label: { D(tr(SM.readStudy)).font(.hs(12, .semibold)).foregroundStyle(HS.gold) }
                        .buttonStyle(.plain)
                }
            }
        }
    }
}

/// The nature-walk tip on an outdoor walk's summary (ADDENDUM 1: shown, never pushed). Everyone, Teen Mode included.
struct NatureWalkTip: View {
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "leaf").font(.scaled(14)).foregroundStyle(HS.gold).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                D(tr(SM.natureTip)).font(.hs(12)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
                D(SM.natureCitation).font(.hs(10)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(HS.gold.opacity(0.08)))
    }
}

/// Settings: milestones on or off, and the optional walk-after-meals reminders at the times picked.
struct StepMilestoneSettingsSheet: View {
    @SealedStorage(StepMilestones.onKey) private var on = true
    @State private var mealOn = MealWalk.on
    @State private var times = MealWalk.times
    @State private var pick = Calendar.current.date(bySettingHour: 12, minute: 30, second: 0, of: Date()) ?? Date()

    var body: some View {
        HSSheet(title: tr(SM.ladderTitle)) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    milestones
                    Divider()
                    mealWalk
                }
                .padding(20)
            }
        }
    }

    private var milestones: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(tr(SM.ladderTitle), isOn: $on).foregroundStyle(HS.text).tint(HS.gold)
                .accessibilityIdentifier("milestonesToggle")
            D(tr(TeenProfile.isTeen ? SM.settingsAboutTeen : SM.settingsAbout)).font(.hs(12)).foregroundStyle(HS.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var mealWalk: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(tr(MealWalk.title), isOn: $mealOn).foregroundStyle(HS.text).tint(HS.gold)
                .onChange(of: mealOn) { _, v in MealWalk.set(on: v, times: times) }
            D(tr(MealWalk.tip)).font(.hs(13)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
            D(MealWalk.citation).font(.hs(11)).foregroundStyle(HS.textMuted)
            D(tr(MealWalk.about)).font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
            if mealOn { timeList }
        }
    }

    private var timeList: some View {
        VStack(alignment: .leading, spacing: 8) {
            D(tr(MealWalk.timesHeader)).font(.hs(13, .semibold)).foregroundStyle(HS.text)
            ForEach(times, id: \.self) { m in timeRow(m) }
            if times.count < MealWalk.maxTimes {
                HStack {
                    DatePicker("", selection: $pick, displayedComponents: .hourAndMinute).labelsHidden()
                    Button { add() } label: { D(tr(MealWalk.addTime)).font(.hs(13, .semibold)).foregroundStyle(HS.gold) }
                        .buttonStyle(.plain)
                }
            }
        }
    }

    private func timeRow(_ m: Int) -> some View {
        let date = Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
        return HStack {
            D(date.formatted(.dateTime.hour().minute().locale(I18n.shared.locale))).font(.hs(14)).foregroundStyle(HS.text)
            Spacer()
            Button { remove(m) } label: { T("Remove").font(.hs(13)).foregroundStyle(HS.gold) }.buttonStyle(.plain)
        }
    }

    private func add() {
        let c = Calendar.current.dateComponents([.hour, .minute], from: pick)
        let m = (c.hour ?? 12) * 60 + (c.minute ?? 30)
        times = Array(Set(times + [m])).sorted()
        MealWalk.set(on: mealOn, times: times)
    }

    private func remove(_ m: Int) {
        times.removeAll { $0 == m }
        MealWalk.set(on: mealOn, times: times)
    }
}
