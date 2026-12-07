import Foundation
import SwiftUI

// MARK: - PeriStage (STRAW+10 perimenopause detection)

/// Android's data/WomenNeeds.kt PeriStage: where her own period logs sit against the bleeding criteria doctors use
/// for the menopause transition (STRAW+10, Harlow et al. 2012). The early transition is a persistent difference of
/// 7 days or more in the length of consecutive cycles, the late transition a gap of 60 days or more, and menopause
/// 12 months with no period. Hormone tests are not part of this.
enum PeriStage: String {
    case notEnough   = "NOT_ENOUGH"
    case steady      = "STEADY"
    case early       = "EARLY"
    case late        = "LATE"
    case twelveMonths = "TWELVE_MONTHS"

    struct Read { let stage: PeriStage; let title: String; let body: String; let daysSinceLast: Int; let longestGap: Int }

    static let source = "Stages follow the STRAW+10 bleeding criteria used by menopause specialists. Only a clinician can confirm your stage."

    /// Bleeding patterns that need a doctor even when periods are expected to be irregular (ACOG).
    static let seeADoctor = [
        "Very heavy bleeding: soaking a pad or tampon every hour for 2 hours or more",
        "Bleeding that lasts longer than 7 days",
        "Periods less than 21 days apart",
        "Bleeding or spotting between periods or after sex",
        "Any bleeding after 12 months without a period",
    ]

    /// Day gaps between consecutive sorted starts. Gaps under 15 days are the same period logged twice.
    private static func gaps(_ sorted: [Date]) -> [Int] {
        guard sorted.count >= 2 else { return [] }
        return zip(sorted, sorted.dropFirst()).map { a, b in
            Calendar.current.dateComponents([.day], from: a, to: b).day ?? 0
        }.filter { $0 >= 15 }
    }

    static func read(starts: [Date], today: Date = Date()) -> Read {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: today)
        let sorted = Array(Set(starts.map { cal.startOfDay(for: $0) })).sorted()
        func daysSince(_ d: Date) -> Int { cal.dateComponents([.day], from: d, to: todayStart).day ?? 0 }
        let since = sorted.last.map(daysSince) ?? 0
        let recentGaps = Array(gaps(sorted).suffix(10))
        let recentStarts = sorted.filter { daysSince($0) <= 365 }
        let longest = max(gaps(recentStarts).max() ?? 0, since)
        let jumps = zip(recentGaps, recentGaps.dropFirst()).filter { abs($0 - $1) >= 7 }.count

        if !sorted.isEmpty && since >= 365 {
            return Read(stage: .twelveMonths, title: "12 months without a period",
                        body: "It has been \(since / 30) months since the last period you logged. Twelve months with no period is how doctors define menopause. If that matches your life, switch to the Vitality plan. Any bleeding from here on should be checked by a doctor.",
                        daysSinceLast: since, longestGap: longest)
        }
        if longest >= 60 {
            return Read(stage: .late, title: "Long gaps between periods",
                        body: "You've had a gap of \(longest) days. A gap of 60 days or more is what doctors call the late transition; on average the final period comes one to three years after this starts. Hot flashes and sleep trouble are most common now. You can still get pregnant until 12 months have passed with no period.",
                        daysSinceLast: since, longestGap: longest)
        }
        if sorted.count < 4 {
            return Read(stage: .notEnough, title: "Keep logging",
                        body: "Log each period start. After about four periods HolySteps can show how your pattern compares with the stages doctors use.",
                        daysSinceLast: since, longestGap: longest)
        }
        if jumps >= 2 {
            return Read(stage: .early, title: "Cycle lengths are shifting",
                        body: "Your cycle length has changed by 7 days or more from one cycle to the next \(jumps) times lately. When that keeps happening, doctors call it the early transition. It often lasts several years, and it is normal for periods to come closer together before they spread out.",
                        daysSinceLast: since, longestGap: longest)
        }
        return Read(stage: .steady, title: "Cycles still fairly steady",
                    body: "Your logged cycles haven't shifted by 7 days or more more than once. Symptoms such as hot flashes or poor sleep can still start before cycles change, so keep logging them.",
                    daysSinceLast: since, longestGap: longest)
    }
}

// MARK: - PredictionRange (confidence-aware next-period window)

/// Mirrors Android's data/WomenNeeds.kt PredictionRange.
struct PredictionRange {
    enum Confidence: String {
        case low, medium, high
        /// Android's Confidence.label.
        var label: String { self == .high ? "High" : self == .medium ? "Medium" : "Low" }
    }

    let earliest: Date
    let latest: Date
    let confidence: Confidence
    let why: String

    /// Android's forNext: the window is as wide as her last six cycles have varied around their average (at
    /// least a day each side), not a fixed number of days per discrete category. `perimenopause` is the
    /// user's own "My periods are changing" life-stage answer (Android's LifeStage.PERIMENOPAUSE) — a
    /// different signal from the auto-detected STRAW+10 PeriStage, which this function does not take.
    static func forNext(
        starts: [Date],
        predictedNext: Date,
        isIrregular: Bool,
        perimenopause: Bool
    ) -> PredictionRange {
        let cal = Calendar.current
        func days(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: predictedNext) ?? predictedNext }

        let lens = Array(CycleLogic.cycleLengths(starts).suffix(6))
        guard lens.count >= 2 else {
            return PredictionRange(
                earliest: days(-3),
                latest: days(3),
                confidence: .low,
                why: "Based on the cycle length you entered. Log two or three periods and this tightens up."
            )
        }

        let avg = Double(lens.reduce(0, +)) / Double(lens.count)
        let minLen = lens.min() ?? Int(avg)
        let maxLen = lens.max() ?? Int(avg)
        let early = min(max(Int((avg - Double(minLen)).rounded()), 1), 14)
        let late = min(max(Int((Double(maxLen) - avg).rounded()), 1), 14)
        let spread = maxLen - minLen

        let confidence: Confidence
        if perimenopause || isIrregular {
            confidence = .low
        } else if lens.count >= 5 && spread <= 4 {
            confidence = .high
        } else if lens.count >= 3 && spread <= 8 {
            confidence = .medium
        } else {
            confidence = .low
        }

        let why: String
        if perimenopause {
            why = "Cycles shift in perimenopause, so this is a rough guide."
        } else if isIrregular {
            why = "Your cycles vary, so this is a rough guide."
        } else if confidence == .high {
            why = "Your last \(lens.count) cycles were within \(spread) days of each other."
        } else if confidence == .medium {
            why = "Your last \(lens.count) cycles varied by \(spread) days."
        } else if lens.count < 3 {
            why = "Only \(lens.count) cycles logged so far."
        } else {
            why = "Your last \(lens.count) cycles varied by \(spread) days."
        }

        // Cycles over 90 days (for example with PCOS) are kept, not dropped: the window widens (up to 60 days) and the
        // doctor note shows. Irregular cycles get up to 30 days each way.
        if let longest = CycleModel.longestCycle(starts), longest > CycleModel.longCycleDays {
            let w = min(60, max(early, late, (longest - Int(avg.rounded())) / 2))
            return PredictionRange(earliest: days(-w), latest: days(w), confidence: .low, why: tr(why) + " " + tr(CycleModel.longCycleNote))
        }
        if isIrregular || perimenopause {
            let w = min(30, max(early, late))
            return PredictionRange(earliest: days(-w), latest: days(w), confidence: .low, why: why)
        }
        return PredictionRange(earliest: days(-early), latest: days(late), confidence: confidence, why: why)
    }
}

// MARK: - PregnancyLoss

/// Android's data/WomenNeeds.kt PregnancyLoss: after a miscarriage or other pregnancy loss. Turning this on stops
/// period predictions, fertile days, pregnancy content and baby prompts until her period returns or she says she's
/// ready. Kept on this phone only; never sent to a partner, a circle or the smart features.
final class PregnancyLoss: ObservableObject {
    static let shared = PregnancyLoss()

    /// The date she entered, or nil when this path is off.
    @Published private(set) var since: Date?
    @Published private(set) var paused: Bool = false

    private let key = "loss_since_v1"
    private let pausedKey = "loss_paused_v1"

    private init() {
        // The loss date is health data: sealed at rest (SecureStore); an older plain copy is sealed on first read.
        if let ts = SecureStore.load(Double.self, forKey: key) {
            since = Date(timeIntervalSince1970: ts)
        }
        paused = since != nil && UserDefaults.standard.bool(forKey: pausedKey)
    }

    var isActive: Bool { since != nil }
    /// Android's PregnancyLoss.pausing, read by CycleGoal.pausesPredictions.
    var pausing: Bool { isActive && paused }

    /// Starts the path on [date] (today at the latest) with predictions paused.
    func start(_ date: Date = Date()) {
        since = Calendar.current.startOfDay(for: min(date, Date()))
        paused = true
        save()
    }

    /// Her period came back (or she asked for predictions again): tracking resumes, the support card stays.
    func resume() {
        guard pausing else { return }
        paused = false
        save()
    }

    /// A period logged on or after the loss date ends the pause.
    func periodLogged(_ date: Date = Date()) {
        if pausing, let s = since, Calendar.current.startOfDay(for: date) >= s { resume() }
    }

    /// Leaves this path entirely and removes the date.
    func clear() {
        since = nil; paused = false
        UserDefaults.standard.removeObject(forKey: key)
        UserDefaults.standard.removeObject(forKey: pausedKey)
    }

    private func save() {
        if let d = since { SecureStore.set(d.timeIntervalSince1970, forKey: key) }
        UserDefaults.standard.set(paused, forKey: pausedKey)
    }

    // MARK: Content (Android's wording)

    static let opening = "We are so sorry for your loss. There is no right way to feel, and nothing here will rush you."
    /// ACOG: early pregnancy loss is almost never caused by something the woman did.
    static let notYourFault = "This was not your fault. Working, exercising, stress, sex or an argument do not cause a miscarriage. Most early losses happen because the pregnancy was not developing as it should."
    static let whatToExpect = [
        "Bleeding and cramping usually ease within one to two weeks. Light spotting can come and go for a few weeks.",
        "Your period usually returns in four to six weeks. The first one can be heavier or different.",
        "You can ovulate as soon as two weeks after a loss, so pregnancy is possible before your first period.",
        "Tiredness, tears and mood swings are common as hormones settle. Rest, eat and drink well, and accept help.",
    ]
    static let callDoctor = [
        "Soaking two large pads an hour for two hours in a row",
        "Fever, chills or feeling very unwell",
        "Severe pain in your belly or pelvis that medicine does not ease",
        "Discharge that smells bad",
        "Bleeding that is still going after two weeks, or no period after eight weeks",
    ]
    static let emergency = "Call your local emergency number if you feel faint, dizzy or short of breath with heavy bleeding."
    static let grief = "Grief after a loss is real grief, however early it was. Your partner may grieve differently, or later. If sadness stays heavy for more than two weeks, or you can't get through the day, tell your doctor."
    static let support = [
        "Your doctor or midwife can connect you with counseling and pregnancy loss support groups near you.",
        "If you ever think about harming yourself, call your local emergency number or reach out to a crisis line where you live.",
    ]
    static let tryingAgain = "When to try again is your decision. Ask your doctor what is right for your body, and give your heart the time it needs."
    static let returned = "Your period is back, so predictions have started again. The first few cycles can be uneven; that usually settles."
    static let prayer = "Lord, You see this loss and You know this child. Hold what I cannot carry. Stay close to my broken heart, and bring me comfort in Your time. Amen."
    static let source = "Recovery guidance from ACOG (Early Pregnancy Loss). Not a substitute for your own doctor."
}

// MARK: - CycleFacts (sourced answers for the Insights tab)

struct CycleFact: Identifiable {
    var id: String { question }
    let emoji: String
    let question: String
    let answer: String
    let source: String
}

/// Android's CycleFacts: short answers to the questions women ask most, each naming where it comes from.
enum CycleFacts {
    static let all: [CycleFact] = [
        CycleFact(emoji: "📅", question: "What is a normal cycle?",
                  answer: "For adults, 21 to 35 days from the first day of one period to the first day of the next, with bleeding for 2 to 7 days. A few days of change from month to month is normal.",
                  source: "ACOG; NIH Office on Women's Health"),
        CycleFact(emoji: "🩸", question: "How heavy is too heavy?",
                  answer: "See a doctor if you soak a pad or tampon every hour for several hours, need to double up or change at night, pass clots the size of a quarter or larger, or bleed longer than 7 days.",
                  source: "CDC, Heavy Menstrual Bleeding"),
        CycleFact(emoji: "✨", question: "When am I most likely to conceive?",
                  answer: "In the six days ending on ovulation day, and most of all in the last three. An app's ovulation date is an estimate; LH tests, temperature and cervical mucus place it better than dates alone.",
                  source: "ACOG; Wilcox et al., NEJM 1995"),
        CycleFact(emoji: "🌧️", question: "Is it PMS or PMDD?",
                  answer: "PMS is common and mild to moderate. PMDD is severe mood symptoms in the week or two before a period that lift within a few days of bleeding and get in the way of work or relationships. It is diagnosed from two cycles of daily ratings, and it is treatable.",
                  source: "ACOG; DSM-5-TR"),
        CycleFact(emoji: "⏰", question: "My period is late. When should I worry?",
                  answer: "Stress, illness, travel, weight change and hard training can all delay a period. Take a pregnancy test if that is possible for you. See a doctor if you miss three periods in a row and are not pregnant.",
                  source: "ACOG; NIH (NICHD)"),
        CycleFact(emoji: "🌗", question: "How do I know if this is perimenopause?",
                  answer: "Usually in the 40s: cycle lengths start to shift by a week or more, then gaps of 60 days or longer appear. Hot flashes, night sweats and poor sleep often come with it. There is no single test; doctors go by age, symptoms and your period pattern.",
                  source: "The Menopause Society; STRAW+10"),
        CycleFact(emoji: "🔥", question: "What helps hot flashes?",
                  answer: "Hormone therapy is often the most effective option for hot flashes, but only a qualified clinician can weigh its benefits and risks for you. Evidence-based non-hormone options also exist, including certain prescription medicines and behavioral approaches. Do not start, stop, or change hormones, medicine, or supplements based on HolySteps; bring this list to a clinician.",
                  source: "The Menopause Society, 2022 and 2023 position statements"),
        CycleFact(emoji: "🚫", question: "Can an app tell me which days are safe?",
                  answer: "No. HolySteps estimates fertile days to help you understand your body or conceive. It is not birth control. If you want to avoid pregnancy, use contraception or learn a fertility awareness method from a certified instructor.",
                  source: "FDA; CDC contraception guidance"),
    ]
}
