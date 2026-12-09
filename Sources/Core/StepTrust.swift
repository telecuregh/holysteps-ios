import Foundation

/// This account's daily step allowance for leagues and group missions, worked out exactly as firestore.rules'
/// stepAllowance/stepsFit do (Android's StepTrust.kt; HolySteps-admin trustCore.ts):
///
///   - The open allowance, for an account the server knows nothing current about: 35,000 a day until
///     15 December 2026 (00:00 UTC), 15,000 after.
///   - The server's own number for the account (trust/{uid}, refreshed by TrustReporter): used while it is current
///     (a week) for a phone that signs its totals with the server's key, and for an iPhone record (the rules honor an
///     iPhone record without a signature while the server vouches for iPhones). A lower number always counts.
///
/// A total is never sent above what the rules accept (allowance × days since the start, today and a day for time
/// zones included), so a big week lowers what is sent instead of the whole write being refused, and people who walk
/// more than 15,000 steps a day keep counting in full after 15 December once the server has their report.
enum StepTrust {
    static let full = 35_000
    static let limited = 15_000
    /// 15 December 2026, 00:00 UTC (trustCore.ts GRACE_END_MS, firestore.rules timestamp.date(2026, 12, 15)).
    static let graceEndMs: Int64 = 1_797_292_800_000
    /// The server keeps an answer current for 7 days (VOUCH_TTL_MS); half a day less here, for clocks and delays.
    static let freshMs: Int64 = 7 * 86_400_000 - 12 * 3_600_000
    /// A week's total holds at most this many days' worth; a mission, in effect no limit (the rules' numbers).
    static let weekDays = 8
    static let missionDays = 100_000

    /// What the rules allow an account they know nothing current about.
    static func openAllowance(nowMs: Int64) -> Int { nowMs < graceEndMs ? full : limited }

    /// The allowance a write gets. [stored]: the server's last number (nil: none yet). [fresh]: that answer is under
    /// a week old. [signed]: the write carries a signature with the server's key. [iosRecord]: the server's record
    /// for this account is an iPhone one (the rules give a current iPhone record its number without a signature).
    static func allowance(stored: Int?, fresh: Bool, signed: Bool, iosRecord: Bool, nowMs: Int64) -> Int {
        let open = openAllowance(nowMs: nowMs)
        guard let stored else { return open }
        let cap = min(max(stored, 0), full)
        return fresh && (signed || iosRecord) ? cap : min(cap, open)
    }

    /// The most steps a total counted since [startYmd] (yyyy-MM-dd, read as UTC midnight) may hold now: the rules'
    /// stepsFit (allowance × min(days since + 2, maxDays); nothing for a start more than 15 hours ahead).
    static func room(allowance: Int, startYmd: String, maxDays: Int, nowMs: Int64) -> Int {
        guard let start = utcMidnightMs(startYmd) else { return 0 }
        let since = nowMs - start
        if since <= -54_000_000 { return 0 }
        let days: Int64 = since < 0 ? -1 : since / 86_400_000
        let n = min(days + 2, Int64(maxDays))
        return Int(min(Int64(max(allowance, 0)) * max(n, 0), Int64(Int32.max)))
    }

    /// [steps] lowered to what the rules accept.
    static func clip(_ steps: Int, allowance: Int, startYmd: String, maxDays: Int, nowMs: Int64) -> Int {
        min(max(steps, 0), room(allowance: allowance, startYmd: startYmd, maxDays: maxDays, nowMs: nowMs))
    }

    static func utcMidnightMs(_ ymd: String) -> Int64? {
        let p = ymd.split(separator: "-")
        guard ymd.count == 10, p.count == 3, let y = Int(p[0]), let m = Int(p[1]), let d = Int(p[2]),
              (1...12).contains(m), (1...31).contains(d) else { return nil }
        var c = DateComponents(); c.year = y; c.month = m; c.day = d
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        guard let date = cal.date(from: c) else { return nil }
        return Int64((date.timeIntervalSince1970 * 1000).rounded())
    }

    /// What the rules sign over (firestore.rules leagueRowFits / missionSteps): the ids and numbers of one write.
    static func leaguePayload(leagueId: String, steps: Int, workouts: Int) -> String { "\(leagueId):\(steps):\(workouts)" }
    static func missionPayload(groupId: String, start: String, steps: Int) -> String { "\(groupId):\(start):\(steps)" }

    /// The last eight finished-or-current days for the server's report: [steps that count, of them on recorded GPS
    /// walks]. Steps typed in by hand are left out, as Android does.
    static func reportDays(stepsByDay: [String: Int], manualByDay: [String: Int], walkStepsByDay: [String: Int],
                           days: [String]) -> [String: [Int]] {
        var out: [String: [Int]] = [:]
        for d in days.suffix(8) {
            let credited = max(0, (stepsByDay[d] ?? 0) - (manualByDay[d] ?? 0))
            let verified = min(credited, max(0, walkStepsByDay[d] ?? 0))
            if credited > 0 || verified > 0 { out[d] = [credited, verified] }
        }
        return out
    }

    /// Subpoena-free (Dec 9 2026, same as Android's TrustDays.unverifiedDaily): the trust report carries one number
    /// instead of a day-by-day step history. Over the last seven finished days (before [today]), the average steps a
    /// day that no recorded GPS walk backs up, rounded to the nearest 1,000; nil with under five finished days (as the
    /// server's trustCore.ts unverifiedDaily). No dates and no daily totals leave the phone.
    static func unverifiedDaily(_ summary: [String: [Int]], today: String) -> Int? {
        let done = summary.filter { $0.key < today && $0.value.count == 2 }.sorted { $0.key > $1.key }.prefix(7)
        guard done.count >= 5 else { return nil }
        let avg = done.reduce(0) { $0 + max(0, $1.value[0] - $1.value[1]) } / done.count
        return ((avg + 500) / 1000) * 1000
    }
}

/// Who needs step totals or prayer streaks to leave the phone at all (FIXPLAN S15): only someone in a league or a
/// group that shows them. Everyone else's stay on the phone.
enum StepSharing {
    static func needed(leagueOptIn: Bool, inGroup: Bool) -> Bool { leagueOptIn || inGroup }
}

/// The separate health-data consent (Washington's My Health My Data Act; the consent screen promises it): a group's
/// weekly numbers (days of prayer, acts of service, devotionals, quiz score) and steps toward its walking goal leave
/// the phone only after the person says yes on the group screen; joining a league is its own yes for the league.
/// [stored]: the saved choice (nil: not asked yet). Only an explicit yes shares.
enum ShareConsent {
    static let groupsKey = "consent.groupNumbers"
    static func groupsAllowed(stored: Bool?) -> Bool { stored == true }
}

/// League names (owner decision D4): leagues are opt-in, and people show as an automatic nickname such as
/// "Walker 4821" unless they choose to show their own name.
enum LeagueNames {
    static let prefix = "Walker "

    /// The nickname for a four-digit number (drawn once and kept on the phone).
    static func nickname(_ n: Int) -> String { prefix + String(format: "%04d", min(max(n, 0), 9999)) }

    /// What goes in the league row: the nickname, or the person's own name when they chose it and it passes the
    /// content filter ([clean]).
    static func shown(showName: Bool, name: String, nickname: String, clean: Bool) -> String {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return showName && !n.isEmpty && clean ? String(n.prefix(100)) : nickname
    }

    /// An automatic nickname from any phone, so it can be shown in the reader's language ("Caminante 4821").
    static func isNickname(_ s: String) -> Bool { s.range(of: "^Walker [0-9]{4}$", options: .regularExpression) != nil }
}
