import Foundation

// "Your Year with God" (Android YearReview.kt): a look back at the year from what the phone already keeps (prayer and
// reading days, steps, answered prayers, highlights, the quiz, the Advent walk), shown from mid-December into January
// and shareable as a picture. Nothing new is collected for it and nothing leaves the phone. Pure logic (YearReviewTests).

struct YearStats: Equatable {
    let year: Int
    let prayerDays: Int
    let steps: Int64
    let km: Double
    /// The day with the most steps ("yyyy-MM-dd") and its steps.
    let bestDay: String?
    let bestDaySteps: Int
    let prayersPlanted: Int
    let prayersAnswered: Int
    let answeredExample: PrayerItem?
    let highlights: Int
    let verseToKeep: Highlight?
    let quizCorrect: Int
    let quizDays: Int
    let bibleDays: Int
    let adventDays: Int

    /// Enough happened this year to make a review worth showing.
    var worthShowing: Bool { prayerDays + prayersPlanted + highlights + quizDays > 0 || steps > 10_000 }
}

enum YearReview {
    /// Android's stride for steps to distance.
    static let strideM = 0.762

    /// Shown from December 15 through January 31 (in January it looks back on the year just ended). today: "yyyy-MM-dd".
    static func reviewYear(_ today: String) -> Int? {
        let p = today.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        if p[1] == 12 && p[2] >= 15 { return p[0] }
        if p[1] == 1 { return p[0] - 1 }
        return nil
    }

    static func compute(year: Int, activeDays: Set<String>, stepHistory: [String: Int], prayers: [PrayerItem],
                        highlights: [Highlight], quizLog: [String: Int], readingDay: Int, adventDays: Int,
                        calendar: Calendar = .current) -> YearStats {
        let prefix = String(format: "%04d-", year)
        let inYear = { (d: Date) in calendar.component(.year, from: d) == year }
        let steps = stepHistory.filter { $0.key.hasPrefix(prefix) && $0.value > 0 }
        let total = steps.values.reduce(Int64(0)) { $0 + Int64($1) }
        let best = steps.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }
        let answered = prayers.filter { p in p.answered && p.answeredAt.map(inYear) == true }
        let latest = { (a: PrayerItem, b: PrayerItem) in (a.answeredAt ?? .distantPast) < (b.answeredAt ?? .distantPast) }
        let marks = highlights.filter { inYear(Date(timeIntervalSince1970: Double($0.atMs) / 1000)) }
        let quiz = quizLog.filter { $0.key.hasPrefix(prefix) }
        return YearStats(
            year: year,
            prayerDays: activeDays.filter { $0.hasPrefix(prefix) }.count,
            steps: total,
            km: Double(total) * strideM / 1000,
            bestDay: best?.key,
            bestDaySteps: best?.value ?? 0,
            prayersPlanted: prayers.filter { inYear($0.created) }.count,
            prayersAnswered: answered.count,
            // The answer with a story to tell, else the latest one.
            answeredExample: answered.filter { !$0.testimony.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.max(by: latest) ?? answered.max(by: latest),
            highlights: marks.filter(\.isHighlighted).count,
            // A verse they kept: one with a note on it, else the latest highlighted.
            verseToKeep: marks.filter { !$0.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.max { $0.atMs < $1.atMs } ?? marks.max { $0.atMs < $1.atMs },
            quizCorrect: quiz.values.reduce(0, +),
            quizDays: quiz.count,
            bibleDays: max(0, readingDay - 1),
            adventDays: adventDays
        )
    }

    /// January 1 of `year`, where the steps for the review start.
    static func firstDay(of year: Int, calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date()
    }

    /// The steps for the review: what HolySteps keeps (only the last 120 days) and Apple Health's own days for the whole
    /// year, the larger of the two for each day (a day is never counted twice). Android keeps 400 days of steps itself.
    static func mergedSteps(kept: [String: Int], health: [String: Int]) -> [String: Int] {
        var out = kept
        for (day, steps) in health { out[day] = max(out[day] ?? 0, steps) }
        return out
    }

    /// The year from this phone's own data. `health`: Apple Health's daily steps since January 1 of `year`
    /// (StepsModel.dailySteps), when they have been read.
    @MainActor static func current(store: AppStore, year: Int, health: [String: Int] = [:]) -> YearStats {
        let d = UserDefaults.standard
        // Days with a prayer, a reading or any practice the activity log kept.
        let active = store.prayerDays.union(store.readDays).union(ActivityLog.shared.days.filter { !$0.value.isEmpty }.keys)
        let advent = (d.array(forKey: "seasonPrayed_advent_\(year)") as? [Int])?.count ?? 0
        return compute(year: year, activeDays: active, stepHistory: mergedSteps(kept: LivingHome.stepHistory(), health: health), prayers: store.prayers,
                       highlights: BibleState.shared.highlights, quizLog: QuizLog.shared.log,
                       readingDay: BibleState.shared.readingDay, adventDays: advent)
    }
}
