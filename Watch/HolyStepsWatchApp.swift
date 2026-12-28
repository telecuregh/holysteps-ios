import SwiftUI
import HealthKit
import WatchKit
import WatchConnectivity

/// HolySteps on Apple Watch: a walk recorded as a workout (time, steps, heart rate, distance, saved to Apple Health)
/// and, with Faith in Fitness at Full, today's verse, the prayer walk and a breath prayer you feel on your wrist. The
/// walk and breath prayer come with the Fitness plan; the iPhone tells the watch which plans are on and its Faith in
/// Fitness level (WatchWords). Nothing leaves your devices.
@main
struct HolyStepsWatchApp: App {
    var body: some Scene { WindowGroup { WatchHome() } }
}

private var spanish: Bool { (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("es") }
private func L(_ en: String, _ es: String) -> String { spanish ? es : en }

final class WatchPlans: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchPlans()
    /// When the walk tools' plan ends (ms), as the iPhone sent it; checked against the watch's own clock (plan-lapse M2).
    @Published var fitnessUntil = (UserDefaults.standard.object(forKey: "fitnessUntil") as? NSNumber)?.int64Value
    @Published var fitnessFlag = UserDefaults.standard.bool(forKey: "fitness")
    var fitness: Bool {
        if let until = fitnessUntil { return Double(until) / 1000 > Date().timeIntervalSince1970 }
        return fitnessFlag
    }
    /// Faith in Fitness as the iPhone sent it ("FULL", "LIGHT", "OFF"); nil, and so neutral, until it has.
    @Published var faith = UserDefaults.standard.string(forKey: "faith")

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }
    private func apply(_ c: [String: Any]) {
        if let level = c["faith"] as? String {
            DispatchQueue.main.async { self.faith = level; UserDefaults.standard.set(level, forKey: "faith") }
        }
        if let until = (c["fitnessUntil"] as? NSNumber)?.int64Value {
            DispatchQueue.main.async { self.fitnessUntil = until; UserDefaults.standard.set(NSNumber(value: until), forKey: "fitnessUntil") }
        }
        guard let f = c["fitness"] as? Bool else { return }
        DispatchQueue.main.async { self.fitnessFlag = f; UserDefaults.standard.set(f, forKey: "fitness") }
    }
    func session(_ s: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) { apply(s.receivedApplicationContext) }
    func session(_ s: WCSession, didReceiveApplicationContext c: [String: Any]) { apply(c) }
}

struct WatchHome: View {
    @ObservedObject private var plans = WatchPlans.shared
    var body: some View {
        NavigationStack {
            List {
                if WatchWords.showsFaithTools(plans.faith) {
                    NavigationLink { VerseScreen() } label: { Label(L("Today's verse", "Versículo de hoy"), systemImage: "book") }
                }
                if plans.fitness {
                    NavigationLink { WalkScreen(level: plans.faith) } label: { Label(WatchWords.walkTitle(plans.faith, spanish: spanish), systemImage: "figure.walk") }
                    if WatchWords.showsFaithTools(plans.faith) {
                        NavigationLink { BreatheScreen() } label: { Label(L("Breath prayer", "Oración de respiración"), systemImage: "wind") }
                    }
                } else {
                    Text(WatchWords.needsPlan(plans.faith, spanish: spanish))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("HolySteps")
        }
        .onAppear { plans.activate() }
    }
}

struct VerseScreen: View {
    var body: some View {
        let v = DailyVerses.forDay()
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("“\(spanish ? v.es : v.text)”").font(.body.italic())
                Text(spanish ? DailyVerses.spanishRef(v.ref) : v.ref).font(.footnote.weight(.semibold)).foregroundStyle(NavyGlass.gold)
            }
        }
    }
}

final class WalkSession: NSObject, ObservableObject, HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    /// Faith in Fitness when the walk started: the name it's saved under in Apple Health (WatchWords.healthName).
    var level: String?
    private let health = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    @Published var running = false
    @Published var paused = false
    @Published var saved = false
    @Published var start: Date?
    @Published var steps = 0
    @Published var heart = 0
    @Published var meters = 0.0

    @Published var pending = false
    @Published var problem = ""
    private var held: Date?
    private var rest = 0.0
    private var isRun = false
    @Published var duration = 0
    func elapsed(_ now: Date) -> Int {
        max(0, Int((held ?? now).timeIntervalSince(start ?? now) - rest))
    }
    func begin(run: Bool = false) {
        guard !pending && !running else { return }
        pending = true; saved = false; problem = ""
        let share: Set<HKSampleType> = [HKObjectType.workoutType()]
        let read: Set<HKObjectType> = [HKQuantityType(.stepCount), HKQuantityType(.heartRate), HKQuantityType(.distanceWalkingRunning), HKQuantityType(.activeEnergyBurned)]
        health.requestAuthorization(toShare: share, read: read) { ok, _ in
            DispatchQueue.main.async {
                self.pending = false
                guard ok else { self.problem = L("Check Health access", "Revisa el acceso a Salud"); return }
                self.startSession(run: run)
            }
        }
    }

    private func startSession(run: Bool) {
        let c = HKWorkoutConfiguration()
        isRun = run
        c.activityType = run ? .running : .walking
        c.locationType = .outdoor
        guard let s = try? HKWorkoutSession(healthStore: health, configuration: c) else { problem = L("Could not start", "No se pudo iniciar"); return }
        steps = 0; meters = 0; heart = 0; paused = false; held = nil; rest = 0
        let b = s.associatedWorkoutBuilder()
        b.dataSource = HKLiveWorkoutDataSource(healthStore: health, workoutConfiguration: c)
        s.delegate = self; b.delegate = self
        session = s; builder = b
        let now = Date()
        s.startActivity(with: now)
        b.beginCollection(withStart: now) { ok, _ in
            guard !ok else { return }
            DispatchQueue.main.async {
                guard self.session === s, self.running else { return }
                s.end()
                self.running = false
                self.problem = L("Unable to record. Check Health access.", "No se pudo iniciar. Revisa Salud.")
            }
        }
        start = now; running = true; saved = false
        WKInterfaceDevice.current().play(.start)
    }

    func togglePause() {
        if let since = held {
            rest += Date().timeIntervalSince(since)
            held = nil; session?.resume()
        } else { held = Date(); session?.pause() }
        paused.toggle()
    }

    func end() {
        guard let builder, !pending else { return }
        pending = true
        duration = elapsed(Date())
        session?.end()
        builder.endCollection(withEnd: Date()) { ok, _ in
            guard ok else {
                DispatchQueue.main.async { self.pending = false; self.problem = L("Unable to save", "No se pudo guardar") }
                return
            }
            builder.addMetadata([HKMetadataKeyWorkoutBrandName: self.isRun ? "HolySteps run" : WatchWords.healthName(self.level)]) { _, _ in
                builder.finishWorkout { result, _ in DispatchQueue.main.async {
                    self.pending = false; self.saved = result != nil
                    if self.saved { WKInterfaceDevice.current().play(.success) }
                    else { self.problem = L("Unable to save", "No se pudo guardar") }
                } }
            }
        }
        running = false
    }

    func workoutBuilder(_ b: HKLiveWorkoutBuilder, didCollectDataOf types: Set<HKSampleType>) {
        let s = b.statistics(for: HKQuantityType(.stepCount))?.sumQuantity()?.doubleValue(for: .count()) ?? 0
        let h = b.statistics(for: HKQuantityType(.heartRate))?.mostRecentQuantity()?.doubleValue(for: HKUnit.count().unitDivided(by: .minute())) ?? 0
        let d = b.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meter()) ?? 0
        DispatchQueue.main.async { guard b === self.builder, self.running else { return }; self.steps = Int(s); self.heart = Int(h); self.meters = d }
    }
    func workoutBuilderDidCollectEvent(_ b: HKLiveWorkoutBuilder) {}
    func workoutSession(_ s: HKWorkoutSession, didChangeTo to: HKWorkoutSessionState, from: HKWorkoutSessionState, date: Date) {}
    func workoutSession(_ s: HKWorkoutSession, didFailWithError error: Error) {
        DispatchQueue.main.async {
            guard self.session === s else { return }
            self.running = false
            self.pending = false
            self.problem = L("Workout interrupted", "Entrenamiento interrumpido")
        }
    }
}

struct WalkScreen: View {
    let level: String?
    @StateObject private var walk = WalkSession()
    var body: some View {
        ScrollView { VStack(spacing: 6) {
            if walk.running, let start = walk.start {
                TimelineView(.periodic(from: start, by: 1)) { ctx in
                    let t = walk.elapsed(ctx.date)
                    if walk.meters >= 100 && t > 0 {
                        let pace = Int((Double(t) * 1000 / walk.meters).rounded())
                        Text(String(format: "%d:%02d / km", pace / 60, pace % 60)).font(.caption2)
                    }
                    Text(String(format: "%d:%02d", t / 60, t % 60)).font(.title2.monospacedDigit().weight(.semibold))
                }
                HStack {
                    Label("\(walk.steps)", systemImage: "shoeprints.fill")
                    if walk.heart > 0 { Label("\(walk.heart)", systemImage: "heart.fill").foregroundStyle(.red) }
                }.font(.footnote)
                Text(Measurement(value: walk.meters, unit: UnitLength.meters).converted(to: .miles).formatted(.measurement(width: .abbreviated, numberFormatStyle: .number.precision(.fractionLength(2)))))
                    .font(.footnote).foregroundStyle(.secondary)
                HStack {
                    Button(walk.paused ? L("Resume", "Seguir") : L("Pause", "Pausa")) { walk.togglePause() }
                    Button(L("End", "Terminar"), role: .destructive) { walk.end() }
                }
            } else {
                if walk.pending { ProgressView() }
                if !walk.problem.isEmpty { Text(walk.problem).font(.caption2) }
                if walk.saved {
                    Text(L("Saved to Apple Health.", "Guardado en Salud.")).font(.footnote).multilineTextAlignment(.center)
                    Text(String(format: "%d:%02d · %.2f km", walk.duration / 60, walk.duration % 60, walk.meters / 1000)).font(.caption2)
                }
                Button { walk.level = level; walk.begin() } label: { Label(L("Start walking", "Empezar"), systemImage: "play.fill") }.tint(NavyGlass.gold)
                    .disabled(walk.pending)
                Button { walk.level = level; walk.begin(run: true) } label: {
                    Label(L("Start run", "Correr"), systemImage: "figure.run")
                }.disabled(walk.pending)
            }
        } }.navigationBarBackButtonHidden(walk.running || walk.pending)
    }
}

/// In 4 seconds, out 6, with a tap on the wrist at each turn.
struct BreatheScreen: View {
    @State private var on = false
    @State private var inhale = false
    @State private var count = 0
    private let lines = [("Be still", "and know that I am God", "Estad quietos", "y conoced que yo soy Dios"),
                         ("The Lord is my shepherd", "I shall not want", "Jehová es mi pastor", "nada me faltará")]

    var body: some View {
        let l = lines[(count / 2) % lines.count]
        VStack(spacing: 8) {
            Circle().fill(NavyGlass.gold.opacity(0.5)).frame(width: inhale ? 110 : 55, height: inhale ? 110 : 55)
                .animation(.easeInOut(duration: inhale ? 4 : 6), value: inhale)
            Text(inhale ? (spanish ? l.2 : l.0) : (spanish ? l.3 : l.1)).font(.footnote).multilineTextAlignment(.center)
            Button(on ? L("End", "Terminar") : L("Begin", "Empezar")) { on.toggle(); if on { step() } }
        }
    }

    private func step() {
        guard on else { return }
        inhale.toggle(); count += 1
        WKInterfaceDevice.current().play(inhale ? .directionUp : .directionDown)
        DispatchQueue.main.asyncAfter(deadline: .now() + (inhale ? 4 : 6)) { step() }
    }
}
