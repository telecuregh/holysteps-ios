import SwiftUI
import AVFoundation
import UserNotifications

// MARK: - Data

struct AudioPrayerSession: Identifiable {
    let id: String
    let title: String
    let durationSeconds: Int
    let category: String
    let script: String
    /// Part of a plan: the server gives its recordings only to accounts with one (Android's PREMIUM_JOURNEY_IDS).
    var premium = false
    /// "FAITH" or "WELLNESS" for sessions that belong to one mode (Android's SANCTUARY_JOURNEYS vs WELLNESS_SESSIONS);
    /// nil for the original prayers, which every mode keeps as before.
    var mode: String? = nil

    var durationLabel: String {
        let m = durationSeconds / 60
        let s = durationSeconds % 60
        return s == 0 ? "\(m) min" : "\(m):\(String(format: "%02d", s))"
    }
}

/// The Sanctuary sessions Grace recorded (Android's LEGACY_AUDIO_SESSIONS; her recordings are the packs "j_<id>").
let audioPrayerSessions: [AudioPrayerSession] = {
    struct Item: Decodable { let id, title, category, script: String; let durationSeconds: Int; let premium: Bool?; let mode: String? }
    guard let data = Bundle.main.resourceData("sanctuary.json"), let items = try? JSONDecoder().decode([Item].self, from: data) else { return [] }
    return items.map { AudioPrayerSession(id: $0.id, title: $0.title, durationSeconds: $0.durationSeconds, category: $0.category, script: $0.script,
                                          premium: $0.premium ?? false, mode: $0.mode) }
}()

// MARK: - Chosen for you (Android's ListenPlanner)

/// Listen, chosen for the person instead of browsed: one session for this part of the day (rotating daily, never one
/// heard lately), one for how they feel, and a daily rhythm that arrives by itself at the time they picked, moving
/// toward when they really listen (once there are 4 days to learn from, within 90 minutes of their time).
enum ListenPlanner {
    enum Slot: String, CaseIterable {
        case morning = "Morning", midday = "Midday", evening = "Evening"
        /// Wellness (Faith content off) has no prayer wording: the morning slot is "Morning calm" there, as on Android.
        var label: String { switch self { case .morning: ContentMode.isFaith ? "Morning prayer" : "Morning calm"; case .midday: "Midday reset"; case .evening: "Evening wind-down" } }
        var emoji: String { switch self { case .morning: "☀️"; case .midday: "🌤️"; case .evening: "🌙" } }
        var defaultMinute: Int { switch self { case .morning: 7 * 60; case .midday: 12 * 60 + 30; case .evening: 20 * 60 + 30 } }
        var range: ClosedRange<Int> { switch self { case .morning: 300...660; case .midday: 660...1020; case .evening: 1020...1410 } }
        var notifyTitle: String { switch self { case .morning: ContentMode.isFaith ? "Your morning prayer is ready" : "Your morning calm is ready"; case .midday: "Time for a midday reset"; case .evening: "Your evening wind-down is ready" } }
        static func now(_ date: Date = Date()) -> Slot {
            switch Calendar.current.component(.hour, from: date) { case 5...10: .morning; case 11...16: .midday; default: .evening }
        }
    }
    /// Feelings someone can name; each starts one fitting session (category in sanctuary.json).
    static let feelings: [(category: String, label: String, emoji: String)] = [
        ("Crisis", "Anxious", "🫂"), ("Strength", "Need strength", "🛡️"), ("Relationships", "Hurting in a relationship", "💞"),
    ]
    private static let d = UserDefaults.hs

    static func isOn(_ s: Slot) -> Bool { d.bool(forKey: "listen.on.\(s.rawValue)") }
    static func minute(_ s: Slot) -> Int { d.object(forKey: "listen.min.\(s.rawValue)") as? Int ?? s.defaultMinute }
    static func set(_ s: Slot, on: Bool, minute: Int) {
        d.set(on, forKey: "listen.on.\(s.rawValue)")
        d.set(min(max(minute, s.range.lowerBound), s.range.upperBound), forKey: "listen.min.\(s.rawValue)")
        schedule()
    }

    private static var recent: [String] { d.stringArray(forKey: "listen.recent") ?? [] }

    /// Called when a session starts: it isn't picked again soon, and the time teaches the reminder.
    static func heard(_ session: AudioPrayerSession, at date: Date = Date()) {
        d.set(Array((recent.filter { $0 != session.id } + [session.id]).suffix(40)), forKey: "listen.recent")
        if let slot = Slot(rawValue: session.category) {
            record(times: "listen.times.\(slot.rawValue)", at: date)
            // Already listened today: today's reminder isn't needed.
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["listen.\(slot.rawValue).\(AppStore.dayKey(date))"])
        }
    }

    /// Notes when a part of the day's session started ("day|minute", the last 60), under its own key: it marks the day
    /// as heard and teaches the reminder. DeclarationPlanner keeps its times the same way, under its own keys.
    static func record(times key: String, at date: Date) {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let entry = "\(AppStore.dayKey(date))|\((c.hour ?? 0) * 60 + (c.minute ?? 0))"
        d.set(Array(((d.stringArray(forKey: key) ?? []) + [entry]).suffix(60)), forKey: key)
    }

    static func choose(_ pool: [AudioPrayerSession], seed: Int) -> AudioPrayerSession? { choose(pool, seed: seed, avoiding: recent) }

    /// The daily rotation: the pool in id order without the last few heard (up to 12, always leaving one), indexed by
    /// the seed, so it moves on each day.
    static func choose(_ pool: [AudioPrayerSession], seed: Int, avoiding recent: [String]) -> AudioPrayerSession? {
        guard !pool.isEmpty else { return nil }
        let sorted = pool.sorted { $0.id < $1.id }
        let skip = Set(recent.suffix(min(12, max(0, sorted.count - 1))))
        let fresh = sorted.filter { !skip.contains($0.id) }
        let list = fresh.isEmpty ? sorted : fresh
        return list[((seed % list.count) + list.count) % list.count]
    }

    static func epochDay(_ date: Date) -> Int { Int(floor(date.timeIntervalSince1970 / 86_400)) }

    /// The session for a part of the day: picked once a day, then the same all day.
    static func pick(_ s: Slot, on date: Date = Date()) -> AudioPrayerSession? {
        let day = AppStore.dayKey(date), k = "listen.pick.\(s.rawValue)"
        if let saved = d.string(forKey: k)?.split(separator: "|").map(String.init), saved.count == 2, saved[0] == day,
           let hit = audioPrayerSessions.first(where: { $0.id == saved[1] }) { return hit }
        guard let p = choose(audioPrayerSessions.filter { $0.category == s.rawValue }, seed: epochDay(date)) else { return nil }
        if Calendar.current.isDateInToday(date) { d.set("\(day)|\(p.id)", forKey: k) }
        return p
    }

    @MainActor static func forFeeling(_ category: String) -> AudioPrayerSession? {
        choose(pool(category, mode: ContentMode.current.rawValue, paid: AccountStore.shared.canUse(.sanctuaryFull)),
               seed: Int(Date().timeIntervalSince1970 / 60))
    }

    /// Android's ListenPlanner.pool: the sessions for this feeling in the person's mode (Faith or Wellness), and without
    /// a plan only the free ones (all of them if none is free).
    static func pool(_ category: String, mode: String, paid: Bool, in all: [AudioPrayerSession] = audioPrayerSessions) -> [AudioPrayerSession] {
        let mine = all.filter { $0.category == category && ($0.mode == nil || $0.mode == mode) }
        if paid { return mine }
        let free = mine.filter { !$0.premium }
        return free.isEmpty ? mine : free
    }

    /// When the reminder comes: just before the median time they start this part of the day's session, within 90 min of their choice.
    static func reminderMinute(_ s: Slot) -> Int { reminderMinute(times: "listen.times.\(s.rawValue)", chosen: minute(s), range: s.range) }
    static func reminderMinute(times key: String, chosen: Int, range: ClosedRange<Int>) -> Int {
        let cutoff = AppStore.dayKey(Date().addingTimeInterval(-30 * 86_400))
        var firsts: [String: Int] = [:]
        for e in d.stringArray(forKey: key) ?? [] {
            let p = e.split(separator: "|"); guard p.count == 2, let m = Int(p[1]), String(p[0]) >= cutoff, range.contains(m) else { continue }
            firsts[String(p[0])] = min(firsts[String(p[0])] ?? .max, m)
        }
        guard firsts.count >= 4 else { return chosen }
        let v = firsts.values.sorted()[firsts.count / 2] - 5
        return min(max(v, max(chosen - 90, range.lowerBound)), min(chosen + 90, range.upperBound))
    }

    static func isHabit(_ s: Slot) -> Bool { isHabit(times: "listen.times.\(s.rawValue)") }
    /// Heard on at least 4 of the last 30 days.
    static func isHabit(times key: String) -> Bool {
        let cutoff = AppStore.dayKey(Date().addingTimeInterval(-30 * 86_400))
        return Set((d.stringArray(forKey: key) ?? []).compactMap { e -> String? in
            let day = String(e.split(separator: "|").first ?? ""); return day >= cutoff ? day : nil }).count >= 4
    }
    static func listenedToday(_ s: Slot) -> Bool { heardToday(times: "listen.times.\(s.rawValue)") }
    static func heardToday(times key: String, on date: Date = Date()) -> Bool {
        (d.stringArray(forKey: key) ?? []).contains { $0.hasPrefix(AppStore.dayKey(date) + "|") }
    }

    /// A gentle "for you" line when something the person told the app today points to one feeling.
    static func suggestion() -> (category: String, why: String)? {
        if let c = CheckInStore.shared.today, c.mood <= 2 || c.peace <= 2 { return ("Crisis", "You checked in feeling low today") }
        return nil
    }

    /// The next 7 days of each rhythm the person turned on, each naming that day's session.
    static func schedule() {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { reqs in
            center.removePendingNotificationRequests(withIdentifiers: reqs.map(\.identifier).filter { $0.hasPrefix("listen.") })
            guard Slot.allCases.contains(where: { isOn($0) }) else { return }
            Notify.whenAuthorized {
                let cal = Calendar.current, now = Date()
                for s in Slot.allCases where isOn(s) {
                    let m = reminderMinute(s)
                    // Today and tomorrow; every start, return to the app and background refresh rolls them on.
                    for offset in 0..<2 {
                        guard let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now)),
                              let at = Notify.date(day, minute: m), at > now,
                              let session = pick(s, on: at) else { continue }
                        if offset == 0, (d.stringArray(forKey: "listen.times.\(s.rawValue)") ?? []).contains(where: { $0.hasPrefix(AppStore.dayKey(now) + "|") }) { continue }
                        let content = UNMutableNotificationContent()
                        content.title = tr(s.notifyTitle)
                        content.body = "\(tr(session.title)) · \(session.durationLabel)"
                        content.sound = .default
                        content.userInfo = ["route": "listen:\(session.id)"]
                        let dc = cal.dateComponents([.year, .month, .day, .hour, .minute], from: at)
                        center.add(UNNotificationRequest(identifier: "listen.\(s.rawValue).\(AppStore.dayKey(at))", content: content,
                                                         trigger: UNCalendarNotificationTrigger(dateMatching: dc, repeats: false)))
                    }
                }
                NotificationBudget.trimSoon()
            }
        }
    }
}

// MARK: - Screen

struct AudioPrayerView: View {
    @Environment(\.dismiss) private var dismiss
    private let direct: Bool

    init(startingSession: AudioPrayerSession? = nil) {
        direct = startingSession != nil
        _activeSession = State(initialValue: startingSession)
    }

    @State private var activeSession: AudioPrayerSession?
    @State private var completed: Set<String> = {
        let raw = UserDefaults.hs.stringArray(forKey: "audioPrayerCompleted") ?? []
        return Set(raw)
    }()
    @State private var plans: [ListenPlanner.Slot: (on: Bool, minute: Int)] = Dictionary(uniqueKeysWithValues: ListenPlanner.Slot.allCases.map { ($0, (ListenPlanner.isOn($0), ListenPlanner.minute($0))) })
    @State private var declarationPlans: [DeclarationPlanner.Slot: (on: Bool, minute: Int)] = Dictionary(uniqueKeysWithValues: DeclarationPlanner.Slot.allCases.map { ($0, (DeclarationPlanner.isOn($0), DeclarationPlanner.minute($0))) })
    @State private var editing: TimeEdit?

    private func open(_ s: AudioPrayerSession) {
        if s.isDeclaration { DeclarationPlanner.heard(s); AppTelemetry.screen("declarations") } else { ListenPlanner.heard(s) }
        activeSession = s
    }

    var body: some View {
        ZStack {
            HSBackground()
            if let session = activeSession {
                AudioPlayerView(
                    session: session,
                    isCompleted: completed.contains(session.id),
                    onComplete: {
                        completed.insert(session.id)
                        UserDefaults.hs.set(Array(completed), forKey: "audioPrayerCompleted")
                        ActivityLog.shared.add(.prayerAudio)
                    },
                    onClose: { if direct { dismiss() } else { activeSession = nil } }
                )
            } else {
                listView
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .hsBackButton()
    }

    private var listView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Header
                VStack(alignment: .leading, spacing: 4) {
                    T("Guided Prayer").font(.hs(28, .semibold)).foregroundStyle(HS.text)
                    T("Breathe, and set your daily listening times")
                        .font(.hs(13)).foregroundStyle(HS.textMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.top, 58).padding(.bottom, 16)

                section("Breathe")
                NavigationLink { BreathPrayerView() } label: {
                    HStack(spacing: 12) {
                        T("🌬️").font(.scaled(22))
                        VStack(alignment: .leading, spacing: 2) {
                            T("Breathe now").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                            D(tr(BreathAdvisor.forNow().pattern.name) + " · \(BreathAdvisor.forNow().minutes) min").font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                        Spacer()
                        Image(systemName: "play.circle.fill").font(.scaled(28)).foregroundStyle(HS.gold)
                    }
                    .padding(14).background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
                }.buttonStyle(.plain).padding(.horizontal, 20)

                section("Your daily rhythm")
                T("Turn on the ones you want. Your session arrives by itself at that time, and moves toward when you usually listen.")
                    .font(.hs(12)).foregroundStyle(HS.textMuted).padding(.horizontal, 20).padding(.bottom, 8)
                VStack(spacing: 8) {
                    NotificationsOffNote()
                    ForEach(ListenPlanner.Slot.allCases, id: \.self) { s in
                        let p = plans[s] ?? (false, s.defaultMinute)
                        HStack(spacing: 12) {
                            T(s.emoji).font(.scaled(22))
                            VStack(alignment: .leading, spacing: 2) {
                                T(s.label).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                                if p.on {
                                    Button { editing = .listen(s) } label: { D(tr("Every day at \(clock(p.minute)) · tap to change")).font(.hs(12)).foregroundStyle(HS.textMuted) }.buttonStyle(.plain)
                                } else { T("Off").font(.hs(12)).foregroundStyle(HS.textMuted) }
                            }
                            Spacer()
                            Toggle("", isOn: Binding(get: { p.on }, set: { on in plans[s] = (on, p.minute); ListenPlanner.set(s, on: on, minute: p.minute) })).labelsHidden()
                        }
                        .padding(14).background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
                    }
                }
                .padding(.horizontal, 20)

                declarations
            }
            .padding(.bottom, 32)
        }
        .onAppear {
            if let id = UserDefaults.hs.string(forKey: "listen.autoplay") {
                UserDefaults.hs.removeObject(forKey: "listen.autoplay")
                // A Sanctuary session or a declaration (Home's cards and the reminders both come this way).
                if let s = AudioPrayerSession.find(id) { open(s) }
            }
            ListenPlanner.schedule()
            DeclarationPlanner.schedule()
        }
        .sheet(item: $editing) { edit in
            switch edit {
            case .listen(let s):
                TimeSheet(title: s.label, minute: plans[s]?.minute ?? s.defaultMinute) { m in
                    plans[s] = (true, m); ListenPlanner.set(s, on: true, minute: m); editing = nil
                }
            case .declare(let s):
                TimeSheet(title: s.label, minute: declarationPlans[s]?.minute ?? s.defaultMinute) { m in
                    DeclarationPlanner.set(s, on: true, minute: m); declarationPlans[s] = (true, DeclarationPlanner.minute(s)); editing = nil
                }
            }
        }
    }

    /// Faith Declarations: a row per part of the day that has something to play in this mode, like the rhythm rows,
    /// with a play button to hear today's now.
    @ViewBuilder private var declarations: some View {
        let slots = DeclarationPlanner.Slot.allCases.filter { DeclarationPlanner.pick($0) != nil }
        if !slots.isEmpty {
            section(ContentMode.isFaith ? "Faith Declarations" : "Declarations")
            T("Short, bold words for your day. Grace says each line; you say it back.")
                .font(.hs(12)).foregroundStyle(HS.textMuted).padding(.horizontal, 20).padding(.bottom, 8)
            VStack(spacing: 8) {
                ForEach(slots, id: \.self) { s in
                    let p = declarationPlans[s] ?? (false, s.defaultMinute)
                    HStack(spacing: 12) {
                        T(s.emoji).font(.scaled(22))
                        VStack(alignment: .leading, spacing: 2) {
                            T(s.label).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                            if p.on {
                                Button { editing = .declare(s) } label: { D(tr("Every day at \(clock(p.minute)) · tap to change")).font(.hs(12)).foregroundStyle(HS.textMuted) }.buttonStyle(.plain)
                            } else { T("Off").font(.hs(12)).foregroundStyle(HS.textMuted) }
                        }
                        Spacer()
                        Button { if let today = DeclarationPlanner.pick(s) { open(today) } } label: {
                            Image(systemName: "play.circle.fill").font(.scaled(28)).foregroundStyle(HS.gold)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tr("Play") + " " + tr(s.label))
                        Toggle("", isOn: Binding(get: { p.on }, set: { on in declarationPlans[s] = (on, p.minute); DeclarationPlanner.set(s, on: on, minute: p.minute) }))
                            .labelsHidden()
                            .accessibilityLabel(tr(s.label))
                    }
                    .padding(14).background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private func section(_ title: String) -> some View {
        T(title).font(.hs(18, .semibold)).foregroundStyle(HS.text).padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 10)
    }

    private func clock(_ m: Int) -> String {
        let h = m / 60
        return String(format: "%d:%02d %@", h % 12 == 0 ? 12 : h % 12, m % 60, h < 12 ? "AM" : "PM")
    }
}

/// Which daily time is being changed: a listening rhythm's or a declarations slot's.
private enum TimeEdit: Identifiable {
    case listen(ListenPlanner.Slot), declare(DeclarationPlanner.Slot)
    var id: String {
        switch self {
        case .listen(let s): return "listen." + s.rawValue
        case .declare(let s): return "declare." + s.rawValue
        }
    }
}

/// Picks the time a daily session arrives.
private struct TimeSheet: View {
    let title: String
    @State var date: Date
    let onSave: (Int) -> Void
    init(title: String, minute: Int, onSave: @escaping (Int) -> Void) {
        self.title = title; self.onSave = onSave
        _date = State(initialValue: Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date())
    }
    var body: some View {
        VStack(spacing: 16) {
            T(title).font(.hs(18, .semibold)).foregroundStyle(HS.text).padding(.top, 20)
            DatePicker("", selection: $date, displayedComponents: .hourAndMinute).datePickerStyle(.wheel).labelsHidden()
            GoldButton(title: "Save") {
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                onSave((c.hour ?? 0) * 60 + (c.minute ?? 0))
            }.padding(.horizontal, 28)
            Spacer()
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Session card

private struct AudioSessionCard: View {
    let session: AudioPrayerSession
    let isCompleted: Bool
    let onTap: () -> Void

    /// Gold for every category (the one accent); the symbol tells them apart.
    private var catColor: Color { HS.gold }
    private var catSymbol: String {
        switch session.category {
        case "Morning": return "sunrise"
        case "Evening": return "sunset"
        case "Sleep": return "moon.zzz"
        default: return "water.waves"
        }
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 14) {
                // Category badge
                Image(systemName: catSymbol).font(.scaled(22)).foregroundStyle(HS.gold)
                    .frame(width: 50, height: 50)
                    .background(Circle().fill(catColor.opacity(0.15)))

                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        T(session.title).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                        Spacer()
                        if isCompleted {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(HS.goldButton).font(.scaled(16))
                        }
                    }
                    HStack(spacing: 6) {
                        T(session.category).font(.hs(12, .medium)).foregroundStyle(catColor)
                        T("·").font(.hs(12)).foregroundStyle(HS.textMuted)
                        T(session.durationLabel).font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Player

struct AudioPlayerView: View {
    let session: AudioPrayerSession
    let isCompleted: Bool
    let onComplete: () -> Void
    let onClose: () -> Void

    @State private var isPlaying = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var elapsed = 0
    @State private var finished = false
    @StateObject private var tts = GraceSessionReader()

    private var progress: Double { Double(elapsed) / Double(session.durationSeconds) }
    private var elapsedLabel: String { "\(elapsed / 60):\(String(format: "%02d", elapsed % 60))" }
    private var totalLabel: String { "\(session.durationSeconds / 60):00" }

    var body: some View {
        ZStack {
            HSBackground()
            VStack(spacing: 0) {
                // Close
                HStack {
                    Spacer()
                    Button(action: {
                        tts.stop()
                        onClose()
                    }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.scaled(28))
                            .foregroundStyle(HS.textMuted)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 58)

                Spacer()

                // Play circle: a little larger while playing (one calm change, never a loop; none with Reduce Motion)
                ZStack {
                    Circle().fill(HS.goldButton.opacity(0.15))
                        .frame(width: isPlaying ? 160 : 140, height: isPlaying ? 160 : 140)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: isPlaying)
                    Circle().fill(HS.goldButton.opacity(0.3))
                        .frame(width: isPlaying ? 130 : 120, height: isPlaying ? 130 : 120)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: isPlaying)
                    Circle().fill(HS.goldFill)
                        .frame(width: 100, height: 100)
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.scaled(32)).foregroundStyle(HS.onGold)
                }
                .contentShape(Circle())
                .onTapGesture { togglePlay() }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(tr(isPlaying ? "Pause" : "Play"))
                .accessibilityIdentifier("grace.play")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { togglePlay() }
                .padding(.bottom, 32)

                // Title
                T(session.title).font(.hs(22, .semibold)).foregroundStyle(HS.text)
                    .padding(.bottom, 4)
                T(session.category).font(.hs(14)).foregroundStyle(HS.goldButton)
                    .padding(.bottom, 32)

                // Progress bar
                VStack(spacing: 6) {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .tint(HS.goldButton)
                        .background(HS.cardFill, in: Capsule())
                    HStack {
                        T(elapsedLabel).font(.hs(12)).foregroundStyle(HS.textMuted)
                        Spacer()
                        T(totalLabel).font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                }
                .padding(.horizontal, 32)

                Spacer()

                if tts.lineUnrecorded {
                    T("Not read aloud yet: audio for this line isn't available").font(.hs(12)).foregroundStyle(HS.textMuted)
                        .multilineTextAlignment(.center).padding(.horizontal, 32).padding(.bottom, 8)
                }

                // Script preview (first 2 lines)
                let preview = session.script.components(separatedBy: "\n").prefix(2).joined(separator: " ")
                T(preview).font(.hs(13)).foregroundStyle(HS.textMuted)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 32).padding(.bottom, 40)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onDisappear { tts.stop() }
        .onChange(of: tts.failed) { failed in if failed { isPlaying = false } }
        .onChange(of: tts.notReady) { notReady in if notReady { isPlaying = false; elapsed = 0 } }
        .alert(tr("Audio not available yet. Grace is still recording this one, and we've let the team know. Try again later."),
               isPresented: Binding(get: { tts.notReady }, set: { if !$0 { tts.notReady = false } })) { Button(tr("OK")) {} }
        .alert(tr("Grace's recording couldn't be loaded. Check your connection and try again."), isPresented: Binding(get: { tts.failed }, set: { if !$0 { tts.failed = false } })) { Button(tr("OK")) {} }
        .onChange(of: tts.didFinish) { done in
            if done && !finished {
                finished = true
                isPlaying = false
                if !isCompleted { onComplete() }
            }
        }
        // Timer for progress bar (runs alongside TTS)
        .task(id: isPlaying) {
            guard isPlaying else { return }
            while isPlaying && elapsed < session.durationSeconds {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if isPlaying { elapsed = min(elapsed + 1, session.durationSeconds) }
            }
        }
    }

    private func togglePlay() {
        if isPlaying {
            tts.pause()
            isPlaying = false
        } else {
            if finished || elapsed == 0 {
                elapsed = 0
                finished = false
                tts.speak(id: session.id, script: session.script)
            } else {
                tts.resume()
            }
            isPlaying = true
        }
    }
}

// MARK: - Grace reads the session (never the phone's own voice)

/// Plays a Sanctuary session line by line from Grace's recordings. Lines are cut the way Android's narrationItems
/// cuts them (sentences, joined until at least 40 characters), so each one matches a recording.
@MainActor
final class GraceSessionReader: ObservableObject {
    @Published var didFinish = false
    @Published var failed = false
    /// Grace's recording is here but doesn't cover this script (rewritten after she recorded it): nothing plays and
    /// the listener is told "audio not available yet", never a progress bar moving in silence.
    @Published var notReady = false
    /// The line now due has no recording (or one that wouldn't play, even on a second try): shown, not hidden.
    @Published var lineUnrecorded = false
    enum Item { case say(String), pause(Int) }
    /// More than this share of a session's lines unrecorded and it isn't played at all.
    nonisolated static let maxUnrecordedShare = 0.05

    nonisolated static func recordingKey(_ original: String, translated: String, has: (String) -> Bool) -> String? {
        if has(translated) { return translated }
        return has(original) ? original : nil
    }

    /// Pure: the spoken lines of [items] that [has] says aren't recorded.
    nonisolated static func unrecorded(_ items: [Item], has: (String) -> Bool) -> [String] {
        var seen = Set<String>(); var out: [String] = []
        for case .say(let t) in items where seen.insert(t).inserted && !has(t) { out.append(t) }
        return out
    }
    nonisolated static func spokenLines(_ items: [Item]) -> Int {
        var seen = Set<String>()
        for case .say(let t) in items { seen.insert(t) }
        return seen.count
    }
    private var items: [Item] = []
    private var index = 0
    private var packId = ""
    private var task: Task<Void, Never>?
    /// The admin console's recording of this session, when one replaces Grace's lines.
    private var recording: AVPlayer?
    private var endObserver: NSObjectProtocol?

    private static let sentenceEnd = try! NSRegularExpression(pattern: #"(?<=[.!?\u2026\u201D"])\s+(?=[A-Z\u201C"(])"#)

    nonisolated static func items(_ script: String) -> [Item] {
        var out: [Item] = []
        for seg in Sermon.parse(script) {
            switch seg {
            case .pause(let n): out.append(.pause(n))
            case .speech(let text):
                let ns = text as NSString
                var parts: [String] = []
                var last = 0
                for m in sentenceEnd.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                    parts.append(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
                    last = m.range.location + m.range.length
                }
                parts.append(ns.substring(from: last))
                var buffer = ""
                for p in parts.map({ $0.trimmingCharacters(in: .whitespaces) }) where !p.isEmpty {
                    buffer = buffer.isEmpty ? p : buffer + " " + p
                    if (buffer as NSString).length >= 40 { out.append(.say(buffer)); buffer = "" }
                }
                if !buffer.isEmpty { out.append(.say(buffer)) }
            }
        }
        return out
    }

    func speak(id: String, script: String) {
        stop()
        FeatureUse.shared.use("listen_session")
        didFinish = false; failed = false; notReady = false; lineUnrecorded = false
        items = Self.items(script); index = 0; packId = "j_" + id
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)
        if let url = VoiceReplacements.url(for: id) {
            let player = AVPlayer(url: url)
            recording = player
            endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.didFinish = true }
            }
            player.play()
            return
        }
        run()
    }

    /// Before the first line: is Grace's recording of this session here, and does it cover the script?
    /// The saved copy may be an older recording (Grace re-records a study when its text changes), so a gap is checked
    /// once more against the newest recording before the listener is told audio isn't available.
    private func preflight(latest: Bool = false) async -> Bool {
        let es = I18n.shared.spanish
        let en = await VoicePacks.shared.ensure(voice: "af_heart", packId: packId, latest: latest)
        let spanish = es ? await VoicePacks.shared.ensure(voice: "es_heart", packId: packId, latest: latest) : nil
        guard en != nil || spanish != nil else { return true }   // nothing at all: the first line reports it (offline)
        let missing = Self.unrecorded(items) { t in
            (en?.has(t) ?? false) || (spanish.map { Self.recordingKey(t, translated: tr(t), has: $0.has) != nil } ?? false)
        }
        let total = Self.spokenLines(items)
        guard !missing.isEmpty else { return true }
        let tooMany = Double(missing.count) > Double(total) * Self.maxUnrecordedShare
        if tooMany && !latest { return await preflight(latest: true) }
        FeatureUse.shared.problem(tooMany ? "voice_lines_missing" : "voice_line_missing", "\(spanish != nil ? "es_heart" : "af_heart")/\(packId) \(missing.count)/\(total)")
        if tooMany { notReady = true; return false }
        return true
    }

    private func run() {
        task = Task { [weak self] in
            guard let self else { return }
            if self.index == 0, !(await self.preflight()) { self.task = nil; return }
            while self.index < self.items.count {
                if Task.isCancelled { return }
                switch self.items[self.index] {
                case .say(let text):
                    var ok = await GraceVoice.say(text, pack: self.packId)
                    if Task.isCancelled { return }
                    // A recording that wouldn't play gets one more try before it counts as missing.
                    if !ok, await Self.recorded(text, packId: self.packId) {
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        if Task.isCancelled { return }
                        ok = await GraceVoice.say(text, pack: self.packId)
                        if Task.isCancelled { return }
                    }
                    // Nothing could be played at all (offline and not downloaded yet): say so instead of sitting silent.
                    if !ok && self.index == 0 { self.failed = true; self.task = nil; return }
                    if !ok {
                        // No recording of this line: say so on screen and give it reading time, never fake speech.
                        FeatureUse.shared.problem("voice_line_missing", "\(I18n.shared.spanish ? "es_heart" : "af_heart")/\(self.packId) \(Narration.key(text))")
                        self.lineUnrecorded = true
                        let words = text.split(whereSeparator: \.isWhitespace).count
                        try? await Task.sleep(nanoseconds: UInt64(max(1, words * 60 / 135)) * 1_000_000_000)
                        if Task.isCancelled { return }
                        self.lineUnrecorded = false
                    }
                case .pause(let n):
                    try? await Task.sleep(nanoseconds: UInt64(max(1, n)) * 1_000_000_000)
                    if Task.isCancelled { return }
                }
                self.index += 1
            }
            self.task = nil
            self.didFinish = true
        }
    }

    /// Grace has a recording of `text` in this pack (in Spanish her Spanish one, of the line or its translation, counts too).
    private static func recorded(_ text: String, packId: String) async -> Bool {
        if I18n.shared.spanish, let p = await VoicePacks.shared.ensure(voice: "es_heart", packId: packId), p.has(tr(text)) || p.has(text) { return true }
        return await VoicePacks.shared.ensure(voice: "af_heart", packId: packId)?.has(text) == true
    }

    /// Pausing stops the current line; resuming starts that line again.
    func pause() { recording?.pause(); task?.cancel(); task = nil; GraceVoice.stop() }
    func resume() {
        if let r = recording { r.play(); return }
        if task == nil, index < items.count { run() }
    }
    func stop() {
        recording?.pause(); recording = nil
        if let o = endObserver { NotificationCenter.default.removeObserver(o); endObserver = nil }
        task?.cancel(); task = nil; GraceVoice.stop(); index = 0
    }
}
