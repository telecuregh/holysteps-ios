import Foundation

/// Patent design-around P2 (owner rule: never use someone's patent). Nike's streak-reward family (US 9,375,608;
/// 11,735,308; 11,749,395; 11,798,673, in force to about 2030-2031) claims a reward or a streak achievement
/// notification when an athletic activity goal is met for a set number of periods. So the walking (step-goal) streak is
/// a plain counter: no milestone line, badge or celebration when it reaches a number of days, and a step challenge
/// earns its points day by day (each check-in), never as a bonus for finishing. Prayer, practice and check-in streaks
/// are not athletic activity and keep their milestones (audit report 11 §3.2). Same rules as Android's StreakRewards.
///
/// What people already earned stays earned (owner rule: no change may take anything from a current user): the first
/// time this version opens, the phone notes the walking-streak badges already showing and the step challenges already
/// finished, and those keep showing and counting (LegacyStreakBadges). Pure Foundation, unit tested.
enum StreakRewards {
    /// Whether finishing a challenge of this kind counts toward the "Challenges Won" badges. Never for steps.
    static func finishingCounts(_ kind: String) -> Bool { kind != "steps" }
}

enum LegacyStreakBadges {
    struct Snapshot: Codable, Equatable {
        var walk7 = false
        var walk30 = false
        /// Step challenges already finished before the change (their ids).
        var stepsFinished: Set<String> = []
    }

    static let key = "patentP2LegacyBadges"

    /// Pure: what to keep, from the longest run of walking days and the step challenges finished at that moment.
    static func take(walkRun: Int, finishedStepIds: Set<String>) -> Snapshot {
        Snapshot(walk7: walkRun >= 7, walk30: walkRun >= 30, stepsFinished: finishedStepIds)
    }

    /// "Challenges Won": every finished challenge except steps, plus step challenges finished before the change.
    static func won(_ finished: [(id: String, kind: String)], _ s: Snapshot) -> Int {
        finished.filter { StreakRewards.finishingCounts($0.kind) || s.stepsFinished.contains($0.id) }.count
    }

    static func load(_ d: UserDefaults = .standard) -> Snapshot {
        guard let data = d.data(forKey: key), let s = try? JSONDecoder().decode(Snapshot.self, from: data) else { return Snapshot() }
        return s
    }

    /// Saves [make]'s snapshot the first time only; later calls change nothing.
    static func saveOnce(_ d: UserDefaults = .standard, _ make: () -> Snapshot) {
        guard d.data(forKey: key) == nil, let data = try? JSONEncoder().encode(make()) else { return }
        d.set(data, forKey: key)
    }
}
