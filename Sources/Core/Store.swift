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
    /// For "I prayed" undo: the taps on lastPrayedDay, and the day prayed before it.
    var tapsOnLastDay = 0
    var dayBeforeLast = ""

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
        tapsOnLastDay = try c.decodeIfPresent(Int.self, forKey: .tapsOnLastDay) ?? 0
        dayBeforeLast = try c.decodeIfPresent(String.self, forKey: .dayBeforeLast) ?? ""
    }

    /// One "I prayed": counts the tap, and the day the first time that day.
    mutating func prayed(today: String = AppStore.dayKey()) {
        timesPrayed += 1
        if lastPrayedDay != today {
            dayBeforeLast = lastPrayedDay
            lastPrayedDay = today
            daysPrayed += 1
            tapsOnLastDay = 0
        }
        tapsOnLastDay += 1
    }

    /// Whether today's last "I prayed" can be taken back.
    func canUndoPrayed(today: String = AppStore.dayKey()) -> Bool { lastPrayedDay == today && tapsOnLastDay > 0 }

    /// Takes back today's last "I prayed"; the day stops counting when no tap is left on it.
    mutating func undoPrayed(today: String = AppStore.dayKey()) {
        guard canUndoPrayed(today: today) else { return }
        timesPrayed = max(0, timesPrayed - 1)
        tapsOnLastDay -= 1
        if tapsOnLastDay == 0 {
            daysPrayed = max(0, daysPrayed - 1)
            lastPrayedDay = dayBeforeLast
            dayBeforeLast = ""
        }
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
    @Published var name: String { didSet { UserDefaults.hs.set(name, forKey: "name") } }
    /// "female", "male" or "" (not set): picks the devotional plans, and later the health tools.
    @Published var gender: String { didSet { UserDefaults.hs.set(gender, forKey: "gender") } }
    @Published var prayers: [PrayerItem] { didSet { save(prayers, "prayers") } }
    @Published var journal: [JournalEntry] { didSet { save(journal, "journal") } }
    /// Health data, sealed at rest (SecureStore). Period starts, worked out from periodDays (and starts logged the old way, start only). Every cycle screen,
    /// prediction, widget and export reads these; savePeriodDays keeps them in step.
    @Published private(set) var periodStarts: [Date] { didSet { SecureStore.set(periodStarts, forKey: "periodStarts") } }
    /// Each day she bled, by "yyyy-MM-dd": "spotting", "light", "medium" or "heavy" (PeriodDays.swift). Health data, so
    /// it is sealed on this phone (SecureStore) and travels only inside the encrypted backup.
    @Published private(set) var periodDays: [String: String] { didSet { SecureStore.set(periodDays.isEmpty ? nil : periodDays, forKey: "periodDays") } }
    /// Starts she confirmed as a new period ("Is this a new period?" → Yes), by day key. Never folded into the period
    /// before them, however soon they came. Kept, backed up, exported and deleted with the rest of her cycle data.
    @Published private(set) var confirmedStarts: Set<String> { didSet { SecureStore.set(confirmedStarts.sorted(), forKey: "periodConfirmedStarts") } }
    /// Starts logged the old way, start only (setup's last period, or before days were kept), by day key. Shown
    /// lighter in Period days until she edits one; no bleeding days are made up for them.
    @Published private(set) var legacyStarts: [Date] { didSet { SecureStore.set(legacyStarts.map { PeriodDays.key($0) }, forKey: "periodLegacyStarts") } }
    @Published var readDays: Set<String> { didSet { UserDefaults.hs.set(Array(readDays), forKey: "readDays") } }
    /// Faith → Today's prayer log (Morning, Gratitude, Intercession, Evening), and the days anything was prayed.
    @Published var prayerLog: [String: [Bool]] { didSet { UserDefaults.hs.set(prayerLog.filter { $0.key >= AppStore.dayKey(Date().addingTimeInterval(-40 * 86400)) }, forKey: "prayerLog") } }

    /// Android UserProfile defaults: a 28-day cycle with a 5-day period, and 8,000 steps a day.
    @Published var cycleLength: Int { didSet { UserDefaults.hs.set(cycleLength, forKey: "cycleLength") } }
    @Published var periodLength: Int { didSet { UserDefaults.hs.set(periodLength, forKey: "periodLength") } }
    /// "REGULAR", "IRREGULAR" or "UNSURE", set at onboarding (mirrors Android's CycleRegularity). Onboarding.swift
    /// already wrote this key; nothing used to read it back, so irregularity was being guessed from a float
    /// average instead of this stored, self-reported setting.
    @Published var cycleRegularity: String { didSet { UserDefaults.hs.set(cycleRegularity, forKey: "cycleRegularity") } }
    var stepGoal: Int { let g = UserDefaults.hs.integer(forKey: "stepGoal"); return g > 0 ? g : 8000 }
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
        if today[i], UserDefaults.hs.string(forKey: "prayerAwarded\(i)") != award {
            UserDefaults.hs.set(award, forKey: "prayerAwarded\(i)"); Points.award(10)
        }
        prayerLog[AppStore.dayKey()] = today
    }

    init() {
        let d = UserDefaults.hs
        name = d.string(forKey: "name") ?? ""
        gender = d.string(forKey: "gender") ?? ""
        prayers = AppStore.load("prayers") ?? []
        journal = AppStore.load("journal") ?? []
        // Sealed at rest (SecureStore.load seals an older plain copy in its place). The cycle, read back safely (unknown or future days dropped) and worked out again in one step.
        let loaded = CycleState.load(days: SecureStore.get([String: String].self, forKey: "periodDays") ?? [:],
                                     confirmed: SecureStore.load([String].self, forKey: "periodConfirmedStarts") ?? [],
                                     legacy: SecureStore.load([String].self, forKey: "periodLegacyStarts"),
                                     savedStarts: SecureStore.load([Date].self, forKey: "periodStarts") ?? [],
                                     cycleLength: d.integer(forKey: "cycleLength") > 0 ? d.integer(forKey: "cycleLength") : 28,
                                     periodLength: d.integer(forKey: "periodLength") > 0 ? d.integer(forKey: "periodLength") : 5)
        periodDays = loaded.days
        confirmedStarts = loaded.confirmed
        legacyStarts = loaded.legacy
        periodStarts = loaded.starts
        readDays = Set(d.stringArray(forKey: "readDays") ?? [])
        prayerLog = d.dictionary(forKey: "prayerLog") as? [String: [Bool]] ?? [:]
        cycleLength = loaded.cycleLength
        periodLength = loaded.periodLength
        cycleRegularity = d.string(forKey: "cycleRegularity") ?? "REGULAR"
        // Opened while the phone was locked (a background start): the journal and prayers (sealed, complete protection)
        // couldn't be read yet. Read them again once they can (SealedDefaults), so the empty read is never saved over them.
        NotificationCenter.default.addObserver(forName: .sealedDefaultsDidOpen, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            let p: [PrayerItem] = AppStore.load("prayers") ?? []
            let j: [JournalEntry] = AppStore.load("journal") ?? []
            if p != self.prayers { self.prayers = p }
            if j != self.journal { self.journal = j }
        }
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.hs.set(data, forKey: key) }
    }
    private static func load<T: Decodable>(_ key: String) -> T? {
        guard let data = UserDefaults.hs.data(forKey: key) else { return nil }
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

    // MARK: Periods (one source of truth: CycleState in PeriodDays.swift)

    /// The cycle data as one value: what she logged, and what is worked out from it.
    var cycle: CycleState {
        CycleState(days: periodDays, confirmed: confirmedStarts, legacy: legacyStarts, starts: periodStarts,
                   cycleLength: cycleLength, periodLength: periodLength)
    }

    /// Writes a worked-out cycle back in one step. Period-product reminders stop once she isn't on her period.
    private func commit(_ c: CycleState) {
        if periodDays != c.days { periodDays = c.days }
        if confirmedStarts != c.confirmed { confirmedStarts = c.confirmed }
        if legacyStarts != c.legacy { legacyStarts = c.legacy }
        if periodStarts != c.starts { periodStarts = c.starts }
        if cycleLength != c.cycleLength { cycleLength = c.cycleLength }
        if periodLength != c.periodLength { periodLength = c.periodLength }
        if !c.isOnPeriod() { PeriodProducts.shared.periodEnded() }
        // Period due / late notices follow the new dates (none with nothing logged).
        Task { @MainActor in CycleNotice.schedule(store: self) }
    }

    private func recordAdded(_ added: [Date]) {
        if !added.isEmpty { Task { @MainActor in for _ in added { EngagementStore.shared.recordPeriodLog() } } }
        ActivityLog.shared.add(.tracker)
    }

    /// The cycle as it was before the last Period days Save, for its Undo.
    @Published private(set) var beforeLastSave: CycleState? = nil

    /// Saves the period days (the Period days editor's Save, imports) with the legacy starts and confirmations given
    /// (nil keeps the ones here), and works out everything else in one step. Returns the starts of periods that are new.
    @discardableResult
    func savePeriodDays(_ days: [String: String], keepingLegacy: [Date]? = nil, confirmed: Set<String>? = nil) -> [Date] {
        var c = cycle
        let added = c.apply(days: days, legacy: keepingLegacy, confirmed: confirmed)
        commit(c)
        recordAdded(added)
        return added
    }

    /// The editor's Save: like savePeriodDays, and remembers the state before it for Undo.
    @discardableResult
    func savePeriodDaysFromEditor(_ days: [String: String], legacy: [Date], confirmed: Set<String>) -> [Date] {
        beforeLastSave = cycle
        return savePeriodDays(days, keepingLegacy: legacy, confirmed: confirmed)
    }

    /// Undo right after Save: exactly the saved state before it.
    func undoLastSave() {
        guard let b = beforeLastSave else { return }
        beforeLastSave = nil
        commit(b)
    }
    func forgetUndo() { beforeLastSave = nil }

    /// One day's flow (nil clears it): the Flow today slider. Spotting is kept but never counts as a period day.
    /// [newPeriod]: she answered "Yes, a new period" to the question, so the day starts one of its own.
    func setPeriodFlow(_ flow: String?, on date: Date = Date(), newPeriod: Bool = false) {
        var c = cycle
        recordAdded(c.setFlow(flow, on: date, newPeriod: newPeriod))
        commit(c)
    }

    /// "Is this a new period?": asked before real flow on [date] would fold into a period that started 2–9 days before.
    func newPeriodQuestion(on date: Date = Date()) -> (daysAfter: Int, start: Date)? { cycle.newPeriodQuestion(on: date) }

    /// A period that started on [date] (Apple Health, a Flo or Clue file): marks its days the way the Period days editor
    /// does, [length] days or her usual period length, never after today. A day of a period already logged only marks itself.
    func logPeriodStart(_ date: Date, length: Int? = nil) {
        var c = cycle
        recordAdded(c.logPeriodStart(date, length: length))
        commit(c)
    }

    /// Removes the period that started on [date]: its start and every day logged from its first to its last day.
    func removePeriodStart(_ date: Date) {
        var c = cycle
        c.removePeriod(date)
        commit(c)
    }

    /// Setup's "When did your last period start?": a start logged without its days.
    func setLegacyStart(_ date: Date) {
        var c = cycle
        c.setLegacyStart(date)
        commit(c)
    }

    /// Delete my cycle data (period days, confirmations, starts). The lengths she entered stay as settings.
    func eraseCycleData() {
        var c = cycle
        c.eraseAll()
        commit(c)
        beforeLastSave = nil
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
