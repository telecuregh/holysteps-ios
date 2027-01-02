import Foundation
import SwiftUI

/// The editor and Home share the same choices. Subscription status never enters this decision.
enum HomeProgressVisibility {
    static func applicable(focus: Int, cycleAvailable: Bool) -> Set<HomeMetric> {
        var items: Set<HomeMetric> = [.wellness]
        let all = !(1...3).contains(focus)
        if all || focus == 1 { items.insert(.faith) }
        if all || focus == 2 { items.insert(.fitness) }
        if cycleAvailable && (all || focus == 3) { items.insert(.cycle) }
        return items
    }

    static func cycleAvailable(gender: String, lifeStage: String) -> Bool {
        gender == "female" && lifeStage != "POSTMENOPAUSE" && Consents.allowed(.cycle)
    }

    static func cycleDefault(store: AppStore) -> Bool {
        guard cycleAvailable(gender: store.gender, lifeStage: Profile.lifeStage),
              !CycleMode.pausesPredictions, let start = store.periodStarts.max(),
              start <= Date(), !CycleLogic.isStale(lastStart: start, length: store.cycleLength) else { return false }
        return true
    }
}

/// Do not infer permission from last week's entries, a previously unlocked tab, or an old backup.
enum HomeCycleStatus: Equatable {
    case hidden, locked, setup, day(Int)

    static func resolve(visible: Bool, locked: Bool, paused: Bool, day: Int?) -> Self {
        guard visible, !paused else { return .hidden }
        if locked { return .locked }
        guard let day, day > 0 else { return .setup }
        return .day(day)
    }

    var showsData: Bool {
        if case .day = self { return true }
        return false
    }
}

struct HomeProgress {
    struct Day: Identifiable, Equatable {
        let date: Date
        let steps: Int?
        let prayed: Bool
        let energy: Int?
        let cycleLogged: Bool
        var id: Date { date }
        var hasEntry: Bool { steps != nil || prayed || energy != nil || cycleLogged }
    }

    let faith: Bool
    let metrics: Set<HomeMetric>
    let cycle: HomeCycleStatus
    let week: [Day]
    let target: Int
    let resting: Bool

    static func days(now: Date, steps: [String: Int], prayed: Set<String>, energy: [String: Int],
                     cycleLogged: Set<String>) -> [Day] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        return (0..<7).reversed().compactMap { offset -> Day? in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let key = AppStore.dayKey(date)
            return Day(date: date, steps: steps[key].flatMap { $0 > 0 ? $0 : nil },
                       prayed: prayed.contains(key), energy: energy[key].flatMap { (1...5).contains($0) ? $0 : nil },
                       cycleLogged: cycleLogged.contains(key))
        }
    }

    var ordered: [HomeMetric] {
        [.fitness, .faith, .wellness, .cycle].filter { metrics.contains($0) && ($0 != .cycle || cycle != .hidden) }
    }

    var recorded: Bool { week.contains(where: \.hasEntry) }
    var today: Day? { week.last }
    var prayedDays: Int { week.filter(\.prayed).count }
    var stepRatio: Double? {
        guard !resting, target > 0, let steps = today?.steps else { return nil }
        return min(1, Double(steps) / Double(target))
    }
}

struct HomeProgressSection: View {
    let progress: HomeProgress
    let open: (HomeMetric) -> Void
    @Environment(\.dynamicTypeSize) private var type
    @State private var showWeek = false

    var body: some View {
        let items = progress.ordered
        let columns = type >= .xxLarge ? 1 : 2
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                layout {
                    T("Today’s progress").font(.custom("Fraunces-SemiBold", size: 22))
                        .foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                    if progress.recorded {
                        if !type.isAccessibilitySize { Spacer(minLength: 0) }
                        Button { showWeek = true } label: {
                            HStack(spacing: 6) {
                                T("Last 7 days").font(.hs(13, .semibold))
                                Image(systemName: "chevron.forward").font(.scaled(11, weight: .semibold))
                            }.foregroundStyle(HS.gold).frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("home-week")
                    }
                }.frame(minHeight: 44).padding(.horizontal, 2)
                VStack(spacing: 11) {
                    ForEach(Array(stride(from: 0, to: items.count, by: columns)), id: \.self) { index in
                        HStack(spacing: 11) {
                            ForEach(items[index..<min(index + columns, items.count)], id: \.self) { metric in
                                Button { open(metric) } label: {
                                    HomeMetricCard(metric: metric, progress: progress)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("home-progress-" + metric.rawValue)
                            }
                        }.fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.horizontal, 16)
            .sheet(isPresented: $showWeek) { HomeProgressWeek(progress: progress) }
        }
    }
}

private struct HomeMetricCard: View {
    let metric: HomeMetric
    let progress: HomeProgress
    @Environment(\.dynamicTypeSize) private var type

    private var tint: Color {
        switch metric {
        case .fitness: Color(hex: HS.isLight ? 0x00755E : 0x75DEBD)
        case .faith: Color(hex: HS.isLight ? 0x875207 : 0xFFDA92)
        case .wellness: Color(hex: HS.isLight ? 0x5647B5 : 0xBBB3FF)
        case .cycle: Color(hex: HS.isLight ? 0xAD3156 : 0xFFA8BA)
        }
    }

    private var copy: (title: String, value: String, caption: String) {
        switch metric {
        case .fitness:
            let label = tr("Fitness")
            if progress.resting {
                let caption = (progress.today?.steps).map { tr("{0} steps").replacingOccurrences(of: "{0}", with: $0.formatted()) }
                return (label, tr("Rest day"), caption ?? tr("Recovery today"))
            }
            guard let steps = progress.today?.steps else { return (label, tr("Steps"), tr("Start walking")) }
            let goal = tr("of {0} steps").replacingOccurrences(of: "{0}", with: progress.target.formatted())
            return (label, steps.formatted(), goal)
        case .faith:
            guard progress.faith else { return (tr("Mind"), tr("Pause"), tr("Take a moment")) }
            let caption = progress.prayedDays > 0
                ? tr("{0} of the last 7 days").replacingOccurrences(of: "{0}", with: progress.prayedDays.formatted())
                : tr("Take a moment")
            return (tr("Faith"), tr(progress.today?.prayed == true ? "Prayed" : "Pray"), caption)
        case .wellness:
            if let energy = progress.today?.energy {
                return (tr("Wellness"), energy.formatted(), tr("Energy at check-in"))
            }
            return (tr("Wellness"), tr("Check in"), tr("How do you feel?"))
        case .cycle:
            switch progress.cycle {
            case .locked: return (tr("Cycle"), tr("Private"), tr("Unlock in Cycle"))
            case .day(let n):
                return (tr("Cycle"), tr("Day {0}").replacingOccurrences(of: "{0}", with: n.formatted()),
                        tr(progress.today?.cycleLogged == true ? "Logged today" : "Log symptoms"))
            case .setup, .hidden: return (tr("Cycle"), tr("Set up"), tr("Add your last period"))
            }
        }
    }

    var body: some View {
        let content = copy
        let hasEnergy = metric == .wellness && progress.today?.energy != nil
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                D(content.title).font(.hs(14, .semibold)).foregroundStyle(tint)
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").font(.scaled(11, weight: .semibold))
                    .foregroundStyle(HS.textMuted).accessibilityHidden(true)
            }
            HStack(spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    D(content.value).font(.hs(25, .semibold)).tracking(-0.8).foregroundStyle(HS.text)
                    if hasEnergy { D("/ 5").font(.hs(17, .medium)).foregroundStyle(HS.textSecondary) }
                }.minimumScaleFactor(0.78)
                Spacer(minLength: 0)
                if !type.isAccessibilitySize {
                    art.frame(width: 41, height: 41).foregroundStyle(tint).accessibilityHidden(true)
                }
            }
            D(content.caption).font(.hs(13)).foregroundStyle(HS.textSecondary)
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 14).padding(.vertical, 13)
        .frame(maxWidth: .infinity, minHeight: 114, maxHeight: .infinity, alignment: .leading)
        .background {
            shape.fill(HS.isLight ? Color(hex: 0xFFFDF9) : HS.mode == .dark ? Color(hex: 0x1B2220) : HS.cardFill)
            shape.fill(RadialGradient(colors: [tint.opacity(0.075), .clear], center: .topTrailing, startRadius: 0, endRadius: 135))
        }
        .overlay(shape.strokeBorder(HS.text.opacity(0.1)))
        .contentShape(shape)
        .accessibilityElement(children: .combine)
        .privacySensitive()
    }

    @ViewBuilder private var art: some View {
        switch metric {
        case .fitness:
            if progress.resting {
                Image(systemName: "leaf").font(.scaled(28))
            } else if let ratio = progress.stepRatio {
                ZStack {
                    Circle().inset(by: 2).stroke(tint.opacity(0.24), lineWidth: 4)
                    Circle().inset(by: 2).trim(from: 0, to: ratio)
                        .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "shoeprints.fill").font(.scaled(16))
                }
            } else {
                Image(systemName: "shoeprints.fill").font(.scaled(27))
            }
        case .faith:
            Image(systemName: progress.faith ? "book" : "leaf").font(.scaled(31, weight: .light))
        case .wellness:
            ZStack(alignment: .bottom) {
                ForEach(-2...2, id: \.self) { petal in
                    HomeLotusPetal().stroke(tint, lineWidth: 1.5)
                        .frame(width: 14, height: 31 - CGFloat(abs(petal)) * 4)
                        .rotationEffect(.degrees(Double(petal) * 33), anchor: .bottom)
                }
            }.padding(.bottom, 3)
        case .cycle:
            if progress.cycle == .locked {
                Image(systemName: "lock").font(.scaled(28))
            } else {
                ZStack {
                    ForEach(0..<10) { i in
                        Ellipse().fill(tint.opacity(0.24 + Double(i) * 0.055)).frame(width: 10, height: 18)
                            .offset(y: -10).rotationEffect(.degrees(Double(i * 36)))
                    }
                    Circle().fill(HS.isLight ? .white : HS.cardFill).frame(width: 11, height: 11)
                    Circle().fill(tint).frame(width: 7, height: 7)
                }
            }
        }
    }
}

private struct HomeLotusPetal: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.midX, y: rect.maxY))
            p.addQuadCurve(to: CGPoint(x: rect.midX, y: 0), control: CGPoint(x: -rect.midX, y: rect.midY))
            p.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control: CGPoint(x: rect.maxX + rect.midX, y: rect.midY))
        }
    }
}

/// A private, rolling history of the metrics on Home. Never reuse the faith recap or its sharing controls here.
struct HomeProgressWeek: View {
    let progress: HomeProgress
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        HSSheet(title: tr("Last 7 days")) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(progress.week.reversed()) { day in
                        GlassCard {
                            VStack(alignment: .leading, spacing: 8) {
                                D(day.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day().locale(I18n.shared.locale)))
                                    .font(.hs(15, .semibold)).foregroundStyle(HS.text)
                                if let steps = day.steps {
                                    Label(tr("{0} steps").replacingOccurrences(of: "{0}", with: steps.formatted()), systemImage: "shoeprints.fill")
                                }
                                if day.prayed { Label(tr("Prayed"), systemImage: "book") }
                                if let energy = day.energy { Label(tr("Energy") + " \(energy)/5", systemImage: "heart") }
                                if day.cycleLogged { Label(tr("Cycle") + " · " + tr("Logged"), systemImage: "camera.macro") }
                                if !day.hasEntry { T("No entries") }
                            }
                            .font(.hs(14)).foregroundStyle(HS.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }.padding(16)
            }
            .privacySensitive()
            .opacity(scenePhase == .active ? 1 : 0)
        }
    }
}
