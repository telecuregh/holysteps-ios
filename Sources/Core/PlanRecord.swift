import Foundation

/// Keeps the server's small plan-recovery record fresh (own-backup server, `POST /holysteps/api/recovery/plan-record`).
/// With backups no longer on the server, this record is what lets a new phone bring its plan back with the recovery
/// code (PlanClaim). It carries only the backup keys' lookup and secret (the same proof the plan claim sends), never the
/// code itself, and the server deletes a record nobody refreshed for 400 days.
///
/// Sent when a recovery code is made or changes (sign-up, turning backup on, a new code), after every restore, and
/// otherwise at most once a week (checked at launch and when the app comes back). Never in Teen Mode, never on the
/// main thread's way: a failure (offline, signed out, 429) just waits for the next chance.
enum PlanRecord {
    static let pendingKey = "ownBackup.planRecordPending"
    static let sentAtKey = "ownBackup.planRecordAt"
    static let triedAtKey = "ownBackup.planRecordTriedAt"
    static let lookupKey = "ownBackup.planRecordLookup"
    static let every: TimeInterval = 7 * 86_400
    /// Between failed tries (offline, rate limited, signed out).
    static let retryAfter: TimeInterval = 15 * 60

    // MARK: Rules (pure)

    /// Whether to send now: a new or changed code (or a restore) is waiting, or the last record is a week old (or the
    /// clock moved back past it); a failed try waits a little before the next one.
    static func isDue(teen: Bool, hasCode: Bool, pending: Bool, sentAt: TimeInterval, triedAt: TimeInterval, now: TimeInterval) -> Bool {
        guard !teen, hasCode else { return false }
        if triedAt > sentAt, now >= triedAt, now - triedAt < retryAfter { return false }
        if pending || sentAt <= 0 { return true }
        return now < sentAt || now - sentAt >= every
    }

    enum Result: Equatable { case recorded, gaveUp, later }

    /// What an answer means: 200 recorded; 400 or 404 won't get better by retrying soon (tried again in a week);
    /// anything else (429, 401, 5xx, offline) later.
    static func result(status: Int) -> Result {
        switch status {
        case 200..<300: return .recorded
        case 400, 404, 410: return .gaveUp
        default: return .later
        }
    }

    // MARK: Running

    /// The request itself; tests replace it. Returns the HTTP status, 0 when it couldn't be sent.
    static var send: (_ lookup: String, _ auth: String) async -> Int = post
    static var isTeen: () -> Bool = { TeenProfile.isTeen }
    static var currentCode: () -> String? = { Backup.code }
    private static let lock = NSLock()
    private static var running = false

    /// A code was made or changed, or a backup was restored: send soon.
    static func markChanged(defaults d: UserDefaults = .hs) {
        d.set(true, forKey: pendingKey)
        d.removeObject(forKey: triedAtKey)
    }

    /// markChanged, then try now in the background (never waits for it).
    static func changedSoon() {
        guard !retired else { return }
        markChanged()
        Task.detached(priority: .utility) { _ = await sendIfDue() }
    }

    /// Sends the record if it's due. Off the main thread (the code's keys take a moment to make). Returns what happened,
    /// or nil when nothing was due.
    @discardableResult
    static func sendIfDue(defaults d: UserDefaults = .hs, now: Date = Date()) async -> Result? {
        let t = now.timeIntervalSince1970
        let code = currentCode()
        guard isDue(teen: isTeen(), hasCode: code != nil, pending: d.bool(forKey: pendingKey),
                    sentAt: d.double(forKey: sentAtKey), triedAt: d.double(forKey: triedAtKey), now: t), let code else { return nil }
        lock.lock()
        if running { lock.unlock(); return nil }
        running = true
        lock.unlock()
        defer { lock.lock(); running = false; lock.unlock() }
        let k = Backup.keys(code)
        let r = result(status: await send(k.lookup, k.secret))
        switch r {
        case .recorded, .gaveUp:
            // A code that changed while this ran is still waiting.
            if currentCode() == code { d.removeObject(forKey: pendingKey) }
            d.set(t, forKey: sentAtKey); d.set(k.lookup, forKey: lookupKey); d.removeObject(forKey: triedAtKey)
        case .later:
            d.set(t, forKey: triedAtKey)
        }
        return r
    }

    static let retired = true
    private static func post(_ lookup: String, _ auth: String) async -> Int {
        // Retired (local-only): the server keeps no plan-recovery record. Nothing is sent.
        if Self.retired { return 410 }
        guard let url = URL(string: "\(Backup.api)/recovery/plan-record"),
              let tok = await AccountStore.shared.serverToken() else { return 0 }
        var r = URLRequest(url: url, timeoutInterval: 30); r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        r.httpBody = try? JSONSerialization.data(withJSONObject: ["lookup": lookup, "auth": auth])
        guard let (_, resp) = try? await URLSession.shared.data(for: r) else { return 0 }
        return (resp as? HTTPURLResponse)?.statusCode ?? 0
    }
}
