import SwiftUI

/// Photographs are decorative. Controls and readings stay in native views.
struct SignaturePhoto: View {
    let name: String
    var body: some View {
        GeometryReader { g in
            ZStack {
                Image(uiImage: UIImage(named: "prem_" + name + ".jpg") ?? UIImage())
                    .resizable().scaledToFill()
                    .frame(width: g.size.width, height: g.size.height, alignment: .trailing).clipped()
                LinearGradient(colors: [.black.opacity(0.76), .black.opacity(0.43), .clear], startPoint: .leading, endPoint: .trailing)
                LinearGradient(stops: [.init(color: .black.opacity(0.44), location: 0), .init(color: .clear, location: 0.36), .init(color: .clear, location: 0.62), .init(color: HS.bgTop, location: 1)], startPoint: .top, endPoint: .bottom)
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct SignatureBanner<Content: View>: View {
    let name: String
    @ViewBuilder var content: Content
    @Environment(\.horizontalSizeClass) private var size
    var body: some View {
        content.frame(maxWidth: .infinity, minHeight: size == .regular ? 304 : 214, alignment: .bottomLeading)
            .padding(.top, 54).padding(.horizontal, 20).padding(.bottom, 22)
            .background(SignaturePhoto(name: name))
    }
}

struct SignatureAction: View {
    let label: String
    let symbol: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                T(label).font(.hs(14,.semibold))
                Image(systemName: "arrow.right")
            }.padding(.horizontal, 18).frame(minHeight: 46)
                .foregroundStyle(HS.onGold).background(GoldSatin(shape: Capsule()))
        }.buttonStyle(.plain)
    }
}

struct SignatureTile: View {
    let art: String
    let label: String
    let detail: String
    let symbol: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Label(tr(label), systemImage: symbol).font(.hs(14,.semibold))
                D(detail).font(.system(size: 20, weight: .medium, design: .serif).italic())
                    .lineLimit(3).multilineTextAlignment(.leading)
                    .padding(.trailing, 65)
            }.foregroundStyle(Color.white).shadow(color: .black, radius: 4)
                .padding(17).frame(maxWidth: .infinity, minHeight: 135, alignment: .leading)
                .background(SignaturePhoto(name: art))
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "arrow.up.right").foregroundStyle(.white).frame(width: 34,height: 34)
                        .background(.black.opacity(0.55),in: Circle()).padding(12)
                }
                .clipShape(RoundedRectangle(cornerRadius: 22,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.13)))
        }.buttonStyle(.plain)
    }
}

struct SignatureSummary: View {
    let goal: Int
    let recap: () -> Void
    @ObservedObject private var steps = StepsModel.shared
    @ObservedObject private var wear = WearableModel.shared
    @ObservedObject private var account = AccountStore.shared
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.dynamicTypeSize) private var type
    private var activity: some View {
        Button(action: recap) {
            GlassCard {
                HStack {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(tr("Steps"), systemImage: "shoeprints.fill").font(.hs(14,.semibold))
                        D(steps.today.formatted()).font(.system(size: 29, weight: .medium, design: .serif))
                        if goal > 0 { D("/ " + goal.formatted()).font(.hs(13)).foregroundStyle(HS.textMuted) }
                    }
                    Spacer(minLength: 0)
                    if goal > 0 {
                        let ratio = min(1.0, Double(steps.today) / Double(goal))
                        ZStack {
                            Circle().stroke(.white.opacity(0.12),lineWidth: 7)
                            Circle().trim(from: 0,to: CGFloat(ratio))
                                .stroke(AngularGradient(colors: [HS.gold, Color(hex:0xBA7538),HS.gold], center: .center), style: StrokeStyle(lineWidth: 7,lineCap: .round)).rotationEffect(.degrees(-90))
                            D(ratio.formatted(.percent.precision(.fractionLength(0)))).font(.hs(14,.semibold))
                        }.frame(width: 60,height: 60)
                    }
                }
            }
        }.buttonStyle(.plain)
    }
    var body: some View { activity.foregroundStyle(HS.text) }
}

struct WeeklyPatterns: View {
    @ObservedObject private var steps = StepsModel.shared
    @ObservedObject private var wear = WearableModel.shared
    @ObservedObject private var account = AccountStore.shared
    @State private var pulse: [String:Int] = [:]
    @State private var loadedFor = ""
    @Environment(\.dynamicTypeSize) private var type
    private var allowed: Bool { wear.on && account.canUse(.wearableInsights) }
    private var source: String { (account.uid ?? "") + AppStore.dayKey() + String(allowed) + String(wear.lastSync?.timeIntervalSince1970 ?? 0) }
    private func panel(_ sleep: Bool) -> some View {
        let history = sleep ? steps.sleepByDay : (allowed && loadedFor == source ? pulse : [:])
        let now = Date()
        let samples: [Int?] = (-6...0).map { n in
            guard let day = Calendar.current.date(byAdding:.day,value:n,to:now),
                  let value = history[AppStore.dayKey(day)], value >= (sleep ? 60 : 1) else { return nil }
            return value
        }
        let recorded = samples.compactMap { $0 }
        let mean = Int((Double(recorded.reduce(0,+))/Double(max(1,recorded.count))).rounded())
        let shown = sleep ? String(format:"%d h %02d m",mean/60,mean%60) : String(mean) + " bpm"
        let tint = Color(hex:sleep ? 0x9DE0CB : 0xFFA582)
        return VStack(alignment:.leading,spacing:7) {
            Label(tr(sleep ? "Sleep" : "Resting heart rate"),systemImage:sleep ? "moon" : "heart")
                .font(.hs(12,.semibold)).foregroundStyle(HS.textSecondary).frame(minHeight:30,alignment:.top)
            D(recorded.isEmpty ? tr("No readings") : shown).font(.hs(16,.semibold)).foregroundStyle(HS.text)
            PatternLine(values:samples,tint:tint)
            D((recorded.isEmpty ? tr("Last 7 days") : tr("Avg") + " · " + String(recorded.count) + "/7 " + tr("days")))
                .font(.hs(11)).foregroundStyle(HS.textSecondary)
        }.frame(maxWidth:.infinity,alignment:.leading).padding(12)
            .background(LinearGradient(colors:[Color(hex:0x1D3029),Color(hex:0x0B1512)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:21))
            .overlay(RoundedRectangle(cornerRadius:21).stroke(.white.opacity(0.14)))
            .accessibilityElement(children:.combine)
    }
    var body: some View {
        Group {
            if type.isAccessibilitySize { VStack(spacing:10) { panel(true);panel(false) } }
            else { HStack(alignment:.top,spacing:10) { panel(true);panel(false) } }
        }.task(id:source) {
            let key = source
            pulse = [:]
            guard allowed else { return }
            let values = await wear.restingWeek()
            guard !Task.isCancelled, allowed, source == key else { return }
            pulse = values
            loadedFor = key
        }
    }
}

struct SignaturePetals: View {
    var body: some View {
        ZStack {
            ForEach(0..<10,id: \.self) { i in
                Ellipse().fill(LinearGradient(colors: [.pink.opacity(0.23), .clear],startPoint:.top,endPoint:.bottom))
                    .overlay(Ellipse().stroke(.pink.opacity(0.23))).frame(width:44,height:78)
                    .offset(y:-40).rotationEffect(.degrees(Double(i)*36))
            }
        }.accessibilityHidden(true)
    }
}

private struct PatternLine: View {
    let values: [Int?]
    let tint: Color
    var body: some View {
        let recorded = values.compactMap { $0 }
        if let low = recorded.min(), let high = recorded.max() {
            Canvas { context, size in
                var line = Path()
                var connected = false
                for (i, sample) in values.enumerated() {
                    guard let m = sample else { connected = false; continue }
                    let fraction = high == low ? 0.5 : CGFloat(m - low) / CGFloat(high - low)
                    let x = 3 + CGFloat(i) * (size.width - 6) / 6
                    let y = 3 + (1 - fraction) * (size.height - 6)
                    let point = CGPoint(x: x, y: y)
                    if connected { line.addLine(to: point) } else { line.move(to: point) }
                    connected = true
                    context.fill(Path(ellipseIn: CGRect(x: x - 2, y: y - 2, width: 4, height: 4)), with: .color(tint))
                }
                context.stroke(line, with: .color(tint), lineWidth: 2)
            }.frame(height: 26).accessibilityHidden(true)
        } else {
            Canvas { context,size in
                var line = Path()
                line.move(to:CGPoint(x:3,y:13))
                line.addLine(to:CGPoint(x:max(3,size.width-3),y:13))
                context.stroke(line,with:.color(tint.opacity(0.55)),style:StrokeStyle(lineWidth:1.5,dash:[4,5]))
            }.frame(height:26).accessibilityHidden(true)
        }
    }
}

/// Only recorded activity marks a day. This is separate from the step goal and rest days.
struct SignatureTrainingWeek: View {
    @ObservedObject private var log = CoachLog.shared
    @ObservedObject private var walks = WalkStore.shared
    var body: some View {
        let dates = (-6...0).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: Date()) }
        let walked = Set(walks.walks.map { AppStore.dayKey($0.start) })
        let days = dates.map { date -> HomeWeekChart.Day in
            let key = AppStore.dayKey(date)
            let logged = walked.contains(key) || log.days[key] != nil
            return HomeWeekChart.Day(key:key, date:date, steps:logged ? 1 : 0, showedUp:logged)
        }
        DatedWeek(days:days,goal:1,target:1,locale:I18n.shared.locale,training:true)
    }
}
