import Foundation

/// How Form Coach counts reps (Android's data/CoachPacedReps.kt).
///
/// Patent design-around P1 (owner rule: never use someone's patent). Kaia Health's US 11,282,298 and 11,328,534 (now
/// Sword Health, in force to about 2038) claim a camera and a neural network that find body points, track a joint
/// angle, detect from that angle alone when each rep starts and ends, and judge each rep (audit report 11 §3.4). Form
/// Coach used to do that (PoseTracker.track). It now uses coach-paced reps (CoachPacedSet): the coach sets the tempo
/// and calls every rep, and the camera only checks the body's position at each call.
enum FormCoachMode {
    /// Automatic camera rep counting (PoseTracker.track, and Android's FormCoachAnalyzer state machine). OFF, and
    /// nothing in the app can turn it on: PENDING ATTORNEY REVIEW of Kaia/Sword US 11,282,298 and 11,328,534. The old
    /// code is kept so the feature isn't lost; switching it back on needs a patent attorney's written OK first.
    static let autoCountEnabled = false

    /// The one-time note for people who already had Form Coach when reps became coach-paced.
    static let whatChangedTitle = "What changed in Form Coach"
    static let whatChanged = "Form Coach now paces your reps. The coach sets the tempo and calls each rep, and at each hold the camera checks your position. Your past sets and badges are all still here."
    static let whatChangedSeenKey = "formCoachPacedNoteSeen"
}

/// Coach-paced reps: one set of Form Coach (same rules and timing as Android).
///
/// The coach calls every rep: the move ("Go down."), "Hold." at the bottom, and the rep's number as it is time to come
/// back up. A rep is counted because the coach called it, never because the camera saw a movement: nothing here works
/// out when a rep starts or ends from the body's motion, and there is no minimum rep time (the tempo sets the speed).
/// At each "Hold." the camera answers one question, over a short window at that moment: is the body in the target
/// position now? The called rep gets a pass, a try-again, or "not seen". Two holds in a row with nobody in the picture
/// pause the coach until the person taps Resume. Pure Foundation, driven by `tick` with a clock in milliseconds.
final class CoachPacedSet {
    enum Tempo: CaseIterable {
        case steady, slow
        var label: String { self == .steady ? "Steady pace" : "Slow pace" }
        var downMs: Int64 { self == .steady ? 2_000 : 3_000 }
        var holdMs: Int64 { self == .steady ? 1_000 : 1_500 }
        var upMs: Int64 { self == .steady ? 1_500 : 2_000 }
        var repMs: Int64 { downMs + holdMs + upMs }
    }

    enum Check: Equatable { case pass, tryAgain, notSeen }
    enum Phase: Equatable { case idle, getReady, down, hold, up, paused, done }

    /// What the coach does now: show it, say it, and for `.rep` count it.
    enum Call: Equatable {
        case getReady(Int)
        case down(Int)
        case hold(Int)
        case rep(Int, Check)
        case paused(lost: Bool)
        case setDone
    }

    /// The position each move is checked against: in position when the value is at or below `threshold` (an angle),
    /// or at or above it when `atOrAbove` (arms raised).
    struct Target: Equatable {
        let threshold: Double
        var atOrAbove = false
        func reached(_ v: Double) -> Bool { atOrAbove ? v >= threshold : v <= threshold }
    }

    static let getReadySeconds = 3
    /// The check looks at the body from this long after "Hold." until the hold ends.
    static let checkSettleMs: Int64 = 300
    /// Holds in a row with nobody in the picture before the coach pauses itself.
    static let lostChecks = 2

    let target: Target
    let tempo: Tempo
    private(set) var targetReps: Int?
    private(set) var phase: Phase = .idle
    private(set) var rep = 0
    private(set) var calledReps = 0
    private(set) var results: [Check] = []
    var passes: Int { results.filter { $0 == .pass }.count }
    var running: Bool { [.getReady, .down, .hold, .up].contains(phase) }

    private var elapsed: Int64 = 0
    private var lastNow: Int64 = 0
    private var nextAt: Int64 = 0
    private var readyLeft = 0
    private var holdStartedAt: Int64 = 0
    private var window: [(seen: Bool, value: Double?)] = []
    private var notSeenInARow = 0

    init(target: Target, tempo: Tempo = .steady, targetReps: Int? = 10) {
        self.target = target; self.tempo = tempo; self.targetReps = targetReps
    }

    /// Starts the set (or starts again after Resume): a short countdown, then the next rep.
    func start(_ nowMs: Int64) {
        guard phase != .done else { return }
        lastNow = nowMs
        phase = .getReady
        readyLeft = Self.getReadySeconds
        nextAt = elapsed
        window = []
        notSeenInARow = 0
    }

    /// Pauses the coach. A rep that was under way is called again from the start after Resume.
    func pause(_ nowMs: Int64) {
        guard running else { return }
        elapsed += max(0, nowMs - lastNow)
        lastNow = nowMs
        phase = .paused
        window = []
    }

    func resume(_ nowMs: Int64) { if phase == .paused || phase == .idle { start(nowMs) } }

    /// After the set's last rep: keep the coach calling with no end (until the set is ended).
    func keepGoing(_ nowMs: Int64) {
        guard phase == .done else { return }
        targetReps = nil
        phase = .paused
        start(nowMs)
    }

    /// A camera reading at `nowMs`: whether the body is in view and the key value. Kept only inside a hold's window.
    func onReading(seen: Bool, value: Double?, _ nowMs: Int64) {
        guard phase == .hold else { return }
        let at = elapsed + max(0, nowMs - lastNow)
        if at >= holdStartedAt + Self.checkSettleMs && at < holdStartedAt + tempo.holdMs { window.append((seen, value)) }
    }

    /// Moves the coach's clock to `nowMs` and returns what to call now, in order (usually nothing).
    func tick(_ nowMs: Int64) -> [Call] {
        var out: [Call] = []
        if running { elapsed += max(0, nowMs - lastNow) }
        lastNow = nowMs
        var guardCount = 0
        while running && elapsed >= nextAt && guardCount < 1_000 { guardCount += 1; advance(&out) }
        return out
    }

    private func advance(_ out: inout [Call]) {
        switch phase {
        case .getReady:
            if readyLeft > 0 { out.append(.getReady(readyLeft)); readyLeft -= 1; nextAt += 1_000 } else { beginRep(&out) }
        case .down:
            phase = .hold
            holdStartedAt = nextAt
            window = []
            out.append(.hold(rep))
            nextAt += tempo.holdMs
        case .hold:
            let check = judge(window)
            window = []
            calledReps += 1
            results.append(check)
            out.append(.rep(rep, check))
            notSeenInARow = check == .notSeen ? notSeenInARow + 1 : 0
            if notSeenInARow >= Self.lostChecks { phase = .paused; out.append(.paused(lost: true)) }
            else if let goal = targetReps, calledReps >= goal { phase = .done; out.append(.setDone) }
            else { phase = .up; nextAt += tempo.upMs }
        case .up:
            beginRep(&out)
        default:
            break
        }
    }

    private func beginRep(_ out: inout [Call]) {
        rep = calledReps + 1
        phase = .down
        out.append(.down(rep))
        nextAt += tempo.downMs
    }

    /// The one question asked at a hold: was the body in the target position during the short check window?
    func judge(_ seen: [(seen: Bool, value: Double?)]) -> Check {
        let values = seen.filter(\.seen).compactMap(\.value).sorted()
        guard !values.isEmpty else { return .notSeen }
        return target.reached(values[values.count / 2]) ? .pass : .tryAgain
    }

    // MARK: What the coach says (Grace's coaching pack, "coach_cues"; the countdown is a tone, not words)

    static let holdLine = "Hold."
    static let setDoneLine = "Set complete. Nice work."
    static let lostLine = "I can't see you. Step back so your whole body is in the picture."
    static let readyLine = "I can see you. Start when you're ready."

    /// "7" → "seven", "24" → "twenty four", 100 and up stay as digits (Android's TrainingCues.spokenNumber).
    static func spokenNumber(_ n: Int) -> String {
        let ones = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
                    "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty"]
        let tens = [2: "twenty", 3: "thirty", 4: "forty", 5: "fifty", 6: "sixty", 7: "seventy", 8: "eighty", 9: "ninety"]
        if n < 0 || n >= 100 { return String(n) }
        if n < ones.count { return ones[n] }
        let t = tens[n / 10]!
        return n % 10 == 0 ? t : t + " " + ones[n % 10]
    }

    /// The rep's number as the coach calls it, with the short correction Form Coach always used for a try-again
    /// (`correction`, or none), and a word of encouragement every fifth rep: lines Grace already recorded.
    static func repLine(_ rep: Int, _ check: Check, correction: String?) -> String {
        var line = spokenNumber(rep) + "."
        if rep % 5 == 0 { line += check == .pass ? " Nice work." : " Keep going." }
        else if check == .tryAgain, let c = correction { line += " " + c }
        return line
    }
}

/// Decides what the coach says for each call, with a correction never twice within 12 seconds (Android's PacedVoice).
final class PacedVoice {
    static let correctionGapMs: Int64 = 12_000
    let move: String
    let correction: String?
    private var lastCorrectionAt: Int64?
    private var readySaid = false

    init(move: String, correction: String?) { self.move = move; self.correction = correction }

    func line(_ call: CoachPacedSet.Call, _ nowMs: Int64) -> String? {
        switch call {
        case .getReady: return nil
        case .down: return move + "."
        case .hold: return CoachPacedSet.holdLine
        case .rep(let n, let check):
            let canCorrect = lastCorrectionAt.map { nowMs - $0 >= Self.correctionGapMs } ?? true
            let useCorrection = check == .tryAgain && n % 5 != 0 && canCorrect
            if useCorrection { lastCorrectionAt = nowMs }
            return CoachPacedSet.repLine(n, check, correction: useCorrection ? correction : nil)
        case .paused(let lost): return lost ? CoachPacedSet.lostLine : nil
        case .setDone: return CoachPacedSet.setDoneLine
        }
    }

    /// Before the set: "I can see you…" once, the first time someone is in the picture.
    func onSeen(_ seen: Bool) -> String? {
        guard seen, !readySaid else { return nil }
        readySaid = true
        return CoachPacedSet.readyLine
    }
}
