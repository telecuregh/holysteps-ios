import Foundation
import UserNotifications

// MARK: - Data

/// Faith Declarations (Resources/declarations.json): short morning, afternoon and bedtime words Grace says a line at a
/// time and the listener says back. They play like the Sanctuary sessions (her packs "j_<id>", GraceSessionReader) but
/// are kept apart from audioPrayerSessions, so they never join a feeling's pool or the Morning/Midday/Evening rhythm.
/// Each item: {"id", "slot" ("morning" | "midday" | "bedtime"), "mode" ("FAITH" | "WELLNESS"), "title", "premium",
/// "durationSeconds", "script"}. An item that doesn't fit that shape is left out (DeclarationsTests catches it).
let declarationSessions: [AudioPrayerSession] = {
    struct Item: Decodable { let id, slot, title, script: String; let mode: String?; let premium: Bool?; let durationSeconds: Int }
    struct Entry: Decodable {
        let item: Item?
        init(from decoder: Decoder) throws { item = try? Item(from: decoder) }
    }
    guard let data = Bundle.main.resourceData("declarations.json"),
          let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
    return entries.compactMap { e -> AudioPrayerSession? in
        guard let i = e.item, let slot = DeclarationPlanner.Slot(rawValue: i.slot) else { return nil }
        return AudioPrayerSession(id: i.id, title: i.title, durationSeconds: i.durationSeconds, category: slot.category, script: i.script,
                                  premium: i.premium ?? false, mode: i.mode)
    }
}()

extension AudioPrayerSession {
    /// Any session Grace reads, by id: a Sanctuary session or a declaration (the "listen.autoplay" handoff from Home
    /// and the "listen:<id>" reminders both look sessions up this way).
    static func find(_ id: String) -> AudioPrayerSession? {
        audioPrayerSessions.first { $0.id == id } ?? declarationSessions.first { $0.id == id }
    }
    var isDeclaration: Bool { DeclarationPlanner.Slot(category: category) != nil }
}

// MARK: - Planner

/// The daily declarations, modeled on ListenPlanner and using its rotation and timing helpers, with its own settings,
/// picks and reminders ("declare." keys and notification ids, so neither planner clears the other's): morning, afternoon
/// and bedtime, each off until turned on, at the time the person picks. Today's pick for a part of the day rotates
/// daily, is never one heard lately, and holds all day; it comes from the person's mode (Faith or Wellness) and,
/// without a plan, from the free ones (all of them if none is free).
enum DeclarationPlanner {
    enum Slot: String, CaseIterable {
        case morning, midday, bedtime

        /// The row's name, and the category its sessions carry.
        var label: String {
            switch self {
            case .morning: return "Morning declarations"
            case .midday: return "Afternoon declarations"
            case .bedtime: return "Bedtime declarations"
            }
        }
        var category: String { label }
        var emoji: String {
            switch self {
            case .morning: return "🌅"
            case .midday: return "⚡"
            case .bedtime: return "🌙"
            }
        }
        var defaultMinute: Int {
            switch self {
            case .morning: return 7 * 60
            case .midday: return 12 * 60 + 30
            case .bedtime: return 21 * 60 + 30
            }
        }
        /// Its window in minutes after midnight: 5:00–11:00, 11:00–17:00, 19:00–23:59. Its time stays inside it.
        var range: ClosedRange<Int> {
            switch self {
            case .morning: return 300...660
            case .midday: return 660...1020
            case .bedtime: return 1140...1439
            }
        }
        var notifyTitle: String {
            switch self {
            case .morning: return "Your morning declarations are ready"
            case .midday: return "Your afternoon declarations are ready"
            case .bedtime: return "Your bedtime declarations are ready"
            }
        }

        init?(category: String) {
            guard let s = Slot.allCases.first(where: { $0.category == category }) else { return nil }
            self = s
        }

        /// The slot whose window holds this minute of the day (11:00 belongs to the afternoon), or none.
        static func at(minute m: Int) -> Slot? {
            switch m {
            case 300..<660: return .morning
            case 660..<1020: return .midday
            case 1140...1439: return .bedtime
            default: return nil
            }
        }
    }

    private static let d = UserDefaults.standard

    private static func timesKey(_ s: Slot) -> String { "declare.times.\(s.rawValue)" }
    private static func recentKey(_ s: Slot) -> String { "declare.recent.\(s.rawValue)" }
    /// Never starts with "listen.", which ListenPlanner.schedule clears.
    static func notificationId(_ s: Slot, on date: Date) -> String { "declare.\(s.rawValue).\(AppStore.dayKey(date))" }

    static func isOn(_ s: Slot) -> Bool { d.bool(forKey: "declare.on.\(s.rawValue)") }
    static func minute(_ s: Slot) -> Int { d.object(forKey: "declare.min.\(s.rawValue)") as? Int ?? s.defaultMinute }
    static func clamp(_ s: Slot, _ minute: Int) -> Int { min(max(minute, s.range.lowerBound), s.range.upperBound) }

    static func set(_ s: Slot, on: Bool, minute: Int) {
        d.set(on, forKey: "declare.on.\(s.rawValue)")
        d.set(clamp(s, minute), forKey: "declare.min.\(s.rawValue)")
        if on { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in } }
        schedule()
    }

    /// Called when a declaration starts: it isn't picked again soon, the day counts as heard (no reminder, no Home
    /// card), and the time teaches the reminder.
    static func heard(_ session: AudioPrayerSession, at date: Date = Date()) {
        guard let s = Slot(category: session.category) else { return }
        let recent = d.stringArray(forKey: recentKey(s)) ?? []
        d.set(Array((recent.filter { $0 != session.id } + [session.id]).suffix(40)), forKey: recentKey(s))
        ListenPlanner.record(times: timesKey(s), at: date)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [notificationId(s, on: date)])
    }

    static func heardToday(_ s: Slot, on date: Date = Date()) -> Bool { ListenPlanner.heardToday(times: timesKey(s), on: date) }
    static func isHabit(_ s: Slot) -> Bool { ListenPlanner.isHabit(times: timesKey(s)) }
    static func reminderMinute(_ s: Slot) -> Int { ListenPlanner.reminderMinute(times: timesKey(s), chosen: minute(s), range: s.range) }

    /// The declarations for a part of the day in this mode; without a plan only the free ones (all if none is free).
    static func pool(_ s: Slot, mode: String, paid: Bool, in all: [AudioPrayerSession] = declarationSessions) -> [AudioPrayerSession] {
        ListenPlanner.pool(s.category, mode: mode, paid: paid, in: all)
    }

    /// ListenPlanner's rotation, avoiding what was heard lately in this part of the day.
    static func choose(_ pool: [AudioPrayerSession], seed: Int, recent: [String]) -> AudioPrayerSession? {
        ListenPlanner.choose(pool, seed: seed, avoiding: recent)
    }

    /// The declaration for a part of the day on a date: picked once for today and then the same all day, unless it has
    /// left the pool (the mode or the plan changed).
    static func pick(_ s: Slot, on date: Date = Date(), mode: String, paid: Bool) -> AudioPrayerSession? {
        let list = pool(s, mode: mode, paid: paid)
        let day = AppStore.dayKey(date), k = "declare.pick.\(s.rawValue)"
        if let saved = d.string(forKey: k)?.split(separator: "|").map(String.init), saved.count == 2, saved[0] == day,
           let hit = list.first(where: { $0.id == saved[1] }) { return hit }
        guard let p = choose(list, seed: ListenPlanner.epochDay(date), recent: d.stringArray(forKey: recentKey(s)) ?? []) else { return nil }
        if Calendar.current.isDateInToday(date) { d.set("\(day)|\(p.id)", forKey: k) }
        return p
    }

    /// Today's declaration for this person (their mode and plan).
    @MainActor static func pick(_ s: Slot, on date: Date = Date()) -> AudioPrayerSession? {
        pick(s, on: date, mode: ContentMode.current.rawValue, paid: AccountStore.shared.canUse(.sanctuaryFull))
    }

    /// What Home shows now: the slot whose window this is, when it's on (or already a habit), not heard today, and has
    /// something to play.
    @MainActor static func due(at date: Date = Date()) -> (slot: Slot, session: AudioPrayerSession)? {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        guard let s = Slot.at(minute: (c.hour ?? 0) * 60 + (c.minute ?? 0)), isOn(s) || isHabit(s), !heardToday(s, on: date),
              let p = pick(s, on: date) else { return nil }
        return (s, p)
    }

    /// The next 7 days of each slot the person turned on, each naming that day's declaration; none on a day already
    /// heard. Tapping one opens the Sanctuary and starts it (RootTabView's "listen:<id>" route).
    static func schedule() {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { reqs in
            center.removePendingNotificationRequests(withIdentifiers: reqs.map(\.identifier).filter { $0.hasPrefix("declare.") })
            DispatchQueue.main.async {
                let mode = ContentMode.current.rawValue
                let paid = MainActor.assumeIsolated { AccountStore.shared.canUse(.sanctuaryFull) }
                let cal = Calendar.current, now = Date()
                for s in Slot.allCases where isOn(s) {
                    let m = reminderMinute(s)
                    for offset in 0..<7 {
                        guard let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now)),
                              let at = cal.date(byAdding: .minute, value: m, to: day), at > now,
                              let session = pick(s, on: at, mode: mode, paid: paid) else { continue }
                        if offset == 0, heardToday(s, on: now) { continue }
                        let content = UNMutableNotificationContent()
                        content.title = tr(s.notifyTitle)
                        content.body = "\(tr(session.title)) · \(session.durationLabel)"
                        content.sound = .default
                        content.userInfo = ["route": "listen:\(session.id)"]
                        let dc = cal.dateComponents([.year, .month, .day, .hour, .minute], from: at)
                        center.add(UNNotificationRequest(identifier: notificationId(s, on: at), content: content,
                                                         trigger: UNCalendarNotificationTrigger(dateMatching: dc, repeats: false)))
                    }
                }
            }
        }
    }
}
