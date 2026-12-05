import SwiftUI
import CoreHaptics
import UIKit
import UserNotifications

/// Haptic breath prayer: the phone breathes with you. A rising buzz while you breathe in, soft taps while you hold,
/// a fading buzz while you breathe out, each half carrying a short line of Scripture. Works with the screen off
/// in your hand or eyes closed. Free for everyone. For relaxation only.
struct BreathPattern: Identifiable, Hashable {
    let id: String
    let name: String
    let inhale: Double, hold: Double, exhale: Double, rest: Double
    var cycle: Double { inhale + hold + exhale + rest }

    static let all = [
        BreathPattern(id: "calm", name: "Calm (4 · 6)", inhale: 4, hold: 0, exhale: 6, rest: 0),
        BreathPattern(id: "box", name: "Box (4 · 4 · 4 · 4)", inhale: 4, hold: 4, exhale: 4, rest: 4),
        BreathPattern(id: "sleep", name: "Sleep (4 · 7 · 8)", inhale: 4, hold: 7, exhale: 8, rest: 0),
        BreathPattern(id: "paced", name: "Paced (5 · 5)", inhale: 5, hold: 0, exhale: 5, rest: 0),
    ]
}

struct BreathLine: Hashable { let inn: String; let out: String; let ref: String }

/// Grace guides the breath prayer from her recorded "breath" pack (the same lines as Android): she opens with the
/// pattern, counts the first two rounds, and closes. After two rounds the buzz and the circle carry it.
enum BreathVoice {
    static let pack = "breath"
    static func intro(_ p: BreathPattern) -> [String] {
        let open: [String: [String]] = [
            "calm": ["Let's breathe together. Calming breath: In 4 · out 6.", "A longer exhale slows your heart rate."],
            "box": ["Let's breathe together. Box breathing: In 4 · hold 4 · out 4 · hold 4.", "Steadies a racing mind."],
            "sleep": ["Let's breathe together. 4-7-8 breath: In 4 · hold 7 · out 8.", "Helps your body settle for sleep."],
            "paced": ["Let's breathe together. Paced breathing: In 5 · out 5 — about six breaths a minute.", "Eases stress and hot flashes."],
        ]
        return (open[p.id] ?? []) + ["Get comfortable and let your shoulders drop.", "Follow the circle, or just my voice."]
    }
    static func cues(_ p: BreathPattern) -> [(String, Double)] {
        [("Breathe in", p.inhale), ("Hold", p.hold), ("Breathe out", p.exhale), ("Hold", p.rest)].filter { $0.1 > 0 }
    }
    static let closing = ["Let your breathing return to its own easy rhythm.", "\"Be still, and know that I am God.\"", "Well done."]
}

enum BreathLines {
    static let all = [
        BreathLine(inn: "Be still", out: "and know that I am God", ref: "Psalm 46:10"),
        BreathLine(inn: "The Lord is my shepherd", out: "I shall not want", ref: "Psalm 23:1"),
        BreathLine(inn: "Come unto me", out: "and I will give you rest", ref: "Matthew 11:28"),
        BreathLine(inn: "My peace I give", out: "let not your heart be troubled", ref: "John 14:27"),
        BreathLine(inn: "In quietness", out: "shall be your strength", ref: "Isaiah 30:15"),
    ]
}

@MainActor
final class BreathHaptics {
    private var engine: CHHapticEngine?
    private var player: CHHapticAdvancedPatternPlayer?
    var supported: Bool { CHHapticEngine.capabilitiesForHardware().supportsHaptics }

    func start(_ p: BreathPattern) {
        guard supported else { return }
        do {
            let e = try CHHapticEngine()
            e.isAutoShutdownEnabled = false
            e.resetHandler = { [weak self] in Task { @MainActor in self?.restart(p) } }
            try e.start()
            engine = e
            let pl = try e.makeAdvancedPlayer(with: pattern(p))
            pl.loopEnabled = true
            pl.loopEnd = p.cycle
            try pl.start(atTime: CHHapticTimeImmediate)
            player = pl
        } catch { stop() }
    }

    private func restart(_ p: BreathPattern) { stop(); start(p) }

    func stop() {
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
        engine?.stop()
        engine = nil
    }

    private func pattern(_ p: BreathPattern) throws -> CHHapticPattern {
        var events: [CHHapticEvent] = []
        var curves: [CHHapticParameterCurve] = []
        func continuous(_ t: Double, _ d: Double) {
            events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.15)], relativeTime: t, duration: d))
        }
        // Breathe in: intensity rises from a whisper to medium.
        continuous(0, p.inhale)
        curves.append(CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: 0, value: 0.08), .init(relativeTime: p.inhale, value: 0.6)], relativeTime: 0))
        // Hold: one gentle tap each second.
        var t = p.inhale
        while t < p.inhale + p.hold - 0.01 {
            events.append(CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.35),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.3)], relativeTime: t + 0.5))
            t += 1
        }
        // Breathe out: intensity falls back to nothing.
        let out = p.inhale + p.hold
        continuous(out, p.exhale)
        curves.append(CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: 0, value: 0.5), .init(relativeTime: p.exhale, value: 0.02)], relativeTime: out))
        return try CHHapticPattern(events: events, parameterCurves: curves)
    }
}

/// Breathing picked for the moment (Android's BreathAdvisor). Long, slow exhales calm best: in a randomized trial,
/// 5 minutes a day of exhale-focused breathing lifted mood more than mindfulness meditation (Balban et al., Cell
/// Reports Medicine 2023). Night gets 4-7-8, midday box, after a workout paced. A pattern the person picks instead in
/// a part of the day comes first there next time. An optional daily breath break arrives at their chosen time.
enum BreathAdvisor {
    struct Advice { let pattern: BreathPattern; let minutes: Int; let why: String }
    private static let d = UserDefaults.standard
    private static func window(_ h: Int) -> String { switch h { case 5...10: "morning"; case 11...16: "midday"; case 17...20: "evening"; default: "night" } }
    private static func p(_ id: String) -> BreathPattern { BreathPattern.all.first { $0.id == id } ?? BreathPattern.all[0] }

    static func forNow(_ date: Date = Date()) -> Advice {
        let h = Calendar.current.component(.hour, from: date)
        let minutes = d.object(forKey: "breath.minutes") as? Int ?? 5
        if let c = CheckInStore.shared.today, c.mood <= 2 || c.peace <= 2 {
            return Advice(pattern: p("calm"), minutes: max(minutes, 5), why: "You checked in feeling low. A long exhale calms you fastest.")
        }
        if h >= 21 || h < 5 { return Advice(pattern: p("sleep"), minutes: minutes, why: "Late in the day: this one helps your body settle for sleep.") }
        if let pref = d.string(forKey: "breath.pref.\(window(h))") { return Advice(pattern: p(pref), minutes: minutes, why: "Your usual at this time of day.") }
        if ActivityLog.shared.did(.workoutSet, on: AppStore.dayKey(date)) {
            return Advice(pattern: p("paced"), minutes: minutes, why: "You worked out today. Slow breathing helps you recover.")
        }
        switch h {
        case 11...16: return Advice(pattern: p("box"), minutes: minutes, why: "A midday reset to steady your focus.")
        case 17...20: return Advice(pattern: p("calm"), minutes: minutes, why: "Let the day go with a longer exhale.")
        default: return Advice(pattern: p("paced"), minutes: minutes, why: "Start the day steady, about six slow breaths a minute.")
        }
    }

    static func started(_ pattern: BreathPattern, minutes: Int, suggested: BreathPattern?) {
        d.set(minutes, forKey: "breath.minutes")
        let h = Calendar.current.component(.hour, from: Date())
        if let s = suggested, s.id != pattern.id { d.set(pattern.id, forKey: "breath.pref.\(window(h))") }
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let k = "breath.times"
        d.set(Array(((d.stringArray(forKey: k) ?? []) + ["\(AppStore.dayKey())|\((c.hour ?? 0) * 60 + (c.minute ?? 0))"]).suffix(60)), forKey: k)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["breath.\(AppStore.dayKey())"])
    }

    static var isOn: Bool { d.bool(forKey: "breath.on") }
    static var minute: Int { d.object(forKey: "breath.min") as? Int ?? 15 * 60 }
    static func set(on: Bool, minute: Int) {
        d.set(on, forKey: "breath.on"); d.set(min(max(minute, 300), 1380), forKey: "breath.min")
        if on { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in } }
        schedule()
    }

    /// The next 7 daily breath breaks, at the time they chose, moving toward when they usually breathe (4+ days, within 90 min).
    static func schedule() {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { reqs in
            center.removePendingNotificationRequests(withIdentifiers: reqs.map(\.identifier).filter { $0.hasPrefix("breath.") })
            DispatchQueue.main.async {
                guard isOn else { return }
                let chosen = minute, cal = Calendar.current, now = Date()
                let cutoff = AppStore.dayKey(now.addingTimeInterval(-30 * 86_400))
                var firsts: [String: Int] = [:]
                for e in d.stringArray(forKey: "breath.times") ?? [] {
                    let p = e.split(separator: "|"); guard p.count == 2, let m = Int(p[1]), String(p[0]) >= cutoff, abs(m - chosen) <= 180 else { continue }
                    firsts[String(p[0])] = min(firsts[String(p[0])] ?? .max, m)
                }
                let at = firsts.count >= 4 ? min(max(firsts.values.sorted()[firsts.count / 2] - 5, chosen - 90), chosen + 90) : chosen
                let breathedToday = (d.stringArray(forKey: "breath.times") ?? []).contains { $0.hasPrefix(AppStore.dayKey(now) + "|") }
                for offset in 0..<7 {
                    guard let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now)),
                          let when = cal.date(byAdding: .minute, value: at, to: day), when > now, !(offset == 0 && breathedToday) else { continue }
                    let a = forNow(when)
                    let content = UNMutableNotificationContent()
                    content.title = tr("Time for a breath break")
                    content.body = "\(tr(a.pattern.name)) · \(a.minutes) min"
                    content.sound = .default
                    content.userInfo = ["route": "feature:Breath prayer"]
                    center.add(UNNotificationRequest(identifier: "breath.\(AppStore.dayKey(when))", content: content,
                        trigger: UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: when), repeats: false)))
                }
            }
        }
    }
}

struct BreathPrayerView: View {
    @State private var pattern = BreathAdvisor.forNow().pattern
    @State private var minutes = BreathAdvisor.forNow().minutes
    private let advice = BreathAdvisor.forNow()
    @State private var breakOn = BreathAdvisor.isOn
    @State private var breakMinute = BreathAdvisor.minute
    @State private var running = false
    @State private var started = Date()
    @State private var lineIndex = Int.random(in: 0..<BreathLines.all.count)
    @State private var haptics = BreathHaptics()
    @State private var done = false
    @State private var introDone = false
    @State private var voice: Task<Void, Never>?
    /// With Reduce Motion the circle stays still; the words and haptics still pace the breath.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            HSBackground()
            VStack(spacing: 18) {
                T("Breath prayer").font(.hs(28, .semibold)).foregroundStyle(HS.text).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 58)
                if running { session } else { setup }
                Spacer()
            }
            .padding(.horizontal, 20)
        }
        .toolbar(.hidden, for: .navigationBar)
        .hsBackButton()
        .onDisappear { voice?.cancel(); GraceVoice.stop(); haptics.stop(); UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 16) {
            T(haptics.supported ? "Hold your phone, close your eyes, and breathe with the gentle buzz. It rises as you breathe in and fades as you breathe out." : "Breathe with the circle: in as it grows, out as it shrinks.")
                .font(.hs(14)).foregroundStyle(HS.textSecondary)
            if done { T("Well done. Carry this peace into your day.").font(.hs(15, .semibold)).foregroundStyle(HS.gold) }
            // Picked for this moment; the other breaths stay one tap away below.
            VStack(alignment: .leading, spacing: 4) {
                T("Picked for now").font(.hs(11, .semibold)).foregroundStyle(HS.textMuted)
                D("\(tr(advice.pattern.name)) · \(advice.minutes) min").font(.hs(17, .semibold)).foregroundStyle(HS.text)
                T(advice.why).font(.hs(13)).foregroundStyle(HS.textSecondary)
            }
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(BreathPattern.all) { p in
                        Button { pattern = p } label: {
                            HStack {
                                T(p.name).font(.hs(15)).foregroundStyle(HS.text)
                                Spacer()
                                if pattern == p { Image(systemName: "checkmark").foregroundStyle(HS.gold) }
                            }
                        }.buttonStyle(.plain)
                    }
                    Picker("", selection: $minutes) {
                        ForEach([1, 3, 5, 10], id: \.self) { m in D(tr("{0} min").replacingOccurrences(of: "{0}", with: "\(m)")).tag(m) }
                    }.pickerStyle(.segmented)
                }
            }
            GoldButton(title: "Begin") { begin() }
            HStack(spacing: 12) {
                T("🌬️").font(.scaled(22))
                VStack(alignment: .leading, spacing: 2) {
                    T("Daily breath break").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    if breakOn {
                        DatePicker("", selection: Binding(get: { Calendar.current.date(bySettingHour: breakMinute / 60, minute: breakMinute % 60, second: 0, of: Date()) ?? Date() },
                                                          set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); breakMinute = (c.hour ?? 15) * 60 + (c.minute ?? 0); BreathAdvisor.set(on: true, minute: breakMinute) }),
                                   displayedComponents: .hourAndMinute).labelsHidden()
                    } else { T("Off").font(.hs(12)).foregroundStyle(HS.textMuted) }
                }
                Spacer()
                Toggle("", isOn: Binding(get: { breakOn }, set: { breakOn = $0; BreathAdvisor.set(on: $0, minute: breakMinute) })).labelsHidden()
            }
            .padding(14).background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
        }
        .onAppear { BreathAdvisor.schedule() }
    }

    private var session: some View {
        TimelineView(.animation) { ctx in
            let e = introDone ? ctx.date.timeIntervalSince(started) : 0
            let phase = e.truncatingRemainder(dividingBy: pattern.cycle)
            let line = BreathLines.all[(lineIndex + Int(e / pattern.cycle)) % BreathLines.all.count]
            let (label, scale): (String, Double) = {
                if !introDone { return ("Get comfortable", 0.55) }
                if phase < pattern.inhale { return ("Breathe in", 0.55 + 0.45 * phase / pattern.inhale) }
                if phase < pattern.inhale + pattern.hold { return ("Hold", 1) }
                if phase < pattern.inhale + pattern.hold + pattern.exhale {
                    return ("Breathe out", 1 - 0.45 * (phase - pattern.inhale - pattern.hold) / pattern.exhale)
                }
                return ("Rest", 0.55)
            }()
            let left = max(0, Double(minutes * 60) - e)
            VStack(spacing: 22) {
                ZStack {
                    Circle().fill(RadialGradient(colors: [HS.gold.opacity(0.55), HS.faith.opacity(0.12)], center: .center, startRadius: 0, endRadius: 150))
                        .frame(width: 280, height: 280).scaleEffect(reduceMotion ? 0.8 : scale)
                    VStack(spacing: 6) {
                        T(label).font(.hs(22, .semibold)).foregroundStyle(HS.text)
                        T(label == "Breathe out" || label == "Rest" ? line.out : line.inn).font(.accent(20)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center)
                    }.padding(30)
                }
                .frame(height: 300)
                D(line.ref).font(.hs(12)).foregroundStyle(HS.textMuted)
                D(String(format: "%d:%02d", Int(left) / 60, Int(left) % 60)).font(.hs(15).monospacedDigit()).foregroundStyle(HS.textMuted)
                Button { finish() } label: { T("End").font(.hs(15, .semibold)).foregroundStyle(HS.gold) }
            }
            .frame(maxWidth: .infinity)
            .onChange(of: left == 0) { _, end in if end && introDone { finish(completed: true) } }
        }
    }

    private func begin() {
        BreathAdvisor.started(pattern, minutes: minutes, suggested: advice.pattern)
        done = false; introDone = false; started = Date(); running = true
        UIApplication.shared.isIdleTimerDisabled = true
        let p = pattern
        voice?.cancel()
        voice = Task { @MainActor in
            // Grace opens; the buzz and the clock start when she's done.
            for line in BreathVoice.intro(p) {
                if Task.isCancelled { return }
                await GraceVoice.say(line, pack: BreathVoice.pack)
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
            if Task.isCancelled { return }
            started = Date(); introDone = true
            haptics.start(p)
            // Then she counts the first two rounds, each cue at the start of its phase.
            var t = 0.0
            for _ in 0..<2 {
                for (cue, secs) in BreathVoice.cues(p) {
                    let wait = started.addingTimeInterval(t).timeIntervalSinceNow
                    if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
                    if Task.isCancelled { return }
                    Task { @MainActor in await GraceVoice.say(cue, pack: BreathVoice.pack) }
                    t += secs
                }
            }
        }
    }

    private func finish(completed: Bool = false) {
        voice?.cancel(); voice = nil
        haptics.stop(); running = false; done = true; introDone = false
        UIApplication.shared.isIdleTimerDisabled = false
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if completed {
            // The time is up: Grace closes the prayer.
            voice = Task { @MainActor in
                for line in BreathVoice.closing {
                    if Task.isCancelled { return }
                    await GraceVoice.say(line, pack: BreathVoice.pack)
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
            }
        } else {
            GraceVoice.stop()
        }
    }
}
