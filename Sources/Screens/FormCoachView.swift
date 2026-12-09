import SwiftUI
import AVFoundation

/// Android's Form Coach: the front camera watches posture during bodyweight exercises
/// (data/FormCoach.kt, ui/screens/FormCoachScreen.kt). Coach-paced reps (Core/CoachPacedReps.swift, patent
/// design-around P1): the coach sets the pace and calls each rep, and Vision body pose (PoseCoach.swift) only checks
/// your position at each "Hold.". The Rep button still counts by hand. Automatic camera counting is off and
/// unreachable (FormCoachMode.autoCountEnabled, pending attorney review). Premium feature (.formCoach).

struct FormCoachView: View {
    let routineName: String
    let sets: Int
    let reps: Int

    @State private var currentSet = 1
    @State private var repCount = 0
    @State private var running = false
    @State private var cameraGranted = false
    @State private var showCamera = false
    @StateObject private var tracker = PoseTracker()
    @State private var done = false
    /// The reps of the set just saved, so "Undo last set" can take it back (nil once undone or none saved yet).
    @State private var lastSetReps: Int?
    // Coach-paced reps: the coach's set, what it shows, and what the camera saw at each called rep.
    @State private var paced: CoachPacedSet?
    @State private var voice: PacedVoice?
    @State private var tempo: CoachPacedSet.Tempo = .steady
    @State private var coachWord = ""
    @State private var coachPhase: CoachPacedSet.Phase = .idle
    @State private var checks: [CoachPacedSet.Check] = []
    @State private var lostPause = false
    @AppStorage("formCoachVoice") private var voiceOn = true
    /// The coach's clock (kept, not rebuilt each time the camera redraws the view).
    private let clock = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    @ObservedObject private var account = AccountStore.shared
    @Environment(\.dismiss) private var dismiss

    private let tips = [
        "Keep your core tight throughout the movement.",
        "Breathe out on the effort, in on the return.",
        "Move through the full range of motion.",
        "Keep your neck neutral, look straight ahead.",
        "Slow down on the way back for more benefit.",
        "Quality over speed. Control the movement.",
    ]
    @State private var tipIndex = 0

    var body: some View {
        ZStack {
            HSBackground()
            if done {
                doneView
            } else {
                VStack(spacing: 0) {
                    header
                    cameraArea
                    controls
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        // The pre-exercise safety check before the first set (and yearly after).
        .readinessGate(onLeave: { dismiss() })
        .onAppear {
            // Automatic counting stays off (FormCoachMode.autoCountEnabled); the camera only feeds the coach's checks.
            if FormCoachMode.autoCountEnabled { tracker.onRep = { manualRep() } }
            let move = PoseMove.from(routineName)
            if voice == nil { voice = PacedVoice(move: move.moveWord, correction: move.correction) }
            tracker.onReading = { seen, value in
                paced?.onReading(seen: seen, value: value, Self.nowMs())
                if coachPhase == .idle, voiceOn, let line = voice?.onSeen(seen) { say(line) }
            }
            checkCamera()
        }
        .onDisappear { stopTimer(); tracker.stop(); tracker.onReading = nil }
        // The coach's clock: every tenth of a second it says, shows and counts whatever is due. A timer, not an animation.
        .onReceive(clock) { _ in tickCoach() }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 4) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.scaled(17)).foregroundStyle(HS.text)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                Spacer()
                VStack {
                    T(routineName).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    T("Set \(currentSet) of \(sets)").font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                Spacer()
                Button { voiceOn.toggle(); if !voiceOn { GraceVoice.stop() } } label: {
                    Image(systemName: voiceOn ? "speaker.wave.2" : "speaker.slash").font(.scaled(17)).foregroundStyle(HS.text)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr(voiceOn ? "Spoken coaching on" : "Spoken coaching off"))
            }
            .padding(.horizontal, 16)
            Divider().opacity(0.3)
        }
        .padding(.top, 60)
    }

    // MARK: Camera area

    private var cameraArea: some View {
        ZStack {
            if showCamera && cameraGranted {
                PoseCameraView(tracker: tracker)
                    .frame(maxWidth: .infinity)
                    .frame(height: 320)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .padding(.horizontal, 20)
            } else {
                RoundedRectangle(cornerRadius: 20)
                    .fill(HS.overlay(0.08))
                    .frame(height: 320)
                    .padding(.horizontal, 20)
                    .overlay {
                        VStack(spacing: 10) {
                            Image(systemName: "camera.fill").font(.scaled(32)).foregroundStyle(HS.textMuted)
                            if !cameraGranted {
                                T("Allow camera access in Settings to see your form")
                                    .font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
                                    .padding(.horizontal, 20)
                                Button { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) } label: {
                                    T("Open Settings").font(.hs(13, .semibold)).foregroundStyle(HS.peach)
                                }
                            } else {
                                T("Camera ready").font(.hs(13)).foregroundStyle(HS.textMuted)
                            }
                        }
                    }
            }
            VStack {
                if showCamera && cameraGranted && (running || lostPause) && !tracker.seen {
                    T("Step back so your whole body is in view").font(.hs(13, .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 6).background(Capsule().fill(.black.opacity(0.5))).padding(.top, 12)
                }
                Spacer()
                // Rep counter overlay, with the coach's call above it, big enough to follow from across the room.
                VStack(spacing: 2) {
                    if !coachWord.isEmpty {
                        T(coachWord).font(.hs(28, .bold)).foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 3)
                    }
                    D("\(repCount)").font(.hs(56, .bold)).foregroundStyle(.white).monospacedDigit()
                        .shadow(color: .black.opacity(0.5), radius: 4)
                    T("of \(reps) reps").font(.hs(14)).foregroundStyle(.white.opacity(0.85))
                        .shadow(color: .black.opacity(0.5), radius: 2)
                    if !checks.isEmpty {
                        T("\(checks.filter { $0 == .pass }.count) in position").font(.hs(13, .semibold)).foregroundStyle(.white.opacity(0.85))
                            .shadow(color: .black.opacity(0.5), radius: 2)
                    }
                }
                .padding(.bottom, 20)
            }
            .frame(height: 320)
        }
        .padding(.top, 20)
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: 16) {
            GlassCard {
                HStack(spacing: 8) {
                    Image(systemName: "lightbulb").font(.scaled(14)).foregroundStyle(HS.gold)
                    T(coachNote ?? tracker.cue ?? tips[tipIndex % tips.count]).font(.hs(13))
                        .foregroundStyle(coachNote == nil && tracker.cue == nil ? HS.textSecondary : HS.gold)
                }
            }
            .padding(.horizontal, 20).padding(.top, 20)

            // What the camera saw at each rep the coach called: in position, not quite, or not seen (the last ten).
            if let last = checks.last {
                HStack(spacing: 6) {
                    ForEach(Array(checks.suffix(10).enumerated()), id: \.offset) { _, c in
                        Circle().fill(c == .pass ? HS.gold : c == .tryAgain ? HS.peach : HS.overlay(0.2)).frame(width: 12, height: 12)
                    }
                    T(last == .pass ? "In position" : last == .tryAgain ? "Not quite" : "Couldn't see you")
                        .font(.hs(13)).foregroundStyle(last == .tryAgain ? HS.peach : HS.textMuted).padding(.leading, 4)
                }
                .padding(.horizontal, 20)
                .accessibilityElement(children: .combine)
            }

            // The pace, chosen before the coach starts.
            if coachPhase == .idle && checks.isEmpty {
                HStack(spacing: 8) {
                    ForEach(CoachPacedSet.Tempo.allCases, id: \.self) { t in
                        Button { tempo = t; paced = nil } label: {
                            T(t.label).font(.hs(13, .semibold)).foregroundStyle(tempo == t ? HS.onGold : HS.text)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(Capsule().fill(tempo == t ? HS.goldFill : AnyShapeStyle(HS.overlay(0.08))))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 12) {
                Button { removeRep() } label: {
                    Image(systemName: "minus").font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(repCount > 0 ? HS.text : HS.textMuted)
                        .frame(width: 52).padding(.vertical, 14)
                        .background(Capsule().fill(HS.overlay(0.08)))
                        .overlay(Capsule().strokeBorder(HS.overlay(0.14), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(repCount == 0)
                .accessibilityLabel(tr("Take back a rep"))
                Button { manualRep() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus").font(.scaled(17, weight: .semibold))
                        T("Rep").font(.hs(15, .semibold))
                    }
                    .foregroundStyle(HS.onGold)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(GoldSatin(shape: Capsule()))
                }
                .buttonStyle(.plain)

                Button {
                    if running { stopTimer() } else { startTimer() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: running ? "pause.fill" : "play.fill").font(.scaled(15))
                        T(running ? "Pause" : coachPhase == .done ? "Set complete" : coachPhase == .paused ? "Resume" : "Start coach").font(.hs(14))
                    }
                    .foregroundStyle(HS.text)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(Capsule().fill(HS.overlay(0.08)))
                    .overlay(Capsule().strokeBorder(HS.overlay(0.14), lineWidth: 1))
                }
                .buttonStyle(.plain)
                // The coach's set is done: "Done with set" saves it; the next set gets a fresh coach.
                .disabled(coachPhase == .done && !running)
            }
            .padding(.horizontal, 20)

            Button { finishSet() } label: {
                T(currentSet >= sets ? "Finish workout" : "Done with set \(currentSet)")
                    .font(.hs(14)).foregroundStyle(repCount > 0 ? HS.peach : HS.textMuted)
            }
            .buttonStyle(.plain)
            // A set with no reps isn't saved.
            .disabled(repCount == 0)
            if lastSetReps != nil {
                Button { undoLastSet() } label: { T("Undo last set").font(.hs(13)).foregroundStyle(HS.gold) }
                    .buttonStyle(.plain)
            }
        }
    }

    // MARK: Done

    private var doneView: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "checkmark.seal.fill").font(.scaled(56)).foregroundStyle(HS.body)
            T("Workout complete!").font(.hs(26, .bold)).foregroundStyle(HS.text)
            T("\(sets) sets of \(reps) reps")
                .font(.hs(16)).foregroundStyle(HS.textMuted)
            T("+20 points, once a day").font(.hs(14, .semibold)).foregroundStyle(HS.gold)
                .padding(.horizontal, 16).padding(.vertical, 6)
                .background(Capsule().fill(HS.goldButton.opacity(0.15)))
            Spacer()
            GoldButton(title: "Done") { dismiss() }
                .padding(.horizontal, 40)
            Spacer()
        }
    }

    // MARK: Logic

    private func checkCamera() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: cameraGranted = true; showCamera = true; tracker.start(PoseMove.from(routineName))
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in
                DispatchQueue.main.async { cameraGranted = ok; showCamera = ok; if ok { tracker.start(PoseMove.from(routineName)) } }
            }
        default: cameraGranted = false
        }
    }

    /// Starts (or resumes) the coach. Automatic counting stays off: `tracker.counting` only matters if the attorney
    /// ever clears FormCoachMode.autoCountEnabled.
    private func startTimer() {
        let p = paced ?? CoachPacedSet(target: PoseMove.from(routineName).pacedTarget, tempo: tempo, targetReps: max(1, reps - repCount))
        paced = p
        p.resume(Self.nowMs())
        lostPause = false
        running = true
        tracker.counting = FormCoachMode.autoCountEnabled
        coachPhase = p.phase
    }

    private func stopTimer() {
        paced?.pause(Self.nowMs())
        running = false
        tracker.counting = false
        if let p = paced { coachPhase = p.phase }
    }

    private static func nowMs() -> Int64 { Int64(ProcessInfo.processInfo.systemUptime * 1000) }

    private func say(_ line: String) { Task { await GraceVoice.sayOrTone(line, pack: "coach_cues") } }

    /// Before the coach starts it explains itself; paused because nobody was in view, it says how to go on.
    private var coachNote: String? {
        if lostPause && coachPhase == .paused { return "Paused: step back into the picture, then tap Resume." }
        if coachPhase == .idle && checks.isEmpty && repCount == 0 { return "The coach sets the pace and calls each rep. At each hold, the camera checks your position." }
        return nil
    }

    /// Runs the coach's clock: each call is shown, spoken (Grace, or a short tone) and, for a rep, counted.
    private func tickCoach() {
        guard let p = paced else { return }
        let now = Self.nowMs()
        let move = PoseMove.from(routineName)
        for call in p.tick(now) {
            switch call {
            case .getReady(let n): coachWord = "Get ready · \(n)"; CueTone.play()
            case .down: coachWord = move.moveWord
            case .hold: coachWord = "Hold"
            case .rep: coachWord = move.returnWord; manualRep()
            case .paused(let lost): coachWord = ""; lostPause = lost; running = false
            case .setDone: coachWord = "Set complete"; running = false
            }
            if let line = voice?.line(call, now), voiceOn { say(line) }
        }
        checks = p.results
        coachPhase = p.phase
    }

    private func manualRep() {
        if repCount < reps { repCount += 1 }
        tipIndex += 1
        if repCount >= reps { stopTimer() }
    }

    private func removeRep() {
        if repCount > 0 { repCount -= 1 }
    }

    /// Takes the set just saved back off the totals and returns to it with its reps.
    private func undoLastSet() {
        guard let last = lastSetReps, currentSet > 1 else { return }
        let d = UserDefaults.standard
        d.set(max(0, d.integer(forKey: "formCoachSets") - 1), forKey: "formCoachSets")
        d.set(max(0, d.integer(forKey: "formCoachReps") - last), forKey: "formCoachReps")
        currentSet -= 1
        repCount = last
        lastSetReps = nil
        newCoachSet()
    }

    /// A fresh coach for the next set: a new count, no checks yet, the same pace.
    private func newCoachSet() {
        paced = nil; checks = []; coachWord = ""; coachPhase = .idle; lostPause = false
    }

    private func finishSet() {
        guard repCount > 0 else { return }
        stopTimer()
        ActivityLog.shared.add(.workoutSet)
        let d = UserDefaults.standard
        d.set(d.integer(forKey: "formCoachSets") + 1, forKey: "formCoachSets")
        d.set(d.integer(forKey: "formCoachReps") + repCount, forKey: "formCoachReps")
        if currentSet >= sets {
            done = true
        } else {
            lastSetReps = repCount
            currentSet += 1
            repCount = 0
        }
        newCoachSet()
    }
}

/// A simple live camera preview using AVCaptureSession (front camera).
struct CameraPreview: UIViewRepresentable {
    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.start()
        return v
    }
    func updateUIView(_ uiView: PreviewView, context: Context) {}

    class PreviewView: UIView {
        private var session: AVCaptureSession?
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

        func start() {
            let s = AVCaptureSession()
            s.sessionPreset = .medium
            guard let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
                  let input = try? AVCaptureDeviceInput(device: dev) else { return }
            s.addInput(input)
            previewLayer.session = s
            previewLayer.videoGravity = .resizeAspectFill
            session = s
            DispatchQueue.global(qos: .userInitiated).async { s.startRunning() }
        }
    }
}

/// Android's FormCoachExercisePicker: the five exercises the camera can count, with how to set the phone up.
/// Locked behind the Fitness plan like Android (Feature.FORM_COACH).
struct FormCoachPickerView: View {
    struct Exercise: Identifiable { let id: String; let emoji: String; let instructions: String }
    static let exercises = [
        Exercise(id: "Squats", emoji: "🏋️", instructions: "Stand sideways-on to the phone, about 6 feet back, full body in frame."),
        Exercise(id: "Push-ups", emoji: "💪", instructions: "Set the phone low and sideways-on, full body in frame."),
        Exercise(id: "Lunges", emoji: "🦵", instructions: "Stand sideways-on to the phone, about 6 feet back, full body in frame."),
        Exercise(id: "Bicep Curls", emoji: "💪", instructions: "Stand facing the phone slightly sideways, holding a weight (or just your arm), full body in frame."),
        Exercise(id: "Sit-ups", emoji: "🔥", instructions: "Lie down sideways-on to the phone, far enough back that your knees and shoulders are both in frame."),
    ]
    @ObservedObject private var account = AccountStore.shared
    @AppStorage("formCoachSets") private var sets = 0
    @AppStorage("formCoachReps") private var reps = 0
    @State private var paywall = false
    /// The one-time note about coach-paced reps for people who have Form Coach (FormCoachMode.whatChanged).
    @AppStorage(FormCoachMode.whatChangedSeenKey) private var pacedNoteSeen = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    T("📷 CAMERA FORM COACH").font(.hs(11, .semibold)).tracking(1.4).foregroundStyle(HS.peach)
                    T(account.canUse(.formCoach) ? "Pick an exercise" : "See your form in real time").font(.hs(24, .light)).foregroundStyle(HS.text)
                        .accessibilityAddTraits(.isHeader)
                    T("move with mindful form").font(.custom("PlayfairDisplay-Italic", size: 18)).foregroundStyle(HS.peach)
                    if sets > 0 { D("\(sets) \(tr(sets == 1 ? "set" : "sets")) · \(reps) \(tr(reps == 1 ? "rep" : "reps")) \(tr("all-time"))").font(.hs(12)).foregroundStyle(HS.textMuted) }
                }
                if !account.canUse(.formCoach) {
                    GlassCard(warm: true) {
                        VStack(spacing: 12) {
                            Image(systemName: "camera").font(.scaled(40, weight: .light)).foregroundStyle(HS.gold)
                            T("The coach sets the pace and calls each rep, and your phone's camera checks your position at each hold — entirely on your device.")
                                .font(.hs(14)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center)
                            GoldButton(title: "Get the Fitness plan") { paywall = true }
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    if !pacedNoteSeen {
                        // Their saved sets, history and badge progress are untouched and keep counting.
                        GlassCard(warm: true) {
                            VStack(alignment: .leading, spacing: 6) {
                                T(FormCoachMode.whatChangedTitle).font(.hs(16, .bold)).foregroundStyle(HS.text)
                                T(FormCoachMode.whatChanged).font(.hs(13)).foregroundStyle(HS.textSecondary)
                                Button { pacedNoteSeen = true } label: { T("Got it").font(.hs(14, .semibold)).foregroundStyle(HS.gold) }
                                    .buttonStyle(.plain).padding(.top, 4)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    ForEach(Self.exercises) { ex in
                        NavigationLink {
                            FormCoachView(routineName: ex.id, sets: 3, reps: 10)
                        } label: {
                            HStack(spacing: 16) {
                                Text(ex.emoji).font(.scaled(32))
                                VStack(alignment: .leading, spacing: 4) {
                                    T(ex.id).font(.hs(17, .bold)).foregroundStyle(HS.text)
                                    T(ex.instructions).font(.hs(12)).foregroundStyle(HS.textMuted).multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(HS.textMuted)
                            }
                            .padding(18)
                            .background(RoundedRectangle(cornerRadius: 18).fill(HS.cardFill))
                            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(HS.gold.opacity(0.24), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "lock").font(.scaled(13)).foregroundStyle(HS.gold)
                    T("On-device only — every frame is analyzed on your phone and discarded immediately. Nothing is recorded, saved, or uploaded.")
                        .font(.hs(11)).foregroundStyle(HS.textMuted)
                }
                .padding(12)
            }
            .padding(20)
        }
        .background(HSBackground())
        .navigationTitle(tr("Form Coach"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $paywall) { PlansView(feature: .formCoach) }
    }
}
