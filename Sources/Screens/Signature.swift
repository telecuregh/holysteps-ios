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
    let sleep: () -> Void
    let devices: () -> Void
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
    private var stats: some View {
        let m = steps.sleepLastNight
        let pulse = wear.on && account.canUse(.wearableInsights) ? wear.restingHR : nil
        return HStack(spacing: 10) {
            if let m, m > 0 { reading("Sleep",symbol:"moon",value:String(format:"%d h %02d m",m/60,m%60), action:sleep) }
            if let pulse, pulse > 0 { reading("Resting heart rate",symbol:"heart",value:"\(pulse) bpm", action:devices) }
        }
    }
    private func reading(_ label:String, symbol:String, value:String?, action:@escaping () -> Void) -> some View {
        Button(action:action) {
            GlassCard(padding:14) {
                VStack(alignment:.leading,spacing:8) {
                    Label(tr(label),systemImage:symbol).font(.hs(12,.semibold)).lineLimit(2).frame(minHeight: 30, alignment: .topLeading)
                    D(value ?? tr(label == "Sleep" ? "Bedtime stories" : "Rings & watches")).font(.hs(value == nil ? 14 : 18,.semibold))
                        .foregroundStyle(value == nil ? HS.gold : HS.text).minimumScaleFactor(0.8)
                    if label == "Sleep", value != nil {
                        SignatureSleepLine(history: steps.sleepByDay)
                    }
                }.multilineTextAlignment(.leading)
            }
        }.buttonStyle(.plain)
    }
    var body: some View {
        Group {
            if size == .regular && !type.isAccessibilitySize {
                HStack(spacing: 12) { activity.frame(maxWidth: 275); stats }
            } else { VStack(spacing: 10) { activity; stats } }
        }.foregroundStyle(HS.text)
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

/// A missing night leaves a break. The minute values come from the existing, authorized sleep history.
private struct SignatureSleepLine: View {
    let history: [String: Int]
    var body: some View {
        let now = Date()
        let values: [Int?] = (-6...0).map { offset in
            guard let day = Calendar.current.date(byAdding: .day, value: offset, to: now),
                  let m = history[AppStore.dayKey(day)], m >= 60 else { return nil }
            return m
        }
        let recorded = values.compactMap { $0 }
        if recorded.count > 1, let low = recorded.min(), let high = recorded.max() {
            Canvas { context, size in
                var line = Path()
                var connected = false
                let tint = Color(hex: 0x9DE0CB)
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
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                Label(tr("Training this past week"), systemImage: "dumbbell").font(.hs(15, .semibold))
                HStack(spacing: 4) {
                    ForEach(dates, id: \.self) { date in
                        let key = AppStore.dayKey(date)
                        let logged = walked.contains(key) || log.days[key] != nil
                        VStack(spacing: 5) {
                            Image(systemName: logged ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 23)).foregroundStyle(logged ? HS.gold : HS.textMuted)
                            D(date.formatted(.dateTime.weekday(.abbreviated).locale(I18n.shared.locale)))
                                .font(.hs(11)).minimumScaleFactor(0.7).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                        .accessibilityValue(Text(tr(logged ? "Activity logged" : "No activity logged")))
                    }
                }
            }.foregroundStyle(HS.text)
        }
    }
}
