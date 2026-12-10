import SwiftUI

/// Two validated screeners, private on this phone (SecureStore), same as Android:
/// - GAD-7 (Spitzer et al. 2006): anxiety over the last 2 weeks, 0–21; 5 mild, 10 moderate, 15 severe. 10 or more is
///   worth a visit to a doctor or counselor.
/// - AUDIT-C (Bush et al. 1998; used by the VA and USPSTF-endorsed alcohol screening): 3 questions, 0–12; 4 or more for
///   men and 3 or more for women is a positive screen.
/// A screening, never a diagnosis.
enum Screener: String, Identifiable {
    case gad7, auditC
    var id: String { rawValue }

    var title: String { self == .gad7 ? "Anxiety check (GAD-7)" : "Alcohol check (AUDIT-C)" }
    var intro: String {
        self == .gad7 ? "Over the last 2 weeks, how often have you been bothered by the following? Private — it stays on your phone."
            : "Three questions about the past year. A standard drink is 12 oz of beer, 5 oz of wine or 1.5 oz of spirits. Private — it stays on your phone."
    }
    var items: [String] {
        switch self {
        case .gad7: return [
            "Feeling nervous, anxious, or on edge",
            "Not being able to stop or control worrying",
            "Worrying too much about different things",
            "Trouble relaxing",
            "Being so restless that it's hard to sit still",
            "Becoming easily annoyed or irritable",
            "Feeling afraid as if something awful might happen",
        ]
        case .auditC: return [
            "How often do you have a drink containing alcohol?",
            "How many standard drinks do you have on a typical day when you are drinking?",
            "How often do you have six or more drinks on one occasion?",
        ]
        }
    }
    func answers(_ i: Int) -> [String] {
        switch self {
        case .gad7: return ["Not at all", "Several days", "More than half the days", "Nearly every day"]
        case .auditC:
            switch i {
            case 0: return ["Never", "Monthly or less", "2 to 4 times a month", "2 to 3 times a week", "4 or more times a week"]
            case 1: return ["1 or 2", "3 or 4", "5 or 6", "7 to 9", "10 or more"]
            default: return ["Never", "Less than monthly", "Monthly", "Weekly", "Daily or almost daily"]
            }
        }
    }
    var maxScore: Int { self == .gad7 ? 21 : 12 }
    private var key: String { self == .gad7 ? "screenGad7" : "screenAuditC" }

    /// [epoch seconds, score], last 52.
    var history: [[Double]] { SecureStore.get([[Double]].self, forKey: key) ?? [] }
    func save(_ score: Int) {
        SecureStore.set(Array((history + [[Date().timeIntervalSince1970, Double(score)]]).suffix(52)), forKey: key)
    }

    static func gadBand(_ s: Int) -> String { s <= 4 ? "Minimal" : s <= 9 ? "Mild" : s <= 14 ? "Moderate" : "Severe" }
    static func auditPositive(_ s: Int, male: Bool) -> Bool { s >= (male ? 4 : 3) }

    func result(_ s: Int, male: Bool) -> (headline: String, words: String, concern: Bool) {
        switch self {
        case .gad7:
            let band = Self.gadBand(s)
            let words = s >= 15 ? "That's a lot of anxiety to carry. Please see a doctor or counselor soon — anxiety at this level responds well to treatment."
                : s >= 10 ? "Scores like this are worth taking to a doctor or counselor. Book a visit, and tell someone you trust."
                : s >= 5 ? "Some anxiety. Slow breathing, movement, sleep and time with people help. If it lasts or grows, talk to your doctor."
                : "Little anxiety right now. Keep doing what's working."
            return (tr(band) + " · \(s) " + tr("of 21"), words, s >= 10)
        case .auditC:
            let pos = Self.auditPositive(s, male: male)
            let words = pos
                ? (male ? "This is above the level that may harm your health (4 or more for men). Cutting back helps sleep, mood and blood pressure. Your doctor can help, without judgment."
                        : "This is above the level that may harm your health (3 or more for women). Cutting back helps sleep, mood and blood pressure. Your doctor can help, without judgment.")
                : "Within the lower-risk range. If you drink, the low-risk limits are up to \(DrinkLimits.daily(male: male)) drinks a day and \(DrinkLimits.weekly(male: male)) a week."
            return ("\(s) " + tr("of 12"), words, pos)
        }
    }
}

struct ScreenerView: View {
    let screener: Screener
    @State private var a: [Int?] = []
    @State private var saved: Int?

    var body: some View { TeenGuard(screen: "ScreenerView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        let items = screener.items
        ZStack {
            HSBackground().appScreen("mood")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    T("🧠 MIND").font(.hs(12, .bold)).foregroundStyle(HS.readable(0xA78BFA))
                    T(screener.title).font(.hs(24)).foregroundStyle(HS.text)
                    T(screener.intro).font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                    if let last = screener.history.last, last.count == 2 {
                        D(tr("Last check: {0}, score {1}").replacingOccurrences(of: "{0}", with: Date(timeIntervalSince1970: last[0]).formatted(date: .abbreviated, time: .omitted))
                            .replacingOccurrences(of: "{1}", with: "\(Int(last[1]))")).font(.hs(11)).foregroundStyle(HS.textMuted)
                    }
                    ForEach(0..<items.count, id: \.self) { i in
                        GlassCard {
                            VStack(alignment: .leading, spacing: 8) {
                                D("\(i + 1). " + tr(items[i])).font(.hs(13, .semibold)).foregroundStyle(HS.text)
                                let opts = screener.answers(i)
                                ForEach(0..<opts.count, id: \.self) { v in
                                    Button { if a.count == items.count { a[i] = v }; saved = nil } label: {
                                        HStack {
                                            Image(systemName: a.indices.contains(i) && a[i] == v ? "largecircle.fill.circle" : "circle")
                                            T(opts[v]).font(.hs(12))
                                        }
                                        .foregroundStyle(a.indices.contains(i) && a[i] == v ? HS.text : HS.textMuted)
                                        .frame(minHeight: 32)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    if a.count == items.count && a.allSatisfy({ $0 != nil }) && saved == nil {
                        GoldButton(title: "See my result") {
                            let sc = a.compactMap { $0 }.reduce(0, +)
                            screener.save(sc); saved = sc
                        }
                    }
                    if let sc = saved {
                        let r = screener.result(sc, male: DrinkLimits.male)
                        GlassCard {
                            VStack(alignment: .leading, spacing: 6) {
                                D(r.headline).font(.hs(15, .bold)).foregroundStyle(r.concern ? Color(hex: 0xF59E0B) : HS.text)
                                T(r.words).font(.hs(12)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                                T(screener == .gad7 ? "This is a screening, not a diagnosis (GAD-7)." : "This is a screening, not a diagnosis (AUDIT-C).")
                                    .font(.hs(10)).foregroundStyle(HS.textMuted)
                            }
                        }
                        if screener == .gad7 && sc >= 15 { CrisisBox() }
                    }
                }
                .padding(20)
            }
        }
        .onAppear { if a.count != items.count { a = Array(repeating: nil, count: items.count) } }
    }
}
