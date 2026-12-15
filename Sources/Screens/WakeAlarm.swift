import SwiftUI
import UserNotifications
import AVFoundation
#if canImport(AlarmKit)
import AlarmKit
#endif

/// Android's wake-up alarm (data/WakeAlarm.kt, WakeAlarmScreen.kt): at the chosen time, on the chosen days, the
/// alarm rings, and when it's opened the narrator prays, reads a verse or gives a pep talk (a new script each
/// morning). On iPhone the ring is a notification with its sound (apps can't take over the lock screen), then the
/// narrator speaks in the app.
enum WakeAlarm {
    enum Style: String, CaseIterable { case PRAYER, SCRIPTURE, MOTIVATION, ROTATE
        var label: String { ["PRAYER": "Morning prayer", "SCRIPTURE": "Scripture", "MOTIVATION": "Motivation", "ROTATE": "Surprise me"][rawValue]! }
        var emoji: String { ["PRAYER": "🙏", "SCRIPTURE": "📖", "MOTIVATION": "🔥", "ROTATE": "✨"][rawValue]! }
        var blurb: String {
            ["PRAYER": "The narrator prays over your day with you", "SCRIPTURE": "A verse read aloud, with a word for today",
             "MOTIVATION": "A short pep talk to get you up and moving", "ROTATE": "A different style each morning"][rawValue]!
        }
    }
    private static let scripts: [String: [[String]]] = {
        guard let u = Bundle.main.url(forResource: "wake", withExtension: "json"), let d = try? Data(contentsOf: u) else { return [:] }
        return (try? JSONDecoder().decode([String: [[String]]].self, from: d)) ?? [:]
    }()
    static func lines(_ style: Style, epochDay: Int = PhasePlan.epochDay) -> (Style, [String]) {
        let r: [Style] = [.PRAYER, .SCRIPTURE, .MOTIVATION]
        let s = style == .ROTATE ? r[((epochDay % 3) + 3) % 3] : style
        let lib = scripts[s.rawValue] ?? []
        guard !lib.isEmpty else { return (s, []) }
        var l = lib[((epochDay % lib.count) + lib.count) % lib.count]
        let hour = Calendar.current.component(.hour, from: Date())
        if !(3...11).contains(hour), l.count > 1, l[0].hasPrefix("Good morning") { l.removeFirst() }
        return (s, l)
    }

    static var on: Bool { UserDefaults.standard.bool(forKey: "wakeOn") }
    static var minutes: Int { (UserDefaults.standard.object(forKey: "wakeMinutes") as? Int) ?? 6 * 60 + 30 }
    static var days: Set<Int> { Set((UserDefaults.standard.array(forKey: "wakeDays") as? [Int]) ?? [2, 3, 4, 5, 6]) }   // Calendar weekdays, Sunday = 1
    static var style: Style { Style(rawValue: UserDefaults.standard.string(forKey: "wakeStyle") ?? "") ?? .PRAYER }
    static var snooze: Int { (UserDefaults.standard.object(forKey: "wakeSnooze") as? Int) ?? 9 }

    /// The bundled alarm sound (26 seconds: notification sounds are cut at 30).
    static let soundName = "wake_chime.wav"

    static func schedule() async -> Bool {
        let c = UNUserNotificationCenter.current()
        let pending = await c.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("wakeF.") }
        c.removePendingNotificationRequests(withIdentifiers: (1...7).map { "wake\($0)" } + ["wakeSnooze"] + pending)
        let usesAlarmKit = await scheduleSystemAlarm()
        guard on else { return true }
        guard await Notify.authorized() else { return false }
        for d in days {
            let n = UNMutableNotificationContent()
            n.title = tr("Good morning")
            n.body = tr("Tap to start your morning with the narrator.")
            n.sound = usesAlarmKit ? nil : UNNotificationSound(named: UNNotificationSoundName(soundName))
            n.interruptionLevel = .timeSensitive
            n.userInfo = ["wake": true]
            let t = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: minutes / 60, minute: minutes % 60, weekday: d), repeats: true)
            try? await c.add(UNNotificationRequest(identifier: "wake\(d)", content: n, trigger: t))
        }
        // Without a system alarm (before iOS 26, or alarms not allowed), the silent switch mutes a notification: two
        // follow-ups a minute apart for the next two alarm mornings, taken away as soon as the wake-up screen opens.
        if !usesAlarmKit {
            for e in followUps(days: days, minutes: minutes) {
                let n = UNMutableNotificationContent()
                n.title = tr("Good morning")
                n.body = tr("Time to get up. Tap to start your morning with the narrator.")
                n.sound = UNNotificationSound(named: UNNotificationSoundName(soundName))
                n.interruptionLevel = .timeSensitive
                n.userInfo = ["wake": true]
                try? await c.add(UNNotificationRequest(identifier: e.id, content: n,
                                                       trigger: UNCalendarNotificationTrigger(dateMatching: Notify.components(e.day, minute: e.minute), repeats: false)))
            }
        }
        NotificationBudget.trimSoon()
        return true
    }

    /// The follow-ups for the next two mornings with an alarm still ahead: (identifier, day, minute). Pure, for tests.
    static func followUps(days: Set<Int>, minutes: Int, now: Date = Date()) -> [(id: String, day: Date, minute: Int)] {
        var out: [(id: String, day: Date, minute: Int)] = []
        for off in 0..<7 where out.count < 4 {
            let day = CycleLogic.plus(now, off)
            guard days.contains(Calendar.current.component(.weekday, from: day)),
                  let at = Notify.date(day, minute: minutes), at > now else { continue }
            for k in 1...2 { out.append(("wakeF.\(AppStore.dayKey(day)).\(k)", day, minutes + k)) }
        }
        return out
    }

    /// The wake-up screen opened: today's follow-ups and the alarm's notifications are cleared.
    static func ringOpened() {
        let c = UNUserNotificationCenter.current()
        let today = AppStore.dayKey()
        c.removePendingNotificationRequests(withIdentifiers: (1...2).map { "wakeF.\(today).\($0)" })
        c.getDeliveredNotifications { list in
            c.removeDeliveredNotifications(withIdentifiers: list.map(\.request.identifier).filter { $0.hasPrefix("wake") })
        }
    }

    /// iOS 26 and later: a real system alarm (AlarmKit), which rings through the silent switch and Focus. Returns
    /// whether it's in place; false before iOS 26 or when alarms aren't allowed.
    private static func scheduleSystemAlarm() async -> Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return await WakeSystemAlarm.schedule(on: on, minutes: minutes, days: days) }
        #endif
        return false
    }

    static func snoozeNow() {
        let n = UNMutableNotificationContent()
        n.title = tr("Good morning"); n.body = tr("Snooze is over. Tap to start your morning."); n.sound = .default; n.userInfo = ["wake": true]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "wakeSnooze", content: n,
                                                                     trigger: UNTimeIntervalNotificationTrigger(timeInterval: Double(snooze * 60), repeats: false)))
    }

    static var timeLabel: String {
        let d = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
        return d.formatted(date: .omitted, time: .shortened)
    }
}

/// Speaks this morning's wake-up (the "wake" voice pack when it's on holysteps.org, otherwise the phone's voice).
@MainActor
final class WakeSpeaker: ObservableObject {
    static let shared = WakeSpeaker()
    @Published var playing = false
    @Published var line = ""
    private let clip = ClipPlayer()
    private var task: Task<Void, Never>?

    func play(_ style: WakeAlarm.Style = WakeAlarm.style) {
        stop()
        let (_, lines) = WakeAlarm.lines(style)
        guard !lines.isEmpty else { return }
        SermonPlayer.shared.stop(); MusicPlayer.shared.stop()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        playing = true
        task = Task {
            // Grace wakes you only when a matching language recording exists; the phone's voice is never used.
            let pack: VoicePacks.Pack?
            if let voice = I18n.shared.narrationVoice { pack = await VoicePacks.shared.ensure(voice: voice, packId: "wake") }
            else { pack = nil }
            for l in lines where !Task.isCancelled {
                line = tr(l)
                if let d = (I18n.shared.spanish ? pack?.audio(for: tr(l)) : nil) ?? pack?.audio(for: l) { _ = await clip.play(d) }
                else {
                    let words = Double(l.split(separator: " ").count)
                    let secs: Double = min(14, words / 2.5 + 0.8)
                    try? await Task.sleep(nanoseconds: UInt64(secs * 1_000_000_000))
                }
                try? await Task.sleep(nanoseconds: 600_000_000)
            }
            playing = false
        }
    }
    func stop() { task?.cancel(); clip.stop(); playing = false; line = "" }
}

struct WakeAlarmView: View {
    @State private var on = WakeAlarm.on
    @State private var time = Calendar.current.date(bySettingHour: WakeAlarm.minutes / 60, minute: WakeAlarm.minutes % 60, second: 0, of: Date()) ?? Date()
    @State private var days = WakeAlarm.days
    @State private var style = WakeAlarm.style
    @State private var snooze = WakeAlarm.snooze
    @State private var denied = false
    @ObservedObject private var speaker = WakeSpeaker.shared
    private let dawn = Color(hex: 0xF59E0B)

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T("⏰ WAKE-UP ALARM").font(.hs(11, .semibold)).foregroundStyle(HS.peach).tracking(1.4)
                    T("Wake up with God").font(.hs(24)).foregroundStyle(HS.text)
                    T("At your time, the alarm rings. Open it and the narrator prays over your day, reads a verse, or gets you moving.").font(.hs(13)).foregroundStyle(HS.textSecondary)
                    GlassCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Toggle(isOn: $on) { T("Alarm on").font(.hs(15, .semibold)) }.tint(HS.goldButton)
                            if on { NotificationsOffNote() }
                            DatePicker(tr("Time"), selection: $time, displayedComponents: .hourAndMinute).font(.hs(15))
                            HStack(spacing: 6) {
                                ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { d in
                                    let sel = days.contains(d)
                                    Button { if sel { days.remove(d) } else { days.insert(d) } } label: {
                                        D(Calendar.current.veryShortWeekdaySymbols[d - 1]).font(.hs(13, .semibold)).foregroundStyle(sel ? HS.onGold : HS.text)
                                            .frame(maxWidth: .infinity).padding(.vertical, 9).background(Circle().fill(sel ? HS.goldFill : AnyShapeStyle(HS.overlay(0.06))))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(Calendar.current.weekdaySymbols[d - 1]).accessibilityAddTraits(sel ? .isSelected : [])
                                }
                            }
                        }
                    }
                    SectionHeader(title: "How to wake you").padding(.horizontal, -20)
                    ForEach(WakeAlarm.Style.allCases, id: \.self) { s in
                        Button { style = s } label: {
                            HStack(spacing: 12) {
                                D(s.emoji).font(.scaled(22))
                                VStack(alignment: .leading, spacing: 2) { T(s.label).font(.hs(15, .semibold)).foregroundStyle(HS.text); T(s.blurb).font(.hs(12)).foregroundStyle(HS.textMuted) }
                                Spacer()
                                if style == s { Image(systemName: "checkmark").foregroundStyle(dawn) }
                            }
                            .padding(14).background(RoundedRectangle(cornerRadius: 14).fill(style == s ? dawn.opacity(0.14) : HS.cardFill))
                        }
                        .buttonStyle(.plain)
                    }
                    HStack {
                        T("Snooze").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                        Spacer()
                        Picker("", selection: $snooze) { ForEach([5, 9, 10, 15], id: \.self) { D(tr("\($0) min")).tag($0) } }.pickerStyle(.segmented).frame(width: 220)
                    }
                    Button { speaker.playing ? speaker.stop() : speaker.play(style) } label: {
                        T(speaker.playing ? "Stop" : "▶  Try it now").font(.hs(15, .semibold)).foregroundStyle(HS.text).frame(maxWidth: .infinity).padding(.vertical, 13)
                            .overlay(Capsule().strokeBorder(HS.gold.opacity(0.5)))
                    }
                    if speaker.playing { D(speaker.line).font(.hs(16)).foregroundStyle(HS.italic) }
                    if denied { T("Turn on notifications for HolySteps in Settings so the alarm can ring.").font(.hs(12)).foregroundStyle(dawn) }
                    T("Keep your iPhone's sound on. Focus or Do Not Disturb can silence it unless HolySteps is allowed.").font(.hs(11)).foregroundStyle(HS.textMuted)
                }
                .padding(20).padding(.bottom, 40)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: on) { _, _ in save() }
        .onChange(of: time) { _, _ in save() }
        .onChange(of: days) { _, _ in save() }
        .onChange(of: style) { _, _ in save() }
        .onChange(of: snooze) { _, _ in save() }
        .onDisappear { speaker.stop() }
    }

    private func save() {
        let ud = UserDefaults.standard, c = Calendar.current.dateComponents([.hour, .minute], from: time)
        ud.set(on, forKey: "wakeOn"); ud.set((c.hour ?? 6) * 60 + (c.minute ?? 30), forKey: "wakeMinutes")
        ud.set(Array(days), forKey: "wakeDays"); ud.set(style.rawValue, forKey: "wakeStyle"); ud.set(snooze, forKey: "wakeSnooze")
        Task { let ok = await WakeAlarm.schedule(); await MainActor.run { denied = !ok; if !ok { on = false } } }
    }
}

/// Shown when the app opens from the alarm: the narrator starts, with Snooze and I'm up.
struct WakeRingView: View {
    @ObservedObject private var speaker = WakeSpeaker.shared
    let onClose: () -> Void
    var body: some View {
        ZStack {
            HSBackground()
            VStack(spacing: 18) {
                Spacer()
                D(Date().formatted(date: .omitted, time: .shortened)).font(.scaled(64, weight: .light)).foregroundStyle(HS.text)
                T("Good morning").font(.hs(24)).foregroundStyle(HS.text)
                D(speaker.line).font(.hs(19)).foregroundStyle(HS.italic).multilineTextAlignment(.center).padding(.horizontal, 28).frame(minHeight: 120)
                Spacer()
                GoldButton(title: "I'm up") { speaker.stop(); onClose() }.padding(.horizontal, 28)
                    .onAppear { WakeAlarm.ringOpened() }
                Button { speaker.stop(); WakeAlarm.snoozeNow(); onClose() } label: { D(tr("Snooze \(WakeAlarm.snooze) min")).font(.hs(15)).foregroundStyle(HS.textSecondary) }
                    .padding(.bottom, 30)
            }
        }
        .onAppear { speaker.play() }
    }
}

/// Opens the wake-up screen when the alarm notification is tapped, and lets alarms show while the app is open.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate, ObservableObject {
    static let shared = NotificationRouter()
    @Published var ringing = false

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        if info["wake"] as? Bool == true { await MainActor.run { ringing = true } }
        // "I drank one" on the water reminder: one more glass today, without opening the app.
        if response.actionIdentifier == SelfCare.drankAction { await MainActor.run { BodyStore.shared.add(water: 1) }; return }
        // "Taken" on a medicine reminder.
        if response.actionIdentifier == HealthHelper.takenAction, let id = info["medId"] as? String {
            await MainActor.run { Medicines.shared.markTaken(id) }; return
        }
        if response.actionIdentifier == BirthControl.takenAction { await MainActor.run { BirthControl.shared.markTaken() }; return }
        if response.actionIdentifier == BodyDose.takenAction { await MainActor.run { BodyDose.markTaken() }; return }
        // A tapped reminder opens its screen (Android's open_route).
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier, let route = info["route"] as? String {
            await MainActor.run { TabRouter.shared.open(route: route) }
        }
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        if notification.request.content.userInfo["wake"] as? Bool == true { await MainActor.run { ringing = true } }
        // Teen Mode: nothing shows in quiet hours (10 pm to 6 am), and no engagement pushes (TeenQuiet).
        if TeenProfile.isTeen && !TeenQuiet.presents(id: notification.request.identifier) { return [] }
        return [.banner, .sound, .list]
    }
}

#if canImport(AlarmKit)
/// The wake-up as a system alarm on iOS 26 and later. Tapping the notification that comes with it opens the narrator.
@available(iOS 26.0, *)
enum WakeSystemAlarm {
    struct Meta: AlarmMetadata {}
    private static let idsKey = "wakeSystemAlarmIds"

    static func schedule(on: Bool, minutes: Int, days: Set<Int>) async -> Bool {
        let m = AlarmManager.shared
        for s in UserDefaults.standard.stringArray(forKey: idsKey) ?? [] {
            if let id = UUID(uuidString: s) { try? m.cancel(id: id) }
        }
        UserDefaults.standard.removeObject(forKey: idsKey)
        guard on, !days.isEmpty else { return false }
        let state: AlarmManager.AuthorizationState
        switch m.authorizationState {
        case .notDetermined: state = (try? await m.requestAuthorization()) ?? .denied
        default: state = m.authorizationState
        }
        guard state == .authorized else { return false }
        let weekdays: [Locale.Weekday] = days.sorted().compactMap {
            switch $0 { case 1: .sunday; case 2: .monday; case 3: .tuesday; case 4: .wednesday; case 5: .thursday; case 6: .friday; case 7: .saturday; default: nil }
        }
        let stop = AlarmButton(text: LocalizedStringResource(stringLiteral: tr("Stop")), textColor: .white, systemImageName: "stop.circle")
        let alert = AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: tr("Good morning")), stopButton: stop,
                                            secondaryButton: nil, secondaryButtonBehavior: nil)
        let attributes = AlarmAttributes<Meta>(presentation: AlarmPresentation(alert: alert), metadata: Meta(), tintColor: Color(hex: 0xD4AF37))
        let relative = Alarm.Schedule.Relative(time: Alarm.Schedule.Relative.Time(hour: minutes / 60, minute: minutes % 60),
                                               repeats: .weekly(weekdays))
        let id = UUID()
        let config = AlarmManager.AlarmConfiguration<Meta>.alarm(schedule: .relative(relative), attributes: attributes,
                                                                  stopIntent: nil, secondaryIntent: nil, sound: .default)
        guard (try? await m.schedule(id: id, configuration: config)) != nil else { return false }
        UserDefaults.standard.set([id.uuidString], forKey: idsKey)
        return true
    }
}
#endif
