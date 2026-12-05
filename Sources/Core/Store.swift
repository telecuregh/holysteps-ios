import Foundation
import SwiftUI

struct PrayerItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var created = Date()
    var answered = false
    /// When it was marked answered (prayers answered before this was added have none, and are left out of the timing).
    var answeredAt: Date?
    /// The prayer garden (Android PrayerRequest): who it's for, the different days it was prayed, and its bed.
    var forWhom = ""
    var daysPrayed = 0
    var lastPrayedDay = ""
    var testimony = ""
    var bed = 0
    /// Every "I prayed" tap (Android's timesPrayed); daysPrayed counts the different days.
    var timesPrayed = 0

    init(text: String, forWhom: String = "", bed: Int = 0) { self.text = text; self.forWhom = forWhom; self.bed = bed }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        text = try c.decode(String.self, forKey: .text)
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
        answered = try c.decodeIfPresent(Bool.self, forKey: .answered) ?? false
        answeredAt = try c.decodeIfPresent(Date.self, forKey: .answeredAt)
        forWhom = try c.decodeIfPresent(String.self, forKey: .forWhom) ?? ""
        daysPrayed = try c.decodeIfPresent(Int.self, forKey: .daysPrayed) ?? 0
        lastPrayedDay = try c.decodeIfPresent(String.self, forKey: .lastPrayedDay) ?? ""
        testimony = try c.decodeIfPresent(String.self, forKey: .testimony) ?? ""
        timesPrayed = try c.decodeIfPresent(Int.self, forKey: .timesPrayed) ?? 0
        bed = try c.decodeIfPresent(Int.self, forKey: .bed) ?? 0
    }
}

struct JournalEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var created = Date()
    /// The scripture reflection written for the entry when it was saved (Android's aiReflection).
    var reflection: String?
}

/// Everything is stored on the phone (UserDefaults). Nothing is uploaded.
final class AppStore: ObservableObject {
    @Published var name: String { didSet { UserDefaults.standard.set(name, forKey: "name") } }
    /// "female", "male" or "" (not set): picks the devotional plans, and later the health tools.
    @Published var gender: String { didSet { UserDefaults.standard.set(gender, forKey: "gender") } }
    @Published var prayers: [PrayerItem] { didSet { save(prayers, "prayers") } }
    @Published var journal: [JournalEntry] { didSet { save(journal, "journal") } }
    /// Period starts, worked out from periodDays (and starts logged the old way, start only). Every cycle screen,
    /// prediction, widget and export reads these; savePeriodDays keeps them in step.
    @Published var periodStarts: [Date] { didSet { save(periodStarts, "periodStarts") } }
    /// Each day she bled, by "yyyy-MM-dd": "spotting", "light", "medium" or "heavy" (PeriodDays.swift). Health data, so
    /// it is sealed on this phone (SecureStore) and travels only inside the encrypted backup.
    @Published var periodDays: [String: String] { didSet { SecureStore.set(periodDays.isEmpty ? nil : periodDays, forKey: "periodDays") } }
    /// Starts she confirmed as a new period ("Is this a new period?" → Yes), by day key. Never folded into the period
    /// before them, however soon they came. Kept, backed up, exported and deleted with the rest of her cycle data.
    @Published var confirmedStarts: Set<String> { didSet { UserDefaults.standard.set(confirmedStarts.sorted(), forKey: "periodConfirmedStarts") } }
    @Published var readDays: Set<String> { didSet { UserDefaults.standard.set(Array(readDays), forKey: "readDays") } }
    /// Faith → Today's prayer log (Morning, Gratitude, Intercession, Evening), and the days anything was prayed.
    @Published var prayerLog: [String: [Bool]] { didSet { UserDefaults.standard.set(prayerLog.filter { $0.key >= AppStore.dayKey(Date().addingTimeInterval(-40 * 86400)) }, forKey: "prayerLog") } }

    /// Android UserProfile defaults: a 28-day cycle with a 5-day period, and 8,000 steps a day.
    @Published var cycleLength: Int { didSet { UserDefaults.standard.set(cycleLength, forKey: "cycleLength") } }
    @Published var periodLength: Int { didSet { UserDefaults.standard.set(periodLength, forKey: "periodLength") } }
    /// "REGULAR", "IRREGULAR" or "UNSURE", set at onboarding (mirrors Android's CycleRegularity). Onboarding.swift
    /// already wrote this key; nothing used to read it back, so irregularity was being guessed from a float
    /// average instead of this stored, self-reported setting.
    @Published var cycleRegularity: String { didSet { UserDefaults.standard.set(cycleRegularity, forKey: "cycleRegularity") } }
    var stepGoal: Int { let g = UserDefaults.standard.integer(forKey: "stepGoal"); return g > 0 ? g : 8000 }
    var journaledToday: Bool { journal.contains { Calendar.current.isDateInToday($0.created) } }
    var prayerDoneToday: [Bool] { prayerLog[AppStore.dayKey()] ?? [false, false, false, false] }
    var prayerDays: Set<String> { Set(prayerLog.filter { $0.value.contains(true) }.keys) }
    /// Days in a row with a prayer, ending today (or yesterday while today is open).
    var prayerStreak: Int {
        let cal = Calendar.current
        var day = Date()
        let days = prayerDays
        if !days.contains(AppStore.dayKey(day)) { day = cal.date(byAdding: .day, value: -1, to: day) ?? day }
        var n = 0
        while days.contains(AppStore.dayKey(day)) { n += 1; day = cal.date(byAdding: .day, value: -1, to: day) ?? day }
        return n
    }
    func togglePrayer(_ i: Int) {
        var today = prayerDoneToday
        guard today.indices.contains(i) else { return }
        today[i].toggle()
        let award = "\(AppStore.dayKey())-\(i)"
        if today[i], UserDefaults.standard.string(forKey: "prayerAwarded\(i)") != award {
            UserDefaults.standard.set(award, forKey: "prayerAwarded\(i)"); Points.award(10)
        }
        prayerLog[AppStore.dayKey()] = today
    }

    init() {
        let d = UserDefaults.standard
        name = d.string(forKey: "name") ?? ""
        gender = d.string(forKey: "gender") ?? ""
        prayers = AppStore.load("prayers") ?? []
        journal = AppStore.load("journal") ?? []
        let loggedDays = SecureStore.get([String: String].self, forKey: "periodDays") ?? [:]
        periodDays = loggedDays
        confirmedStarts = Set(d.stringArray(forKey: "periodConfirmedStarts") ?? [])
        // Days of one period logged as separate starts (before the fix) count as one period again. Once period days
        // exist the saved starts were already worked out from them (confirmed new periods included): used as they are.
        let saved: [Date] = AppStore.load("periodStarts") ?? []
        periodStarts = loggedDays.isEmpty ? CycleLogic.mergeStarts(saved) : saved.map { Calendar.current.startOfDay(for: $0) }.sorted()
        readDays = Set(d.stringArray(forKey: "readDays") ?? [])
        prayerLog = d.dictionary(forKey: "prayerLog") as? [String: [Bool]] ?? [:]
        cycleLength = d.integer(forKey: "cycleLength") > 0 ? d.integer(forKey: "cycleLength") : 28
        periodLength = d.integer(forKey: "periodLength") > 0 ? d.integer(forKey: "periodLength") : 5
        cycleRegularity = d.string(forKey: "cycleRegularity") ?? "REGULAR"
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }
    private static func load<T: Decodable>(_ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func dayKey(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: date)
    }

    /// The start of the day a dayKey names, in the phone's time zone.
    static func date(fromKey key: String) -> Date? {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.date(from: key).map { Calendar.current.startOfDay(for: $0) }
    }

    var readStreak: Int {
        var count = 0
        var day = Date()
        let cal = Calendar.current
        if !readDays.contains(AppStore.dayKey(day)) { day = cal.date(byAdding: .day, value: -1, to: day) ?? day }
        while readDays.contains(AppStore.dayKey(day)) {
            count += 1
            day = cal.date(byAdding: .day, value: -1, to: day) ?? day
        }
        return count
    }

    /// Saves the period days (the Period days editor's Save, the flow slider, imports) and works out from them the
    /// period starts (the last 24), the cycle length and her usual period length. [keepingLegacy] is the list of starts
    /// logged the old way (start only) to keep; nil keeps the ones already here. An old-way start a new bleeding day
    /// falls near becomes that period's days, so the period keeps its first day. Returns the starts of periods that are
    /// new (none of the old starts within 10 days); only those count as a period logged.
    @discardableResult
    func savePeriodDays(_ days: [String: String], keepingLegacy: [Date]? = nil, confirmed: Set<String>? = nil) -> [Date] {
        let oldStarts = periodStarts
        let legacy = keepingLegacy ?? PeriodDays.legacyStarts(days: periodDays, starts: periodStarts, confirmed: confirmedStarts)
        let cleaned = PeriodDays.cleaned(days)
        // A confirmation stays only on a day still logged as real bleeding.
        let conf = (confirmed ?? confirmedStarts).filter { PeriodDays.isBleeding(cleaned[$0]) }
        let merged = PeriodDays.absorbLegacy(cleaned, legacy: legacy, periodLength: periodLength, confirmed: conf)
        let starts = Array(PeriodDays.starts(merged.days, legacyStarts: merged.legacy, confirmed: conf).suffix(24))
        let added = starts.filter { s in
            conf.contains(PeriodDays.key(s)) ? !oldStarts.contains { CycleLogic.days($0, s) == 0 }
                : !oldStarts.contains { abs(CycleLogic.days($0, s)) < CycleLogic.samePeriodDays }
        }
        confirmedStarts = conf
        periodDays = merged.days
        periodStarts = starts
        cycleLength = CycleLogic.predictedLength(starts, fallback: cycleLength)
        periodLength = PeriodDays.learnedPeriodLength(PeriodDays.periods(merged.days, confirmed: conf), fallback: periodLength)
        if !added.isEmpty { Task { @MainActor in for _ in added { EngagementStore.shared.recordPeriodLog() } } }
        ActivityLog.shared.add(.tracker)
        return added
    }

    /// One day's flow (nil clears it): the Flow today slider. Spotting is kept but never counts as a period day.
    /// [newPeriod]: she answered "Yes, a new period" to the question, so the day starts one of its own.
    func setPeriodFlow(_ flow: String?, on date: Date = Date(), newPeriod: Bool = false) {
        var days = periodDays
        let k = PeriodDays.key(date)
        days[k] = flow?.lowercased()
        var conf = confirmedStarts
        if newPeriod && PeriodDays.isBleeding(days[k]) { conf.insert(k) }
        savePeriodDays(days, confirmed: conf)
    }

    /// "Is this a new period?": asked before real flow on [date] would fold into a period that started 2–9 days before.
    func newPeriodQuestion(on date: Date = Date()) -> (daysAfter: Int, start: Date)? {
        PeriodDays.newPeriodQuestion(date, days: periodDays, starts: periodStarts, confirmed: confirmedStarts)
    }

    /// A period that started on [date] (Apple Health, a Flo or Clue file, other callers): marks its days the way the
    /// Period days editor does, [length] days or her usual period length, never after today. A day of a period already
    /// logged (day 2, 3…) is only marked itself and stays part of that period; an earlier day moves its start back.
    func logPeriodStart(_ date: Date, length: Int? = nil) {
        let day = Calendar.current.startOfDay(for: date)
        var days = periodDays
        let inLogged = CycleLogic.mergeStarts(periodStarts).contains { (0..<CycleLogic.samePeriodDays).contains(CycleLogic.days($0, day)) }
        if inLogged {
            if !PeriodDays.isBleeding(days[PeriodDays.key(day)]) { days[PeriodDays.key(day)] = PeriodDays.defaultFlow }
        } else {
            for (i, d) in PeriodDays.prefill(start: day, periodLength: length ?? periodLength).enumerated() {
                let k = PeriodDays.key(d)
                if days[k] == nil || (i == 0 && !PeriodDays.isBleeding(days[k])) { days[k] = PeriodDays.defaultFlow }
            }
        }
        savePeriodDays(days)
    }

    /// Removes the period that started on [date]: its start and every day logged from its first to its last day.
    func removePeriodStart(_ date: Date) {
        let day = Calendar.current.startOfDay(for: date)
        var days = periodDays
        if let p = PeriodDays.periods(days, confirmed: confirmedStarts).first(where: { CycleLogic.days($0.start, day) == 0 }) {
            for k in days.keys {
                if let d = PeriodDays.date(k), d >= p.start, d <= p.lastDay { days[k] = nil }
            }
        }
        let legacy = PeriodDays.legacyStarts(days: periodDays, starts: periodStarts, confirmed: confirmedStarts).filter { CycleLogic.days($0, day) != 0 }
        savePeriodDays(days, keepingLegacy: legacy, confirmed: confirmedStarts.subtracting([PeriodDays.key(day)]))
    }

    // MARK: Cycle estimate (average of logged starts; a rough estimate only)
    var averageCycleLength: Int? {
        let s = periodStarts.sorted()
        guard s.count >= 2 else { return nil }
        let gaps = zip(s.dropFirst(), s).map { Calendar.current.dateComponents([.day], from: $1, to: $0).day ?? 0 }
            .filter { $0 >= 18 && $0 <= 60 }
        guard !gaps.isEmpty else { return nil }
        return Int((Double(gaps.reduce(0, +)) / Double(gaps.count)).rounded())
    }

    var nextPeriodEstimate: Date? {
        guard let last = periodStarts.max(), let len = averageCycleLength else { return nil }
        return Calendar.current.date(byAdding: .day, value: len, to: last)
    }
}
