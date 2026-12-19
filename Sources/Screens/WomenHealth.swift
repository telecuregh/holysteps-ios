import SwiftUI
import UserNotifications
import UIKit

// The women's health tools that match Android (data/CycleSigns.kt, data/WomenCare.kt, data/Fertility.kt,
// data/DoctorSummary.kt). Kept on this phone, never uploaded. Not a medical device and not birth control.
// Sources: FDA (tampons 4-8 h, never over 8; cups/discs up to 12 h); CDC heavy menstrual bleeding signs; CDC U.S. SPR
// 2024 missed pill / patch / ring / shot rules; product labels for IUD and implant years (Nexplanon up to 5 years,
// FDA January 2026); symptothermal "three over six" temperature rule (Sensiplan); ACOG due date at 40 weeks 0 days;
// CDC Hear Her urgent maternal warning signs.

// MARK: - Private reminders

enum WomenReminders {
    /// The lock screen only ever says "HolySteps reminder": what someone uses or takes is their business.
    static func schedule(id: String, at date: Date, repeatsDaily: Bool = false, body: String = "Tap to see your Women tab.") {
        let c = UNUserNotificationCenter.current()
        Notify.whenAuthorized {
            let n = UNMutableNotificationContent()
            n.title = tr("HolySteps reminder")
            n.body = tr(body)
            n.sound = .default
            n.threadIdentifier = "cycle"
            n.userInfo = ["route": "cycle"]
            let comps = repeatsDaily
                ? Calendar.current.dateComponents([.hour, .minute], from: date)
                : Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            let trig = UNCalendarNotificationTrigger(dateMatching: comps, repeats: repeatsDaily)
            c.add(UNNotificationRequest(identifier: id, content: n, trigger: trig))
            NotificationBudget.trimSoon()
        }
    }
    static func cancel(_ ids: [String]) { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids) }
}

private struct Chip: View {
    let label: String
    var on = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            D(label).font(.hs(12, .semibold)).foregroundStyle(on ? HS.text : HS.textMuted)
                .padding(.horizontal, 11).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12).fill(HS.gold.opacity(on ? 0.25 : 0.06)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.gold.opacity(on ? 0.9 : 0.25), lineWidth: 1))
        }.buttonStyle(.plain)
    }
}

private func short(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day().locale(I18n.shared.locale)) }

// MARK: - Fertility signs

final class FertilitySigns: ObservableObject {
    static let shared = FertilitySigns()
    static let mucus: [(String, Int)] = [("Dry", 0), ("Sticky", 1), ("Creamy", 2), ("Watery", 3), ("Egg white (stretchy)", 4)]

    /// date -> waking temperature °F (94-101.5)
    @Published private(set) var bbt: [String: Double] { didSet { SecureStore.set(bbt, forKey: "signsBBT") } }
    /// date -> mucus index 0-4
    @Published private(set) var mucusDay: [String: Int] { didSet { SecureStore.set(mucusDay, forKey: "signsMucus") } }
    @Published private(set) var lhPositive: Set<String> { didSet { SecureStore.set(Array(lhPositive), forKey: "signsLH") } }
    /// date -> sex that day (Android's CycleSigns.Sex: None, Protected, Unprotected)
    @Published private(set) var sexDay: [String: Int] = SecureStore.get([String: Int].self, forKey: "signsSex") ?? [:] { didSet { SecureStore.set(sexDay, forKey: "signsSex") } }
    static let sexOptions = ["None", "Protected", "Unprotected"]

    private init() {
        // Temperature, mucus and ovulation-test results are health data; migrate an older plaintext save once.
        if let v = SecureStore.get([String: Double].self, forKey: "signsBBT") {
            bbt = v
        } else {
            let legacy = UserDefaults.hs.dictionary(forKey: "signsBBT") as? [String: Double] ?? [:]
            bbt = legacy
            if !legacy.isEmpty { SecureStore.set(legacy, forKey: "signsBBT") }
        }
        if let v = SecureStore.get([String: Int].self, forKey: "signsMucus") {
            mucusDay = v
        } else {
            let legacy = UserDefaults.hs.dictionary(forKey: "signsMucus") as? [String: Int] ?? [:]
            mucusDay = legacy
            if !legacy.isEmpty { SecureStore.set(legacy, forKey: "signsMucus") }
        }
        if let v = SecureStore.get([String].self, forKey: "signsLH") {
            lhPositive = Set(v)
        } else {
            let legacy = UserDefaults.hs.stringArray(forKey: "signsLH") ?? []
            lhPositive = Set(legacy)
            if !legacy.isEmpty { SecureStore.set(legacy, forKey: "signsLH") }
        }
    }

    func setTemp(_ f: Double?, day: String = AppStore.dayKey()) {
        if let f, (94.0...101.5).contains(f) { bbt[day] = (f * 10).rounded() / 10 } else { bbt[day] = nil }
    }
    func setMucus(_ i: Int?) { mucusDay[AppStore.dayKey()] = i }
    func setSex(_ i: Int?) { sexDay[AppStore.dayKey()] = i }
    func toggleLH() { let k = AppStore.dayKey(); if lhPositive.contains(k) { lhPositive.remove(k) } else { lhPositive.insert(k) } }
    func erase() { bbt = [:]; mucusDay = [:]; lhPositive = []; sexDay = [:] }

    enum Source: String { case lh = "your ovulation test", bbt = "your temperature shift", mucus = "your mucus peak", calendar = "your cycle dates" }

    private static func k(_ d: Date) -> String { AppStore.dayKey(d) }

    /// Three readings in a row above the highest of the six before them, the third at least 0.36 °F (0.2 °C) above it.
    func bbtShift(from: String, to: String) -> String? {
        let t = bbt.filter { $0.key >= from && $0.key <= to }.sorted { $0.key < $1.key }
        guard t.count >= 9 else { return nil }
        for i in 6...(t.count - 3) {
            let cover = t[(i - 6)..<i].map(\.value).max() ?? 0
            if (0...2).allSatisfy({ t[i + $0].value > cover }) && t[i + 2].value >= cover + 0.36 { return t[i].key }
        }
        return nil
    }

    /// The best ovulation estimate near [predicted]: a positive LH test beats a temperature shift, which beats the mucus peak.
    func ovulation(predicted: Date) -> (Date, Source) {
        let pk = Self.k(predicted)
        let near = lhPositive.filter { d in
            guard let x = AppStore.date(fromKey: d) else { return false }
            return (-7...5).contains(CycleLogic.days(predicted, x))
        }.max()
        if let near, let d = AppStore.date(fromKey: near) { return (CycleLogic.plus(d, 1), .lh) }
        let from = Self.k(CycleLogic.plus(predicted, -10)), to = Self.k(CycleLogic.plus(predicted, 8))
        if let first = bbtShift(from: from, to: to), let d = AppStore.date(fromKey: first) { return (CycleLogic.plus(d, -1), .bbt) }
        let inWin = mucusDay.filter { $0.key >= from && $0.key <= to }
        if let best = inWin.values.max(), best >= 3, let day = inWin.filter({ $0.value == best }).keys.max(),
           let d = AppStore.date(fromKey: day) { return (d, .mucus) }
        _ = pk
        return (predicted, .calendar)
    }
}

struct FertilitySignsCard: View {
    @ObservedObject private var s = FertilitySigns.shared
    let predictedOvulation: Date?
    @State private var temp = ""

    var body: some View { TeenGuard(screen: "FertilitySignsCard") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        let today = AppStore.dayKey()
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                T("🌡️ Fertility signs today").font(.hs(15, .bold)).foregroundStyle(HS.text)
                T("Temperature on waking, before getting up. Your signs sharpen the ovulation estimate.").font(.hs(12)).foregroundStyle(HS.textMuted)
                HStack {
                    TextField("°F", text: $temp).keyboardType(.decimalPad).textFieldStyle(.roundedBorder).frame(width: 90)
                    Button { s.setTemp(Double(temp.replacingOccurrences(of: ",", with: "."))) } label: { T("Save temp").font(.hs(13, .semibold)).foregroundStyle(HS.gold) }
                    if let t = s.bbt[today] { D(String(format: "%.1f °F", t)).font(.hs(12)).foregroundStyle(HS.textMuted) }
                }
                T("Cervical mucus").font(.hs(11, .semibold)).foregroundStyle(HS.textMuted)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(0..<FertilitySigns.mucus.count, id: \.self) { i in
                            let on = s.mucusDay[today] == i
                            Chip(label: tr(FertilitySigns.mucus[i].0), on: on) { s.setMucus(on ? nil : i) }
                        }
                    }
                }
                Button { s.toggleLH() } label: {
                    T(s.lhPositive.contains(today) ? "✓ Positive ovulation test today (tap to undo)" : "🧪 Got a positive ovulation test today? Tap to log it")
                        .font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                }
                if let p = predictedOvulation {
                    let (ov, src) = s.ovulation(predicted: p)
                    D(tr("Ovulation estimate: \(short(ov)), from \(tr(src.rawValue)).")).font(.hs(11)).foregroundStyle(HS.textMuted)
                }
                T("Not a method of birth control. Cycles shift, sperm can live up to 5 days, and no day is fully safe.").font(.hs(10)).foregroundStyle(HS.textSubtle)
            }
        }
        .onAppear { if let t = s.bbt[today] { temp = String(format: "%.1f", t) } }
    }
}

// MARK: - Birth control

enum BcMethod: String, CaseIterable, Identifiable {
    case none = "NONE", combined = "COMBINED", minipill = "MINIPILL", drosp = "DROSP", patch = "PATCH", ring = "RING", shot = "SHOT", iud = "IUD", copperIud = "COPPER_IUD", implant = "IMPLANT"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "None"; case .combined: return "Combined pill"; case .minipill: return "Progestin-only pill"
        case .drosp: return "Drospirenone pill (Slynd)"; case .patch: return "Patch"; case .ring: return "Ring"
        case .shot: return "Shot (Depo-Provera)"; case .iud: return "Hormonal IUD"; case .copperIud: return "Copper IUD"; case .implant: return "Implant"
        }
    }
    var isPill: Bool { self == .combined || self == .minipill || self == .drosp }
    var isIud: Bool { self == .iud || self == .copperIud }
    /// A hormonal method (everything but none and the copper IUD): ovulation dates and fertility chances are hidden,
    /// because the method stops or changes ovulation (ACOG, CDC). The stored value of the hormonal IUD stays "IUD".
    var hormonal: Bool { self != .none && self != .copperIud }
    /// Pill, patch and ring: the monthly bleed is a withdrawal bleed, not a period.
    var withdrawalBleed: Bool { self == .combined || self == .drosp || self == .patch || self == .ring }
    /// Why the Cycle tab looks different on this method (ACOG, NHS, CDC), and when to call a clinician.
    var cycleNote: String? {
        switch self {
        case .none: return nil
        case .combined, .drosp, .patch, .ring:
            return "Your method stops ovulation, so HolySteps doesn't show ovulation or fertile days. The bleed in your break week is a withdrawal bleed, not a period. Call your clinician if you miss bleeds and may have missed doses, or have bleeding that worries you."
        case .shot, .implant:
            return "Your method stops ovulation, so HolySteps doesn't show ovulation or fertile days. Irregular bleeding or no bleeding at all is common on it. Call your clinician about heavy or long bleeding."
        case .minipill, .iud:
            return "Your method works mainly by thickening cervical mucus, and ovulation may still happen at unpredictable times, so HolySteps doesn't show ovulation or fertile days. Lighter or irregular bleeding is common. Call your clinician about heavy bleeding or pelvic pain."
        case .copperIud:
            return "A copper IUD doesn't stop ovulation, so your cycle predictions stay on. Dates alone never tell you a day is safe; your IUD is your birth control. Periods can be heavier at first."
        }
    }
}

final class BirthControl: ObservableObject {
    static let shared = BirthControl()
    private let d = UserDefaults.hs
    @Published var method: BcMethod { didSet { SecureStore.set(method == .none ? String?.none : method.rawValue, forKey: "bcMethod"); reschedule() } }
    @Published var start: Date? { didSet { SecureStore.set(start?.timeIntervalSince1970, forKey: "bcStart"); reschedule() } }
    /// Reminder time, minutes after midnight.
    @Published var minute: Int { didSet { d.set(minute, forKey: "bcMinute"); reschedule() } }
    @Published var activeDays: Int { didSet { d.set(activeDays, forKey: "bcActive") } }
    @Published var years: Int { didSet { d.set(years, forKey: "bcYears"); reschedule() } }
    @Published private(set) var takenDay: String { didSet { d.set(takenDay, forKey: "bcTaken") } }

    private init() {
        // The method and its start date are health data: sealed at rest (SecureStore), older plain copies sealed on first read.
        method = BcMethod(rawValue: SecureStore.load(String.self, forKey: "bcMethod") ?? "") ?? .none
        let s = SecureStore.load(Double.self, forKey: "bcStart") ?? 0; start = s > 0 ? Date(timeIntervalSince1970: s) : nil
        minute = d.object(forKey: "bcMinute") as? Int ?? 21 * 60
        activeDays = d.object(forKey: "bcActive") as? Int ?? 21
        years = d.object(forKey: "bcYears") as? Int ?? 8
        takenDay = d.string(forKey: "bcTaken") ?? ""
    }

    var takenToday: Bool { takenDay == AppStore.dayKey() }
    func markTaken() {
        takenDay = AppStore.dayKey()
        // Today's reminder and its 2-hour follow-up aren't needed any more.
        let ids = ["bc.\(takenDay)", "bc.f.\(takenDay)"]
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
    }
    func undoTaken() { takenDay = AppStore.dayKey(Date().addingTimeInterval(-86400)); reschedule() }

    /// The "Taken" button on a birth control reminder (what she uses never shows on the lock screen).
    static let category = "BC"
    static let takenAction = "BC_TAKEN"

    /// The reminders to come, one per event as on Android: a pill each day for the next week (with a follow-up 2 hours
    /// later until it's marked taken), patch days 1, 8, 15 and 22, ring days 1 and 22, the shot at 12, 13 and 15 weeks,
    /// and an IUD or implant 30 days before and on its replacement date. Pure, for tests: (identifier, day, minute).
    static func events(method: BcMethod, start: Date?, minute: Int, years: Int, takenToday: Bool, now: Date = Date()) -> [(id: String, day: Date, minute: Int)] {
        let today = Calendar.current.startOfDay(for: now)
        var out: [(String, Date, Int)] = []
        func add(_ day: Date, _ m: Int, _ followUp: Bool = false) {
            guard let at = Notify.date(day, minute: m), at > now else { return }
            out.append(((followUp ? "bc.f." : "bc.") + AppStore.dayKey(day), day, m))
        }
        func cycleDay(_ day: Date) -> Int? { start.map { ((CycleLogic.days($0, day) % 28) + 28) % 28 + 1 } }
        switch method {
        case .none: break
        case .combined, .minipill, .drosp:
            for i in 0..<7 {
                let day = CycleLogic.plus(today, i)
                if i == 0 && takenToday { continue }
                add(day, minute); add(day, minute + 120, true)
            }
        case .patch, .ring:
            let days: Set<Int> = method == .patch ? [1, 8, 15, 22] : [1, 22]
            for i in 0..<35 { let day = CycleLogic.plus(today, i); if let c = cycleDay(day), days.contains(c) { add(day, minute) } }
        case .shot:
            if let start { for w in [84, 91, 105] { add(CycleLogic.plus(start, w), minute) } }
        case .iud, .copperIud, .implant:
            if let start { let due = CycleLogic.plus(start, years * 365); add(CycleLogic.plus(due, -30), minute); add(due, minute) }
        }
        return out.map { (id: $0.0, day: $0.1, minute: $0.2) }
    }

    /// 1-based day in a 28-day pack or patch/ring cycle.
    func cycleDay(_ day: Date = Date()) -> Int? {
        guard let start else { return nil }
        let n = CycleLogic.days(start, day)
        return ((n % 28) + 28) % 28 + 1
    }
    func pillActive(_ dday: Int) -> Bool {
        switch method { case .combined: return dday <= activeDays; case .drosp: return dday <= 24; default: return true }
    }

    var todayTask: String? {
        let today = Date()
        switch method {
        case .none: return nil
        case .combined, .drosp:
            guard let dd = cycleDay() else { return "Take today's pill" }
            return pillActive(dd) ? "Take today's pill (day \(dd) of 28)" : "Inactive pill today (day \(dd) of 28). Keep the habit."
        case .minipill: return "Take today's pill, at the same time every day"
        case .patch:
            switch cycleDay() { case 1: return "Put on a new patch"; case 8, 15: return "Change your patch today"; case 22: return "Take off your patch: patch-free week"; default: return nil }
        case .ring:
            switch cycleDay() { case 1: return "Insert a new ring"; case 22: return "Remove your ring: ring-free week"; default: return nil }
        case .shot:
            guard let start else { return nil }
            let n = CycleLogic.days(start, today)
            return n == 84 ? "Your next shot is due in a week. Book it." : n == 91 ? "Your shot is due today" : n == 105 ? "Your shot is 2 weeks late. Get it this week." : nil
        case .iud, .copperIud, .implant:
            guard let start else { return nil }
            let due = CycleLogic.plus(start, years * 365), n = CycleLogic.days(today, due)
            return n == 30 ? "Your \(method.label) is due to be replaced in 30 days" : n == 0 ? "Your \(method.label) is due to be replaced today" : nil
        }
    }

    var nextLine: String? {
        guard let start else { return nil }
        let today = Date(), dd = cycleDay() ?? 1
        switch method {
        case .patch:
            let next = [1, 8, 15, 22, 29].first { $0 > dd } ?? 29
            return "Next: \(next == 22 ? "patch off" : "new patch") \(short(CycleLogic.plus(today, next - dd)))"
        case .ring: return dd < 22 ? "Ring out \(short(CycleLogic.plus(today, 22 - dd)))" : "New ring in \(short(CycleLogic.plus(today, 29 - dd)))"
        case .shot: return "Next shot due \(short(CycleLogic.plus(start, 91))) (on time up to \(short(CycleLogic.plus(start, 105))))"
        case .iud, .copperIud, .implant: return "Replace by \(CycleLogic.plus(start, years * 365).formatted(date: .numeric, time: .omitted))"
        default: return nil
        }
    }

    /// Hours since today's active pill was due, when it isn't marked taken (yesterday's untaken pill counts from its time).
    var hoursLate: Double {
        guard method.isPill, !takenToday else { return 0 }
        let cal = Calendar.current
        let dueToday = cal.date(byAdding: .minute, value: minute, to: cal.startOfDay(for: Date())) ?? Date()
        var due = dueToday
        if takenDay != AppStore.dayKey(Date().addingTimeInterval(-86400)) && !takenDay.isEmpty { due = dueToday.addingTimeInterval(-86400) }
        if let dd = cycleDay(due), !pillActive(dd) { return 0 }
        return max(0, Date().timeIntervalSince(due) / 3600)
    }

    var missedHelp: String? {
        let h = hoursLate
        switch method {
        case .combined:
            if h <= 0 { return nil }
            return h < 48 ? "Take the missed pill now, even if that means two today, then keep going as usual. No backup is needed."
                : "Two or more pills missed: take the most recent missed pill now and throw away the other missed ones. Keep going as usual. Use condoms or avoid sex until you've taken 7 active pills in a row. If this happened in the last week of active pills, skip the inactive pills and start a new pack. If it was the first week and you had sex without a condom in the last 5 days, ask about emergency contraception."
        case .minipill:
            return h > 3 ? "More than 3 hours late counts as missed: take one pill now and the next at your usual time. Use condoms or avoid sex for the next 2 days. If you had sex without a condom, ask about emergency contraception." : nil
        case .drosp:
            if h <= 0 { return nil }
            return h < 48 ? "Take the missed pill now, then keep going as usual. No backup is needed."
                : "Two or more missed (48 hours or more): take the last missed pill now and keep going with the pack. Use condoms or avoid sex until you've taken 7 active pills in a row. If this was the first week and you had sex without a condom, ask about emergency contraception."
        default: return nil
        }
    }

    var lateHelp: String? {
        switch method {
        case .patch: return "Patch late or fell off for less than 48 hours: put on a new one now, no backup needed. 48 hours or more: put one on now and use condoms for 7 days."
        case .ring: return "Ring out or late for less than 48 hours: put it in now, no backup needed. 48 hours or more: put it in now and use condoms for 7 days."
        case .shot: return "The shot works for up to 15 weeks. Later than that, you can still get it if pregnancy is ruled out. Use condoms for 7 days after."
        default: return nil
        }
    }

    func reschedule() {
        let c = UNUserNotificationCenter.current()
        // Same real signal CycleNotice and Home's feeling chips use (the account's own gender): a birth control
        // reminder never fires for a male account, even if a method were ever set.
        let events = UserDefaults.hs.string(forKey: "gender") == "male" ? [] : Self.events(method: method, start: start, minute: minute, years: years, takenToday: takenToday)
        c.getPendingNotificationRequests { reqs in
            c.removePendingNotificationRequests(withIdentifiers: reqs.map(\.identifier).filter { $0.hasPrefix("bc.") || $0 == "bc-daily" })
            guard !events.isEmpty else { return }
            Notify.whenAuthorized {
                for e in events {
                    let n = UNMutableNotificationContent()
                    n.title = tr("HolySteps reminder")
                    n.body = tr("Tap to see your Women tab.")
                    n.sound = .default
                    n.threadIdentifier = "cycle"
                    n.categoryIdentifier = BirthControl.category
                    n.userInfo = ["route": "cycle"]
                    c.add(UNNotificationRequest(identifier: e.id, content: n,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: Notify.components(e.day, minute: e.minute), repeats: false)))
                }
                NotificationBudget.trimSoon()
            }
        }
    }
    func erase() {
        method = .none; start = nil; takenDay = ""
        for k in ["bcMinute", "bcActive", "bcYears", "bcTaken"] { d.removeObject(forKey: k) }
        WomenReminders.cancel(["bc-daily"])
    }
}

/// Android's BirthControlCard: daily pill, patch/ring weeks, the shot every 13 weeks, IUD/implant replacement, with CDC
/// missed-dose help.
struct BirthControlCard: View {
    @ObservedObject private var bc = BirthControl.shared
    @State private var editing = false

    private func clock(_ m: Int) -> String {
        let d = Calendar.current.date(byAdding: .minute, value: m, to: Calendar.current.startOfDay(for: Date())) ?? Date()
        return d.formatted(date: .omitted, time: .shortened)
    }
    private var startLabel: String {
        switch bc.method {
        case .combined, .drosp: return "Pack started"
        case .minipill: return "Started"
        case .patch: return "First patch of this cycle"
        case .ring: return "Ring inserted"
        case .shot: return "Last shot"
        default: return "Placed on"
        }
    }
    private func shift(_ days: Int) {
        let base = bc.start ?? Calendar.current.startOfDay(for: Date())
        bc.start = min(Calendar.current.startOfDay(for: Date()), CycleLogic.plus(base, days))
    }

    var body: some View { TeenGuard(screen: "BirthControlCard") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    T("💊 Birth control").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                    Spacer()
                    Button { editing.toggle() } label: { T(editing ? "Done" : (bc.method == .none ? "Set up" : "Edit")).font(.hs(12)).foregroundStyle(HS.gold) }
                        .buttonStyle(.plain)
                }
                if bc.method != .none { NotificationsOffNote().padding(.top, 6) }
                if bc.method == .none && !editing {
                    T("Reminders for the pill, patch, ring, shot, IUD, or implant — private, free, on your phone only.").font(.hs(11)).foregroundStyle(HS.textMuted)
                }
                if editing {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(BcMethod.allCases) { m in
                                Chip(label: tr(m.label), on: bc.method == m) {
                                    if bc.start == nil && m != .none { bc.start = Calendar.current.startOfDay(for: Date()) }
                                    if m == .implant { bc.years = 5 } else if m == .iud { bc.years = 8 } else if m == .copperIud { bc.years = 10 }
                                    bc.method = m
                                }
                            }
                        }
                    }
                    .padding(.top, 8)
                    if bc.method != .none {
                        HStack(spacing: 6) {
                            D(tr(startLabel) + ": " + (bc.start ?? Date()).formatted(date: .numeric, time: .omitted)).font(.hs(12)).foregroundStyle(HS.textSecondary)
                            Spacer()
                            Chip(label: tr("−1 day")) { shift(-1) }
                            Chip(label: tr("+1 day")) { shift(1) }
                        }
                        .padding(.top, 8)
                        if bc.method == .shot || bc.method.isIud || bc.method == .implant {
                            HStack(spacing: 6) {
                                Chip(label: tr("−1 month")) { shift(-30) }
                                if bc.method != .shot { Chip(label: tr("−1 year")) { shift(-365) } }
                            }
                            .padding(.top, 4)
                        }
                        if bc.method == .combined {
                            HStack(spacing: 6) {
                                T("Active pills").font(.hs(11)).foregroundStyle(HS.textMuted)
                                ForEach([21, 24, 28], id: \.self) { d in Chip(label: "\(d)", on: bc.activeDays == d) { bc.activeDays = d } }
                            }
                            .padding(.top, 6)
                        }
                        if bc.method.isIud || bc.method == .implant {
                            HStack(spacing: 6) {
                                T("Lasts").font(.hs(11)).foregroundStyle(HS.textMuted)
                                ForEach(bc.method == .implant ? [3, 5] : bc.method == .copperIud ? [10, 12] : [3, 5, 8], id: \.self) { y in Chip(label: tr("\(y) yr"), on: bc.years == y) { bc.years = y } }
                            }
                            .padding(.top, 6)
                            T(bc.method == .iud ? "Check your card: Skyla 3, Kyleena 5, Mirena & Liletta 8." : bc.method == .copperIud ? "Paragard is approved for 10 years; some clinicians use it up to 12." : "Nexplanon is FDA-approved for 5 years (since Jan 2026). Older cards may say 3.")
                                .font(.hs(10)).foregroundStyle(HS.textMuted)
                        }
                        HStack(spacing: 6) {
                            D(tr("Remind at") + " " + clock(bc.minute)).font(.hs(12)).foregroundStyle(HS.textSecondary)
                            Spacer()
                            Chip(label: "−30m") { bc.minute = (bc.minute - 30 + 1440) % 1440 }
                            Chip(label: "+30m") { bc.minute = (bc.minute + 30) % 1440 }
                        }
                        .padding(.top, 6)
                    }
                }
                if bc.method != .none && !editing {
                    if bc.method.isPill {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                T(bc.takenToday ? "✓ Taken today" : bc.todayTask ?? "Take today's pill").font(.hs(13, .semibold)).foregroundStyle(bc.takenToday ? HS.body : HS.text)
                                D(tr("Reminder") + " " + clock(bc.minute) + (bc.method == .minipill ? " · " + tr("3-hour window") : "")).font(.hs(11)).foregroundStyle(HS.textMuted)
                            }
                            Spacer()
                            if bc.takenToday {
                                Button { bc.undoTaken() } label: { T("Undo").font(.hs(11)).foregroundStyle(HS.gold) }.buttonStyle(.plain)
                            } else {
                                Chip(label: tr("Taken")) { bc.markTaken() }
                            }
                        }
                        .padding(.top, 6)
                        if let help = bc.missedHelp {
                            InsightBubble(text: tr("Missed a pill?") + " " + tr(help)).padding(.top, 8)
                        }
                    } else {
                        if let t = bc.todayTask { T(t).font(.hs(13, .semibold)).foregroundStyle(HS.text).padding(.top, 6) }
                        if let n = bc.nextLine { D(tr(n)).font(.hs(11)).foregroundStyle(HS.textMuted) }
                        if let late = bc.lateHelp { D(tr("If you're late:") + " " + tr(late)).font(.hs(10)).foregroundStyle(HS.textMuted).padding(.top, 4) }
                    }
                    T("Follows CDC guidance. Your clinician's instructions come first.").font(.hs(10)).foregroundStyle(HS.textMuted).padding(.top, 6)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Period products and the heavy-bleeding check

final class PeriodProducts: ObservableObject {
    static let shared = PeriodProducts()
    static let all: [(id: String, label: String, emoji: String)] = [("pad", "Pad", "🩹"), ("tampon", "Tampon", "🌸"), ("cup", "Cup", "🍷"), ("disc", "Disc", "💿"), ("underwear", "Period underwear", "🩲")]
    static func collects(_ p: String) -> Bool { p == "cup" || p == "disc" }
    /// FDA: tampons 8 hours at most; cups and discs 12. Pads and period underwear: at least every 8.
    static func maxHours(_ p: String) -> Int { collects(p) ? 12 : 8 }
    static func defaultHours(_ p: String) -> Int { ["tampon": 4, "pad": 4, "cup": 8, "disc": 8][p] ?? 6 }

    private let d = UserDefaults.hs
    @Published var using: Set<String> { didSet { SecureStore.set(Array(using).sorted(), forKey: "ppUsing"); if ready { rearm() } } }
    @Published var hours: [String: Int] { didSet { d.set(hours, forKey: "ppHours"); if ready { rearm() } } }
    private var ready = false
    /// [product, epoch seconds, fill], last two days
    @Published private(set) var changes: [[String]] { didSet { SecureStore.set(changes, forKey: "ppChanges") } }
    /// day -> flags ("clots", "double", "night")
    @Published private(set) var flags: [String: [String]] { didSet { SecureStore.set(flags, forKey: "ppFlags") } }

    private init() {
        using = Set(SecureStore.load([String].self, forKey: "ppUsing") ?? [])
        hours = d.dictionary(forKey: "ppHours") as? [String: Int] ?? [:]
        let cut = Date().timeIntervalSince1970 - 48 * 3600
        changes = (SecureStore.load([[String]].self, forKey: "ppChanges") ?? []).filter { (Double($0[safe: 1] ?? "") ?? 0) >= cut }
        flags = SecureStore.load([String: [String]].self, forKey: "ppFlags") ?? [:]
        ready = true
    }

    /// The change/empty reminder for each product in use, counted from its last change (and, for a tampon worn for less
    /// than 8 hours, a second one at 8 hours: the FDA maximum). Products no longer in use lose theirs. Run after every
    /// change, undo, setting change and at each start.
    static let category = "PP"
    struct Due: Equatable { let id: String; let at: Date; let text: String }
    static func dues(using: Set<String>, last: (String) -> Date?, hours: (String) -> Int, now: Date = Date()) -> [Due] {
        var out: [Due] = []
        for p in all.map(\.id) where using.contains(p) {
            guard let l = last(p) else { continue }
            let at = l.addingTimeInterval(Double(hours(p)) * 3600)
            let name = (all.first { $0.id == p }?.label ?? p).lowercased()
            if at > now { out.append(Due(id: "pp-\(p)", at: at, text: collects(p) ? "Time to empty your \(name)." : "Time to change your \(name).")) }
            if p == "tampon" && hours(p) < 8 {
                let max = l.addingTimeInterval(8 * 3600)
                if max > now { out.append(Due(id: "pp-\(p)-max", at: max, text: "8 hours, the FDA maximum: change your tampon now.")) }
            }
        }
        return out
    }

    func rearm(onPeriod: Bool = true) {
        let ids = Self.all.flatMap { ["pp-\($0.id)", "pp-\($0.id)-max"] }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        // Same real signal CycleNotice and Home's feeling chips use (the account's own gender), checked here too so a
        // period-product reminder can never fire for a male account even if "using" were ever non-empty.
        guard UserDefaults.hs.string(forKey: "gender") != "male", remindersOn, onPeriod else { return }
        let due = Self.dues(using: using, last: { self.last($0) }, hours: { self.hoursFor($0) })
        guard !due.isEmpty else { return }
        Notify.whenAuthorized {
            let c = UNUserNotificationCenter.current()
            for x in due {
                let n = UNMutableNotificationContent()
                n.title = tr("HolySteps reminder")
                n.body = tr(x.text)
                n.sound = .default
                n.threadIdentifier = "cycle"
                n.categoryIdentifier = PeriodProducts.category   // with previews hidden the lock screen shows only "HolySteps reminder"
                n.userInfo = ["route": "cycle"]
                c.add(UNNotificationRequest(identifier: x.id, content: n,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(60, x.at.timeIntervalSinceNow), repeats: false)))
            }
            NotificationBudget.trimSoon()
        }
    }

    func hoursFor(_ p: String) -> Int { min(Self.maxHours(p), hours[p] ?? Self.defaultHours(p)) }
    func toggle(_ p: String) {
        if using.contains(p) { using.remove(p) } else {
            using.insert(p)
            // A tampon can't be worn with a cup or disc.
            if p == "tampon" { using.subtract(["cup", "disc"]) }
            if Self.collects(p) { using.remove("tampon") }
        }
    }
    /// Android's PeriodCare.remindersOn: change and empty reminders can be switched off.
    @Published var remindersOn: Bool = UserDefaults.hs.object(forKey: "ppRemindersOn") as? Bool ?? true {
        didSet {
            d.set(remindersOn, forKey: "ppRemindersOn")
            rearm()
        }
    }
    func logChange(_ p: String, fill: String = "") {
        let now = Date()
        changes.append([p, String(now.timeIntervalSince1970), fill])
        if (0...4).contains(Calendar.current.component(.hour, from: now)) { setFlag("night", true) }
        rearm()
    }
    func todayCount(_ p: String) -> Int {
        changes.filter { $0.first == p && Calendar.current.isDateInToday(Date(timeIntervalSince1970: Double($0[safe: 1] ?? "") ?? 0)) }.count
    }
    /// When the next change or empty is due, from the last one logged.
    func nextDue(_ p: String) -> Date? { last(p).map { $0.addingTimeInterval(Double(hoursFor(p)) * 3600) } }
    /// Takes back the last change logged; the reminders count from the change before it again.
    func undoLast() { if !changes.isEmpty { changes.removeLast(); rearm() } }
    func flag(_ k: String) -> Bool { flags[AppStore.dayKey()]?.contains(k) ?? false }
    func setFlag(_ k: String, _ on: Bool) {
        var f = Set(flags[AppStore.dayKey()] ?? [])
        if on { f.insert(k) } else { f.remove(k) }
        flags[AppStore.dayKey()] = Array(f)
    }
    func last(_ p: String) -> Date? { changes.filter { $0.first == p }.compactMap { Double($0[safe: 1] ?? "") }.max().map { Date(timeIntervalSince1970: $0) } }
    var todayCount: Int { changes.filter { Calendar.current.isDateInToday(Date(timeIntervalSince1970: Double($0[safe: 1] ?? "") ?? 0)) }.count }

    /// The CDC heavy menstrual bleeding signs this log can show. [periodDay] is 1 on the first day of bleeding.
    func heavySigns(periodDay: Int) -> [String] {
        var out: [String] = []
        let absorb = changes.filter { !Self.collects($0.first ?? "") }.compactMap { Double($0[safe: 1] ?? "") }.sorted()
        var run = 1
        for i in absorb.indices.dropFirst() {
            run = absorb[i] - absorb[i - 1] <= 75 * 60 ? run + 1 : 1
            if run >= 3 { out.append("Soaking a pad or tampon about every hour for several hours"); break }
        }
        let full = changes.filter { Self.collects($0.first ?? "") && $0[safe: 2] == "Full" }.compactMap { Double($0[safe: 1] ?? "") }.sorted()
        if zip(full, full.dropFirst()).contains(where: { $1 - $0 <= 2 * 3600 }) { out.append("A full cup or disc within 2 hours, more than once") }
        if flag("clots") { out.append("Clots the size of a quarter or larger") }
        if flag("double") { out.append("Needing two products at once to control the flow") }
        if flag("night") { out.append("Waking at night to change") }
        if periodDay > 7 { out.append("Bleeding longer than 7 days") }
        return out
    }
    func erase() { using = []; hours = [:]; changes = []; flags = [:]; d.removeObject(forKey: "ppRemindersOn"); periodEnded() }
    /// Her period is over (or nothing is logged): change and empty reminders stop until the next change is logged.
    func periodEnded() { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: Self.all.flatMap { ["pp-\($0.id)", "pp-\($0.id)-max"] }) }
}


/// Android's PeriodProductsCard: products in use, change/empty reminders, and the CDC heavy-bleeding check.
struct PeriodProductsCard: View {
    @ObservedObject private var pp = PeriodProducts.shared
    @ObservedObject private var log = CycleLog.shared
    let periodDay: Int
    @State private var fillFor: String?
    @State private var showHow = false

    var body: some View {
        let today = pp.changes.filter { Calendar.current.isDateInToday(Date(timeIntervalSince1970: Double($0[safe: 1] ?? "") ?? 0)) }
        GlassCard {
            VStack(alignment: .leading, spacing: 0) {
                T("What are you using today?").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                T("Pick all that apply — a pad as backup with a cup or tampon is fine.").font(.hs(11)).foregroundStyle(HS.textMuted)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) { ForEach(PeriodProducts.all, id: \.id) { p in Chip(label: "\(p.emoji) \(tr(p.label))", on: pp.using.contains(p.id)) { pp.toggle(p.id) } } }
                }
                .padding(.top, 8)
                ForEach(PeriodProducts.all.filter { pp.using.contains($0.id) }, id: \.id) { p in
                    let verb = PeriodProducts.collects(p.id) ? "Emptied" : "Changed"
                    let due = pp.nextDue(p.id)
                    let overdue = due.map { $0 < Date() } ?? false
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                D("\(p.emoji) \(tr(p.label)) · \(tr(verb).lowercased()) \(pp.todayCount(p.id))× " + tr("today")).font(.hs(13, .semibold)).foregroundStyle(HS.text)
                                D(due == nil ? tr("Tap when you put a fresh one in")
                                  : overdue ? tr("⏰ Due now — it's been over \(pp.hoursFor(p.id)) h")
                                  : tr("Next reminder") + " " + due!.formatted(date: .omitted, time: .shortened))
                                    .font(.hs(11)).foregroundStyle(overdue ? Color(hex: 0xF43F5E) : HS.textMuted)
                            }
                            Spacer()
                            Chip(label: tr(verb)) { if PeriodProducts.collects(p.id) { fillFor = p.id } else { pp.logChange(p.id) } }
                        }
                        if fillFor == p.id {
                            T("How full was it?").font(.hs(11)).foregroundStyle(HS.textMuted)
                            HStack(spacing: 6) { ForEach(["¼", "½", "¾", "Full"], id: \.self) { f in Chip(label: f) { pp.logChange(p.id, fill: f); fillFor = nil } } }
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 4) {
                                T("Remind every").font(.hs(11)).foregroundStyle(HS.textMuted)
                                ForEach([2, 3, 4, 6, 8, 10, 12].filter { $0 <= PeriodProducts.maxHours(p.id) }, id: \.self) { h in
                                    Chip(label: "\(h)h", on: pp.hoursFor(p.id) == h) { pp.hours[p.id] = h }
                                }
                            }
                        }
                        if p.id == "tampon" { T("Use the lowest absorbency you need. Never more than 8 hours — toxic shock risk.").font(.hs(10)).foregroundStyle(HS.textMuted) }
                        if PeriodProducts.collects(p.id) { T("Empty at least every 12 hours. Wash hands before and after; rinse and reinsert.").font(.hs(10)).foregroundStyle(HS.textMuted) }
                    }
                    .padding(.top, 10)
                }
                if !today.isEmpty {
                    Button { pp.undoLast() } label: { T("Undo last").font(.hs(11)).foregroundStyle(HS.gold) }.buttonStyle(.plain).padding(.top, 6)
                }
                // Heavy-bleeding check (CDC)
                T("Any of these today?").font(.hs(11)).foregroundStyle(HS.textMuted).padding(.top, 12)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach([("clots", "Clots ≥ a quarter"), ("double", "Doubling up"), ("night", "Changed overnight")], id: \.0) { k, l in
                            Chip(label: tr(l), on: pp.flag(k)) { pp.setFlag(k, !pp.flag(k)) }
                        }
                    }
                }
                let signs = pp.heavySigns(periodDay: periodDay)
                if !signs.isEmpty {
                    InsightBubble(text: tr("These can be signs of heavy menstrual bleeding:") + " " + signs.map { tr($0) }.joined(separator: "; ")
                                  + ". " + tr("It's common and treatable — call your doctor. Dizzy, faint, short of breath, or chest pain? Get emergency care now."))
                        .padding(.top, 8)
                } else if log.flow[AppStore.dayKey()] == "Heavy" || log.flow[AppStore.dayKey()] == "Very heavy" {
                    InsightBubble(text: "Heavy today. If you soak a pad or tampon every hour for several hours, or bleed over 7 days, tell your doctor.").padding(.top, 8)
                }
                if pp.remindersOn && !pp.using.isEmpty { NotificationsOffNote().padding(.top, 6) }
                HStack {
                    Button { pp.remindersOn.toggle() } label: {
                        T(pp.remindersOn ? "🔔 Change reminders on" : "🔕 Change reminders off").font(.hs(11)).foregroundStyle(HS.textMuted)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Button { withAnimation { showHow.toggle() } } label: {
                        T(showHow ? "Hide guide" : "How each one works").font(.hs(11)).foregroundStyle(HS.gold)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 10)
                if showHow {
                    ForEach([
                        "🩹 Pad — sticks inside underwear. Change every 4–8 hours or when full. Good alone, overnight, or as backup.",
                        "🌸 Tampon — goes inside and absorbs. Lowest absorbency you need, change every 4–8 hours, never over 8.",
                        "🍷 Cup — folds, sits low in the vaginal canal and collects. Empty every 8–12 hours. Reusable for years.",
                        "💿 Disc — sits higher, tucked behind the pubic bone. Empty every 8–12 hours. Can be worn during sex.",
                        "🩲 Period underwear — absorbent layer built in. Change when full; rinse cold, then wash.",
                        "Together: pad or period underwear + tampon, cup, or disc is fine as backup. Never a tampon with a cup or disc.",
                    ], id: \.self) { T($0).font(.hs(11)).foregroundStyle(HS.textSecondary).padding(.vertical, 2) }
                    .padding(.top, 6)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Pregnancy mode

final class PregnancyMode: ObservableObject {
    static let shared = PregnancyMode()
    @Published var due: Date? { didSet { SecureStore.set(due?.timeIntervalSince1970, forKey: "pregnancyDue") } }
    private init() {
        // A pregnancy due date is health data; migrate an older plaintext save once.
        if let t = SecureStore.get(Double.self, forKey: "pregnancyDue") {
            due = t > 0 ? Date(timeIntervalSince1970: t) : nil
        } else {
            let t = UserDefaults.hs.double(forKey: "pregnancyDue")
            due = t > 0 ? Date(timeIntervalSince1970: t) : nil
            if t > 0 { SecureStore.set(t, forKey: "pregnancyDue") }
        }
    }
    var on: Bool { due != nil }
    static func dueFromLastPeriod(_ lmp: Date) -> Date { CycleLogic.plus(lmp, 280) }

    /// Completed weeks pregnant (ACOG: the due date is 40 weeks 0 days); the first six days count as week 1.
    var week: Int? {
        guard let due else { return nil }
        let daysIn = 280 - CycleLogic.days(Date(), due)
        guard (0...(43 * 7 - 1)).contains(daysIn) else { return nil }
        return min(42, max(1, daysIn / 7))
    }
    func end() { due = nil }

    struct Week { let size, baby, you: String }
    static func week(_ w: Int) -> Week {
        let t: [Int: (String, String, String)] = [
            4: ("a poppy seed", "The embryo has just settled into the womb.", "A missed period and a positive test. Book your first prenatal visit."),
            5: ("a sesame seed", "The heart is starting to form.", "Tiredness and tender breasts are common."),
            6: ("a lentil", "A tiny heartbeat may show on an ultrasound.", "Morning sickness often starts now. Small, frequent meals help."),
            7: ("a blueberry", "Arms and legs are budding.", "You may need the bathroom more often."),
            8: ("a raspberry", "Fingers and toes are forming.", "Nausea and fatigue may peak around now."),
            9: ("a cherry", "All the main organs have started to form.", "Mood swings are normal; be gentle with yourself."),
            10: ("a strawberry", "Baby can bend arms and legs.", "Your first prenatal tests may be around now."),
            11: ("a fig", "Baby's head is almost half its length.", "Energy may start to return soon."),
            12: ("a lime", "Reflexes are developing.", "The chance of miscarriage drops a lot after this week."),
            13: ("a lemon", "Fingerprints are forming.", "Welcome to the second trimester."),
            14: ("a peach", "Baby can make faces.", "Many people feel better and more energetic now."),
            15: ("an apple", "Baby is sensing light.", "Gentle exercise like walking is great for you both."),
            16: ("an avocado", "Baby's bones are hardening from soft cartilage.", "You may start to show."),
            17: ("a turnip", "Fat is starting to form under the skin.", "Sleeping on your side gets more comfortable now."),
            18: ("a bell pepper", "Baby can hear sounds.", "You may feel the first flutters."),
            19: ("a mango", "A protective coating covers baby's skin.", "Mild aches in the belly and back are common."),
            20: ("a banana", "Halfway there!", "The anatomy scan is often around now."),
            21: ("a carrot", "Baby is swallowing and tasting.", "Kicks get stronger."),
            22: ("a papaya", "Baby's senses are sharpening.", "Stretch marks may appear; moisturizing helps comfort."),
            23: ("a grapefruit", "Baby can hear your voice.", "Swollen ankles are common; put your feet up."),
            24: ("an ear of corn", "Lungs are developing quickly.", "The glucose screening is often between weeks 24 and 28."),
            25: ("a cauliflower", "Baby is gaining fat.", "Heartburn is common; smaller meals help."),
            26: ("a head of lettuce", "Eyes are starting to open.", "Back aches may increase; a pregnancy pillow can help."),
            27: ("a rutabaga", "Baby has sleep and wake cycles.", "The Tdap vaccine is recommended between weeks 27 and 36 of every pregnancy."),
            28: ("an eggplant", "Baby can blink.", "Start counting kicks once a day, as your doctor advises."),
            29: ("a butternut squash", "Muscles and lungs keep maturing.", "You may feel short of breath; slow down and rest."),
            30: ("a cabbage", "Baby is about 3 pounds.", "Sleep may get harder; extra pillows help."),
            31: ("a coconut", "Baby can turn their head.", "Practice contractions (Braxton Hicks) may start."),
            32: ("a jicama", "Toenails and fingernails have grown.", "Visits may get more frequent. From September to January, ask about the RSV vaccine (weeks 32 to 36)."),
            33: ("a pineapple", "Bones are hardening, except the skull.", "Think about your birth plan."),
            34: ("a cantaloupe", "Lungs are nearly ready.", "Pack your hospital bag."),
            35: ("a honeydew melon", "Baby is filling out.", "Group B strep testing is often weeks 36 to 37."),
            36: ("a head of romaine", "Baby may settle head down.", "Visits are now usually weekly."),
            37: ("a bunch of chard", "Baby is early term.", "Know the signs of labor and when to call."),
            38: ("a leek", "Baby is practicing breathing.", "Rest as much as you can."),
            39: ("a mini watermelon", "Baby is full term.", "Any day now."),
            40: ("a small pumpkin", "Your due date!", "Only about 1 in 20 babies arrive on the due date; you're close."),
        ]
        if w <= 3 { return Week(size: "a poppy seed", baby: "Your body is getting ready; conception happens around week 2.", you: "You may not feel anything yet. Start a prenatal vitamin with folic acid if you haven't.") }
        if let x = t[w] { return Week(size: x.0, baby: x.1, you: x.2) }
        return Week(size: "a watermelon", baby: "Baby is past the due date.", you: "Your doctor or midwife will talk with you about next steps.")
    }

    /// CDC Hear Her urgent maternal warning signs, plus regular contractions before 37 weeks (preterm labor).
    static let warning = "Get medical care right away for: a headache that won't go away or gets worse, dizziness or fainting, vision changes, a fever of 100.4°F or higher, extreme swelling of your hands or face, trouble breathing, chest pain or a racing heartbeat, severe nausea and vomiting, severe belly pain that doesn't go away, overwhelming tiredness, bleeding or fluid leaking from the vagina, a swollen, red or painful leg, regular contractions before 37 weeks, your baby moving less than usual, or thoughts of harming yourself or your baby. Call your local emergency number for chest pain, trouble breathing, fainting or a seizure."
}

struct PregnancyCard: View {
    @ObservedObject private var p = PregnancyMode.shared
    var body: some View { TeenGuard(screen: "PregnancyCard") { teenGuardedBody } }
    @ViewBuilder private var teenGuardedBody: some View {
        if let w = p.week, let due = p.due {
            let wk = PregnancyMode.week(w)
            GlassCard(glow: Color(hex: 0xF472B6), warm: true) {
                VStack(alignment: .leading, spacing: 8) {
                    T("🤰 Week \(w)").font(.hs(22, .bold)).foregroundStyle(HS.text)
                    D(tr("Baby is about the size of \(tr(wk.size)).")).font(.hs(14, .semibold)).foregroundStyle(HS.peach)
                    T(wk.baby).font(.hs(13)).foregroundStyle(HS.textSecondary)
                    T(wk.you).font(.hs(13)).foregroundStyle(HS.textSecondary)
                    D(tr("Due \(due.formatted(date: .long, time: .omitted)) · \(w < 14 ? tr("first trimester") : w < 28 ? tr("second trimester") : tr("third trimester"))"))
                        .font(.hs(12)).foregroundStyle(HS.textMuted)
                    T(PregnancyMode.warning).font(.hs(11)).foregroundStyle(HS.textMuted)
                }
            }
        }
    }
}

struct PregnancySettings: View {
    @ObservedObject private var p = PregnancyMode.shared
    @EnvironmentObject var store: AppStore
    @State private var lmp = Date().addingTimeInterval(-60 * 86400)
    @State private var due = Date().addingTimeInterval(200 * 86400)
    @State private var useDue = false
    @State private var confirmEnd = false

    var body: some View { TeenGuard(screen: "PregnancySettings") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                T("🤰 Pregnancy").font(.hs(15, .bold)).foregroundStyle(HS.text)
                if p.on {
                    T("Pregnancy mode is on: the Today tab shows your week, and period predictions are paused.").font(.hs(12)).foregroundStyle(HS.textMuted)
                    Button { confirmEnd = true } label: { T("My pregnancy has ended").font(.hs(13, .semibold)).foregroundStyle(HS.gold) }
                } else {
                    T("Pregnant? Turn on week-by-week updates. Your due date comes from the first day of your last period (40 weeks), or enter the date your doctor gave you.")
                        .font(.hs(12)).foregroundStyle(HS.textMuted)
                    Picker("", selection: $useDue) { T("Last period").tag(false); T("Due date").tag(true) }.pickerStyle(.segmented)
                    if useDue { DatePicker(tr("Due date"), selection: $due, displayedComponents: .date) }
                    else { DatePicker(tr("First day of last period"), selection: $lmp, in: ...Date(), displayedComponents: .date) }
                    GoldButton(title: tr("Turn on pregnancy mode")) { p.due = useDue ? due : PregnancyMode.dueFromLastPeriod(lmp) }
                }
            }
        }
        .onAppear { if let last = store.periodStarts.max() { lmp = last } }
        .alert(tr("Turn off pregnancy mode?"), isPresented: $confirmEnd) {
            Button(tr("Turn off")) { p.end() }
            Button(tr("Cancel"), role: .cancel) {}
        } message: {
            T("Week-by-week updates stop and period predictions come back. If you've had a loss, we're so sorry. Be gentle with yourself, and call your doctor if you have heavy bleeding, fever or severe pain.")
        }
    }
}

// MARK: - Doctor summary (PDF)

enum DoctorSummary {
    static func pdf(_ store: AppStore) -> URL? {
        let lines = summaryLines(store)
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let r = UIGraphicsPDFRenderer(bounds: page)
        let data = r.pdfData { ctx in
            ctx.beginPage()
            var y: CGFloat = 54
            func draw(_ s: String, size: CGFloat, bold: Bool = false, gap: CGFloat = 6) {
                let font = bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size)
                let attr: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.black]
                let rect = (s as NSString).boundingRect(with: CGSize(width: 504, height: CGFloat.greatestFiniteMagnitude), options: .usesLineFragmentOrigin, attributes: attr, context: nil)
                if y + rect.height > 740 { ctx.beginPage(); y = 54 }
                (s as NSString).draw(with: CGRect(x: 54, y: y, width: 504, height: rect.height), options: .usesLineFragmentOrigin, attributes: attr, context: nil)
                y += rect.height + gap
            }
            draw(tr("Cycle summary for my doctor"), size: 20, bold: true, gap: 4)
            draw(tr("Made \(Date().formatted(date: .long, time: .omitted)) by the HolySteps app from what I logged. It is not a diagnosis."), size: 10, gap: 14)
            for (title, body) in lines {
                draw(tr(title), size: 14, bold: true, gap: 4)
                for b in body { draw("• " + b, size: 11, gap: 3) }
                y += 8
            }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("holysteps-doctor-summary-\(AppStore.dayKey()).pdf")
        do { try data.write(to: url, options: [.atomic, .completeFileProtection]); return url } catch { return nil }
    }

    static func summaryLines(_ store: AppStore) -> [(String, [String])] {
        var out: [(String, [String])] = []
        let starts = store.periodStarts.sorted()
        var cycle: [String] = []
        if !starts.isEmpty { cycle.append(tr("Period starts: ") + starts.suffix(12).map { $0.formatted(date: .numeric, time: .omitted) }.joined(separator: ", ")) }
        let lens = CycleLogic.cycleLengths(starts)
        if !lens.isEmpty {
            cycle.append(tr("Cycle length: average \(lens.reduce(0, +) / lens.count) days, shortest \(lens.min() ?? 0), longest \(lens.max() ?? 0) (\(lens.count) cycles)"))
        }
        cycle.append(tr("Usual period length: \(store.periodLength) days"))
        let since = AppStore.dayKey(Date().addingTimeInterval(-180 * 86400))
        let syms = CycleLog.shared.symptoms.filter { $0.key >= since }
        if !syms.isEmpty {
            var counts: [String: Int] = [:]
            syms.values.flatMap { $0 }.forEach { counts[tr($0), default: 0] += 1 }
            cycle.append(tr("Symptoms logged on \(syms.count) days. Most often: ") + counts.sorted { $0.value > $1.value }.prefix(8).map { "\($0.key) (\($0.value))" }.joined(separator: ", "))
        }
        // Heavy days from the Flow today slider and from Period days, each day once.
        let heavy = Set(CycleLog.shared.flow.filter { $0.key >= since && ($0.value == "Heavy" || $0.value == "Very heavy") }.keys)
            .union(store.periodDays.filter { $0.key >= since && ($0.value == "heavy" || $0.value == "very heavy") }.keys).count
        if heavy > 0 { cycle.append(tr("Heavy flow logged on \(heavy) days")) }
        out.append(("Cycle (last 6 months)", cycle))

        let s = FertilitySigns.shared
        let temps = s.bbt.filter { $0.key >= since }.count, mucus = s.mucusDay.filter { $0.key >= since }.count, lh = s.lhPositive.filter { $0 >= since }.count
        if temps + mucus + lh > 0 { out.append(("Fertility signs", [tr("Waking temperature on \(temps) days, cervical mucus on \(mucus) days, positive ovulation tests on \(lh) days")])) }

        let bc = BirthControl.shared
        if bc.method != .none { out.append(("Birth control", [tr(bc.method.label) + (bc.start.map { " · " + tr("started") + " " + $0.formatted(date: .numeric, time: .omitted) } ?? "")])) }

        let moods = CycleMoodTests.shared.mood.filter { $0.key >= since }
        var mood: [String] = []
        if !moods.isEmpty { mood.append(tr("Mood logged on \(moods.count) days, average \(String(format: "%.1f", Double(moods.values.reduce(0, +)) / Double(moods.count))) out of 5")) }
        let sev = SeverityLog.shared.log.filter { $0.key >= since }
        if !sev.isEmpty {
            let pain = Double(sev.values.compactMap(\.first).reduce(0, +)) / Double(sev.count)
            mood.append(tr("Symptom severity rated on \(sev.count) days, average pain \(String(format: "%.1f", pain)) out of 10"))
        }
        if !mood.isEmpty { out.append(("Mood and symptoms", mood)) }

        let tests = CycleMoodTests.shared.tests.suffix(5)
        if !tests.isEmpty { out.append(("Pregnancy tests", tests.map { "\($0.first ?? ""): \(tr($0.last ?? ""))" })) }
        if let due = PregnancyMode.shared.due { out.append(("Pregnancy", [tr("Due date \(due.formatted(date: .long, time: .omitted))")])) }
        return out
    }
}

struct DoctorSummaryButton: View {
    @EnvironmentObject var store: AppStore
    @State private var url: URL?
    var body: some View {
        if let url {
            ShareLink(item: url) { T("Share my doctor summary (PDF)").font(.hs(13, .semibold)).foregroundStyle(HS.gold) }
        } else {
            Button { url = DoctorSummary.pdf(store) } label: { T("Summary for my doctor (PDF)").font(.hs(13, .semibold)).foregroundStyle(HS.gold) }
        }
    }
}
