import Foundation

// Android's Daily Coach (data/DailyCoach.kt). The workout library and the Scripture focus per energy zone are
// extracted to Resources/coach.json (tools/coach_dump.kt, compiled from the Android source), the men's weekly pools
// to Resources/mens.json; the rules below are ported line by line.

struct RoutineStep: Decodable, Hashable {
    let name: String
    let seconds: Int
    let cue: String
    let rest: Bool
    /// The trainer clip key when it's known (program workouts); otherwise it's matched from the name.
    var move: String? = nil

    /// The trainer clip for this step: rests show the calm breath.
    var trainerKey: String? { rest ? "BELLY_BREATH" : (move ?? TrainerClips.key(step: name, rest: false)).map { TrainerClips.sided($0, step: name) } }
    /// A right-side step of a move recorded on the left only plays mirrored.
    var trainerMirrored: Bool { !rest && trainerKey.map { TrainerClips.mirrored(step: name, key: $0) } == true }
}

struct GuidedRoutine: Decodable, Identifiable, Hashable {
    let id, title, kind, summary, equipment, caution, venue: String
    let zones: [String]
    let externalRoute: String?
    let nominalMinutes: Int
    let steps: [RoutineStep]

    var minutes: Int { steps.isEmpty ? nominalMinutes : max(1, (steps.reduce(0) { $0 + $1.seconds } + 30) / 60) }
    func fits(_ z: EnergyZone) -> Bool { zones.contains(z.key) }
    var kindLabel: String {
        ["HIIT": "HIIT", "STRENGTH": "Strength", "CARDIO": "Cardio", "CORE": "Core", "YOGA": "Yoga", "MOBILITY": "Mobility",
         "BALANCE": "Balance", "WALK": "Walk", "RESTORE": "Restore"][kind] ?? kind
    }
    var symbol: String {
        ["HIIT": "flame", "STRENGTH": "dumbbell", "CARDIO": "figure.run", "CORE": "scope", "YOGA": "figure.yoga", "MOBILITY": "figure.flexibility",
         "BALANCE": "figure.stand", "WALK": "figure.walk", "RESTORE": "moon"][kind] ?? "figure.walk"
    }

    // Spoken coaching (getReadyCue / spokenDuration / stepAnnouncement)
    var getReady: String { "Get ready. First up: \(steps.first?.name ?? "")." }
    static let tenSeconds = "Ten seconds."
    static let done = "Workout complete. Well done."
    static func spoken(_ seconds: Int) -> String {
        if seconds == 60 { return "1 minute" }
        if seconds >= 120 && seconds % 60 == 0 { return "\(seconds / 60) minutes" }
        if seconds >= 150 && seconds % 60 == 30 { return "\(seconds / 60) and a half minutes" }
        return "\(seconds) seconds"
    }
    func announcement(_ i: Int) -> String {
        let s = steps[i]
        let next = steps.dropFirst(i + 1).first { !$0.rest }
        if s.rest { return "Rest. \(Self.spoken(s.seconds)).\(next.map { " Next up: \($0.name)." } ?? "")" }
        return "\(s.name). \(Self.spoken(s.seconds)). \(s.cue)"
    }
    var packId: String { "c_\(id)" }

    /// The workout as someone without faith in Fitness gets it (Android DailyCoach.kt forMode): the prayer walk is the
    /// Brisk Mindful Walk, and the three faith lines among the cues are said as their neutral twins (FitnessWords).
    func forMode(faith: Bool) -> GuidedRoutine {
        if faith { return self }
        let twin = FitnessWords.routineTwins[id]
        return GuidedRoutine(id: id, title: twin?.title ?? title, kind: kind, summary: twin?.summary ?? summary, equipment: equipment,
                             caution: caution, venue: venue, zones: zones, externalRoute: externalRoute, nominalMinutes: nominalMinutes,
                             steps: steps.map { RoutineStep(name: $0.name, seconds: $0.seconds, cue: FitnessWords.cue($0.cue, .off),
                                                            rest: $0.rest, move: $0.move) })
    }
}

struct DevotionalFocus: Decodable, Hashable {
    let id, theme, reference, verse, reflection, prayer: String
}

extension EnergyZone {
    var key: String { switch self { case .recover: "RECOVER"; case .low: "LOW"; case .steady: "STEADY"; case .high: "HIGH" } }
    var headline: String {
        switch self {
        case .recover: "Today is for recovery, rest is part of the plan, not a break from it."
        case .low: "Go gentle today, restorative movement and grounding Scripture."
        case .steady: "A steady day, consistent, moderate effort is the win."
        case .high: "High-energy day, go bold in body and in faith."
        }
    }
    /// Every zone draws in gold, the app's one accent (the zone's name and emoji tell them apart).
    var colorHex: UInt32 { HS.goldEdgeHex }
    var down: EnergyZone { EnergyZone(rawValue: rawValue - 1) ?? self }
    var up: EnergyZone { EnergyZone(rawValue: rawValue + 1) ?? self }
}

/// Android's DailyCheckIn: mood, energy, clarity and peace from 1 to 5, last night's sleep, and a line of
/// gratitude (Android's `gratitude: String`, used by Habit Circles' Gratitude Circle to verify a day's check-in —
/// `symptoms`/`rhythm` aren't ported since nothing on iOS reads them yet).
struct CheckIn: Codable, Equatable {
    var date: String
    var mood: Int, energy: Int, clarity: Int, peace: Int
    var sleep: String
    var gratitude: String = ""

    enum CodingKeys: String, CodingKey { case date, mood, energy, clarity, peace, sleep, gratitude }
    init(date: String, mood: Int, energy: Int, clarity: Int, peace: Int, sleep: String, gratitude: String = "") {
        self.date = date; self.mood = mood; self.energy = energy; self.clarity = clarity; self.peace = peace
        self.sleep = sleep; self.gratitude = gratitude
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decode(String.self, forKey: .date)
        mood = try c.decode(Int.self, forKey: .mood)
        energy = try c.decode(Int.self, forKey: .energy)
        clarity = try c.decode(Int.self, forKey: .clarity)
        peace = try c.decode(Int.self, forKey: .peace)
        sleep = try c.decode(String.self, forKey: .sleep)
        // Old saved check-ins predate this field.
        gratitude = try c.decodeIfPresent(String.self, forKey: .gratitude) ?? ""
    }
}

final class CheckInStore: ObservableObject {
    static let shared = CheckInStore()
    @Published private(set) var all: [CheckIn] {
        didSet { SecureStore.set(all, forKey: "checkIns") }
    }
    /// Loaded while the phone was locked (a background start: fg sealed class closed), so `all` is not the saved list.
    private var loadedLocked = false
    private init() {
        // Asked before reading: a class that opens between the read and the check must still count as read locked.
        let readable = SealedDefaults.fgReadable
        if let secure = SecureStore.get([CheckIn].self, forKey: "checkIns") {
            all = secure
        } else {
            // Mood/energy/clarity/peace and a gratitude line are personal; migrate an older plaintext save once.
            let legacy = (UserDefaults.hs.data(forKey: "checkIns")).flatMap { try? JSONDecoder().decode([CheckIn].self, from: $0) } ?? []
            all = legacy
            if !legacy.isEmpty { SecureStore.set(legacy, forKey: "checkIns") }
        }
        loadedLocked = !readable
        NotificationCenter.default.addObserver(forName: .sealedDefaultsDidOpen, object: nil, queue: .main) { [weak self] _ in
            self?.reloadIfLoadedLocked()
        }
    }
    var today: CheckIn? { all.last { $0.date == AppStore.dayKey() } }
    /// Reads the saved list once the fg class opens, before anything changes it.
    private func reloadIfLoadedLocked() {
        guard loadedLocked, SealedDefaults.fgReadable else { return }
        loadedLocked = false
        if let saved = SecureStore.get([CheckIn].self, forKey: "checkIns"), saved != all { all = saved }
    }
    func save(_ c: CheckIn) {
        reloadIfLoadedLocked()
        all.removeAll { $0.date == c.date }
        all.append(c)
        all = Array(all.suffix(120))
        ActivityLog.shared.add(.tracker)
    }
    func erase() { reloadIfLoadedLocked(); all = [] }
}

/// Workouts finished, by day and kind (Android's coachLog), so two hard days don't stack.
final class CoachLog: ObservableObject {
    static let shared = CoachLog()
    @Published private(set) var days: [String: String] { didSet { UserDefaults.hs.set(days, forKey: "coachLog") } }
    /// Every finished workout by day as "KIND:minutes" (Android's coachLog sessions), for Vitality's weekly targets.
    @Published private(set) var sessions: [String: [String]] { didSet { UserDefaults.hs.set(sessions, forKey: "coachSessions") } }
    private init() {
        days = UserDefaults.hs.dictionary(forKey: "coachLog") as? [String: String] ?? [:]
        sessions = UserDefaults.hs.dictionary(forKey: "coachSessions") as? [String: [String]] ?? [:]
    }
    func finished(_ r: GuidedRoutine) {
        let k = AppStore.dayKey()
        days[k] = r.kind
        var all = sessions
        all[k, default: []].append("\(r.kind):\(r.minutes)")
        // Keep about four months.
        if all.count > 120 { for old in all.keys.sorted().prefix(all.count - 120) { all.removeValue(forKey: old) } }
        sessions = all
        ActivityLog.shared.add(.walk)
    }
    var workedOutToday: Bool { days[AppStore.dayKey()] != nil }
    var yesterdayKind: String? { days[AppStore.dayKey(Date().addingTimeInterval(-86_400))] }
    func erase() { days = [:]; sessions = [:] }
}

enum Coach {
    private struct Library: Decodable { let routines: [GuidedRoutine]; let devotionals: [String: [DevotionalFocus]] }
    private static let library: Library? = {
        guard let url = Bundle.main.url(forResource: "coach", withExtension: "json"), let d = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Library.self, from: d)
    }()
    /// Every workout as this person sees it: faith wording in names and cues only when Faith in Fitness is Full.
    static var routines: [GuidedRoutine] { routines(faith: FitnessFaith.faithFull) }
    static func routines(faith: Bool) -> [GuidedRoutine] { (library?.routines ?? []).map { $0.forMode(faith: faith) } }
    static func routine(_ id: String) -> GuidedRoutine? { routines.first { $0.id == id } }

    struct MensPools: Decodable { let move, nourish, mindset: [String] }
    static let mens: [String: MensPools] = {
        guard let url = Bundle.main.url(forResource: "mens", withExtension: "json"), let d = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: MensPools].self, from: d)) ?? [:]
    }()

    struct Plan {
        let zone: EnergyZone
        let reasons: [String]
        let routine: GuidedRoutine?
        let gentler: GuidedRoutine?
        let stronger: GuidedRoutine?
        let devotional: DevotionalFocus?
        let nourish: String
        let needsCheckIn: Bool
        var stepMultiplier: Double { zone.stepMultiplier }
    }

    private static let pain = ["Cramps", "Headache", "Nausea", "Back pain", "Pelvic pain", "Racing heart"]
    private static let tired = ["Tired", "Fatigue", "Poor sleep", "Night sweats", "Hot flashes", "Joint aches", "Brain fog"]

    /// adjustedZone: today's check-in and logged symptoms on top of the rhythm.
    static func adjusted(_ base: EnergyZone, checkIn c: CheckIn?, symptoms: Set<String>) -> (EnergyZone, [String]) {
        var zone = base
        var reasons: [String] = []
        if let c {
            switch c.energy {
            case 1: zone = .recover; reasons.append("You checked in at energy 1/5, today is about recovery.")
            case 2: if zone.rawValue > EnergyZone.low.rawValue { zone = .low; reasons.append("Energy 2/5, your plan is gentler than your rhythm alone suggests.") }
            case 3: if zone.rawValue > EnergyZone.steady.rawValue { zone = .steady; reasons.append("Energy 3/5, steady beats all-out today.") }
            case 5: if zone != .high { zone = zone.up; reasons.append("Energy 5/5, we've turned it up a notch.") }
            default: break
            }
            if c.sleep == "poor" && zone.rawValue > EnergyZone.steady.rawValue { zone = .steady; reasons.append("Poor sleep logged, recovery beats intensity today.") }
            if c.mood <= 2 && zone.rawValue > EnergyZone.steady.rawValue { zone = .steady; reasons.append("Low mood today, moderate movement lifts mood without draining you.") }
        }
        if let s = symptoms.first(where: { sym in pain.contains { sym.contains($0) } }), zone.rawValue > EnergyZone.low.rawValue {
            zone = .low; reasons.append("\(Emoji.strip(s).trimmingCharacters(in: .whitespaces)) logged, swapped to gentler movement.")
        }
        if let s = symptoms.first(where: { sym in tired.contains { sym.contains($0) } }), zone.rawValue > EnergyZone.steady.rawValue {
            zone = .steady; reasons.append("\(Emoji.strip(s).trimmingCharacters(in: .whitespaces)) logged, capped at a steady effort.")
        }
        return (zone, reasons)
    }

    /// Candidates with the age and pregnancy limits applied (WorkoutSafety).
    static func candidates(_ zone: EnergyZone, menstrual: Bool, postMeno: Bool = false) -> [GuidedRoutine] {
        if let w = WorkoutSafety.pregnancyWeek {
            let ids: [String] = switch zone {
            case .high: ["gentle_intervals", "strength_builder"]
            case .steady: ["gentle_intervals", "brisk_prayer_walk", "steady_strength", "strength_builder", "heart_walk"]
            case .low: ["treadmill_walk", "easy_walk", "mobility_reset", "restorative_stretch", "gentle_yoga"]
            case .recover: ["restorative_stretch", "easy_walk", "gentle_yoga"]
            }
            return ids.compactMap(routine).filter { WorkoutSafety.pregnancySafe($0, week: w) && $0.fits(zone) }
        }
        let base = baseCandidates(zone, menstrual: menstrual, postMeno: postMeno)
        guard WorkoutSafety.olderAdult else { return base }
        let balanceDay = WorkoutSafety.isBalanceDay(postMeno: postMeno)
        // After menopause the Vitality week already plans strength and balance: add balance only on balance days.
        let extra: [String]
        if postMeno { extra = balanceDay ? ["balance_drills"] : [] }
        else {
            switch zone {
            case .high: extra = ["strength_builder", "gentle_intervals", "bone_strength"]
            case .steady: extra = ["bone_strength", "balance_drills", "heart_walk"]
            case .low: extra = ["balance_drills"]
            case .recover: extra = []
            }
        }
        var seen = Set<String>()
        let list = (base + extra.compactMap(routine)).filter { seen.insert($0.id).inserted }
            .filter { !WorkoutSafety.highImpactRoutines.contains($0.id) && $0.fits(zone) }
        if balanceDay, let b = list.first(where: { $0.id == "balance_drills" }) { return [b] + list.filter { $0.id != b.id } }
        return list
    }

    /// The candidates before any age or pregnancy limit.
    private static func baseCandidates(_ zone: EnergyZone, menstrual: Bool, postMeno: Bool) -> [GuidedRoutine] {
        if postMeno {
            // DailyCoach.kt: keep the day's planned Vitality focus whenever it fits the zone; otherwise go gentler.
            let fitting = Vitality.focus().routines.compactMap(routine).filter { $0.fits(zone) }
            if !fitting.isEmpty { return fitting }
            let ids: [String] = switch zone {
            case .high, .steady: ["bone_strength", "heart_walk", "balance_drills"]
            case .low: ["balance_drills", "mobility_reset", "gentle_yoga", "easy_walk"]
            case .recover: ["restorative_stretch", "gentle_yoga", "easy_walk"]
            }
            return ids.compactMap(routine)
        }
        let ids: [String]
        switch zone {
        case .high: ids = ["hiit_power", "strength_builder", "tempo_intervals"]
        case .steady: ids = ["strength_builder", "steady_strength", "pilates_core", "brisk_prayer_walk"]
        case .low: ids = menstrual ? ["cramp_relief", "gentle_yoga", "easy_walk"] : ["gentle_yoga", "mobility_reset", "pilates_core", "easy_walk"]
        case .recover: ids = menstrual ? ["cramp_relief", "restorative_stretch", "easy_walk"] : ["restorative_stretch", "gentle_yoga", "easy_walk"]
        }
        return ids.compactMap(routine)
    }

    static func plan(store: AppStore, checkIn: CheckIn? = CheckInStore.shared.today, symptoms: Set<String> = CycleLog.shared.today,
                     yesterdayKind: String? = CoachLog.shared.yesterdayKind, seed: Int = PhasePlan.epochDay) -> Plan {
        let rhythm = Rhythm(store: store)
        let (base, rhythmReason) = rhythm.zone
        let (adjustedZone, adjust0) = adjusted(base, checkIn: checkIn, symptoms: symptoms)
        let menstrual = !rhythm.male && rhythm.phase == .menstrual
        let postMeno = rhythm.postMeno
        // Pregnancy: moderate is the goal (ACOG), so an energetic day stays steady. At 65+, a balance day is a steady one.
        let pregnant = WorkoutSafety.pregnancyWeek != nil
        let balanceDay = WorkoutSafety.isBalanceDay(postMeno: postMeno)
        let zone: EnergyZone = (pregnant || balanceDay) && adjustedZone == .high ? .steady : adjustedZone
        var adjust = adjust0
        if pregnant && adjustedZone == .high { adjust.append(WorkoutSafety.pregnancyEnergyNote) }
        if WorkoutSafety.olderAdult {
            adjust.append(balanceDay && (zone == .steady || zone == .low) ? WorkoutSafety.balanceDayNote : WorkoutSafety.olderNote)
        }
        let cands = candidates(zone, menstrual: menstrual, postMeno: postMeno)
        let rotated = PhasePlan.rotation(cands.map(\.id), cands.count, seed).compactMap(routine)
        let avoid = (yesterdayKind == "HIIT" || yesterdayKind == "STRENGTH") ? yesterdayKind : nil
        // A balance day at 65+ always gets the balance session (it leads the list).
        let pickedRaw = balanceDay && cands.first?.id == "balance_drills" ? cands.first : (rotated.first { $0.kind != avoid } ?? rotated.first)
        let gentlerRaw = zone.down != zone ? candidates(zone.down, menstrual: menstrual, postMeno: postMeno).first { $0.id != pickedRaw?.id } : nil
        // No harder option in pregnancy: moderate effort is the goal.
        let strongerRaw = zone.up != zone && !pregnant ? candidates(zone.up, menstrual: menstrual, postMeno: postMeno).first { $0.id != pickedRaw?.id } : nil
        // In pregnancy every session carries ACOG's signs to stop.
        func safe(_ r: GuidedRoutine?) -> GuidedRoutine? { pregnant ? r.map(WorkoutSafety.withStopSigns) : r }
        let picked = safe(pickedRaw), gentler = safe(gentlerRaw), stronger = safe(strongerRaw)
        let pool = library?.devotionals[zone.key] ?? []
        // Today's word lives in Fitness: a verse and a prayer only at Full; otherwise a plain reflection with one thing
        // to try (Android: reflectionFor(zone).asFocus()), with no reference and no prayer.
        let devotional: DevotionalFocus? = FitnessFaith.faithFull
            ? (pool.isEmpty ? nil : pool[((seed % pool.count) + pool.count) % pool.count])
            : WellnessReflections.pick(zone: zone.key, daySeed: seed).map {
                DevotionalFocus(id: $0.id, theme: $0.theme, reference: "", verse: $0.thought, reflection: $0.reflection, prayer: $0.practice)
            }
        var reasons = [rhythmReason] + adjust
        if checkIn == nil { reasons.append("Check in (10 seconds) and today's plan adapts to how you actually feel.") }
        let nourish: String
        if rhythm.male, let p = mens[rhythm.mens.rawValue] { nourish = PhasePlan.rotation(p.nourish, 1, seed).first ?? "" }
        else if let phase = rhythm.phase, let p = PhasePlan.forPhase(phase, seed: seed) { nourish = p.mealIdea }
        else {
            nourish = switch zone {
            case .high: "Fuel the effort: protein and slow carbs a couple of hours before you train."
            case .steady: "Protein at every meal and plenty of water keep a steady day steady."
            case .low: "Warm, simple food today, soup, eggs, oats. Be kind to your body."
            case .recover: "Hydrate, eat something nourishing, and don't skip meals on a recovery day."
            }
        }
        return Plan(zone: zone, reasons: reasons, routine: picked, gentler: gentler, stronger: stronger, devotional: devotional,
                    nourish: nourish, needsCheckIn: checkIn == nil)
    }
}
