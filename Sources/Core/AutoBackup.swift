import Foundation
import UIKit
import CryptoKit
import BackgroundTasks

/// Backup runs by itself (Android's Backup.kt does the same): while it's on (this phone holds the recovery code, the
/// person hasn't turned it off and chose a folder for the backup file), HolySteps backs up about every hour while the
/// app is used: when it opens or comes back, each time it goes to the background, and from an hourly background
/// refresh (BackupSchedule). The backup is a file in the person's own folder (OwnBackup.swift), never the server. Nothing is sent when nothing
/// changed since the last backup with this code; the time of the last backup still moves on.
///
/// Never stuck: one backup at a time (a second one waits for it and shares its result), and each one ends within
/// about 90 seconds with success or a clear error.
extension Backup {
    /// About every hour.
    static let autoEvery: TimeInterval = 60 * 60
    /// iOS starts the hourly refresh when it chooses, and the last backup's time is set a moment after it starts:
    /// a few minutes short of the hour still counts as an hour.
    static let autoGrace: TimeInterval = 5 * 60
    /// The most one backup may take, start to end.
    static let deadline: TimeInterval = 90
    static let offlineMessage = "Couldn't reach HolySteps. Check your connection and try again."
    /// What the last successful backup sent (fingerprint(lookup:contentHash:)). Never itself in a backup (isDeviceKey).
    static let hashKey = "lastBackupHash"
    /// The person turned backup off on this phone ("Turn off"): nothing starts it again by itself.
    static let offKey = "backupOffByChoice"

    static var offByChoice: Bool { UserDefaults.hs.bool(forKey: offKey) }

    // MARK: Rules (pure)

    /// Whether an automatic backup is due: never backed up, an hour gone by, or the clock moved back past it.
    static func isDue(lastAt: TimeInterval, now: TimeInterval) -> Bool {
        if lastAt <= 0 { return true }
        let elapsed = now - lastAt
        return elapsed < -autoGrace || elapsed >= autoEvery - autoGrace
    }

    /// Whether to back up by itself now: backup is on (a code is here and it wasn't turned off), there's a folder to
    /// write the backup file to (OwnBackup), and it's due. [leaving]: the app is going to the background, when a
    /// backup is written whenever something changed, not only once an hour (OWN-BACKUP-CONTRACT 1).
    static func shouldAutoBackUp(hasCode: Bool, offByChoice: Bool, lastAt: TimeInterval, now: TimeInterval,
                                 hasFolder: Bool = true, leaving: Bool = false) -> Bool {
        hasCode && !offByChoice && hasFolder && (leaving || isDue(lastAt: lastAt, now: now))
    }

    /// Send it unless it's exactly what the last successful backup with this code sent. A tap ([force]) always sends.
    static func shouldUpload(stored: String?, current: String, force: Bool) -> Bool {
        force || stored != current
    }

    /// What was sent and where: the same data under another recovery code is a different backup.
    static func fingerprint(lookup: String, contentHash: String) -> String {
        hex(SHA256.hash(data: Data("\(lookup)|\(contentHash)".utf8)))
    }

    /// A hash of a snapshot's content (snapshotBody), leaving out when it was made ("createdAt"). Dictionaries are
    /// read in key order, so the same data always gives the same hash.
    static func contentHash(_ body: [String: Any]) -> String {
        var b = body
        b.removeValue(forKey: "createdAt")
        b.removeValue(forKey: "cycleSealed")   // sealed with a fresh nonce each time; "cycleTag" stands for its content
        var c = CanonicalHash()
        c.add(b)
        return hex(c.hash.finalize())
    }

    /// The problem in words. Anything on the way to the server says so plainly.
    static func failureMessage(_ error: Error) -> String {
        if error is URLError || (error as NSError).domain == NSURLErrorDomain { return offlineMessage }
        if let f = error as? Failure, case .message(let m) = f { return m }
        return error.localizedDescription
    }

    private static func hex<D: Sequence>(_ bytes: D) -> String where D.Element == UInt8 {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// [task]'s value, or [otherwise] if [seconds] pass first (the task is then cancelled). Never waits longer, even
    /// for work that doesn't stop when it's cancelled.
    static func value<T: Sendable>(of task: Task<T, Never>, within seconds: TimeInterval, otherwise: T) async -> T {
        let once = OnceContinuation<T>()
        return await withCheckedContinuation { (cont: CheckedContinuation<T, Never>) in
            once.arm(cont)
            let timer = Task {
                try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
                once.resume(otherwise) { task.cancel() }
            }
            Task {
                let v = await task.value
                once.resume(v) { timer.cancel() }
            }
        }
    }
}

/// Feeds any property-list value into SHA-256 the same way every time (sorted keys, typed and length-prefixed parts).
private struct CanonicalHash {
    var hash = SHA256()

    mutating func put(_ tag: String, _ bytes: Data) {
        hash.update(data: Data("\(tag)\(bytes.count):".utf8))
        hash.update(data: bytes)
    }

    mutating func add(_ value: Any) {
        switch value {
        case let d as [String: Any]:
            put("d", Data(String(d.count).utf8))
            for k in d.keys.sorted() {
                put("k", Data(k.utf8))
                if let v = d[k] { add(v) }
            }
        case let a as [Any]:
            put("a", Data(String(a.count).utf8))
            for v in a { add(v) }
        case let s as String:
            put("s", Data(s.utf8))
        case let b as Data:
            put("b", b)
        case let t as Date:
            put("t", Data(String(t.timeIntervalSince1970).utf8))
        case let n as NSNumber:
            put("n", Data(n.stringValue.utf8))
        default:
            put("?", Data(String(describing: value).utf8))
        }
    }
}

/// Resumes a continuation once, whichever side gets there first.
private final class OnceContinuation<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var cont: CheckedContinuation<T, Never>?

    func arm(_ c: CheckedContinuation<T, Never>) {
        lock.lock(); cont = c; lock.unlock()
    }

    /// Runs [first] and resumes with [value] if nothing resumed yet.
    func resume(_ value: T, first: () -> Void) {
        lock.lock()
        let c = cont
        cont = nil
        lock.unlock()
        guard let c else { return }
        first()
        c.resume(returning: value)
    }
}

/// The one place backups run, so two never run at once and the screens see the same state ("Backing up…", the last
/// backup's time, or its problem).
@MainActor
final class BackupRunner: ObservableObject {
    static let shared = BackupRunner()

    @Published private(set) var running = false
    @Published private(set) var lastAt: TimeInterval = UserDefaults.hs.double(forKey: "lastBackupAt")
    @Published private(set) var error: String? = UserDefaults.hs.string(forKey: "lastBackupError")

    /// The backup on its way, and the recovery code it's for.
    private var current: (code: String, task: Task<Bool, Never>)?
    private var worker: Task<Backup.Outcome, Never>?

    /// Backs up now. While one is running for the same code, waits for it and returns its result; one for another
    /// code (the code just changed) ends first, then this one runs. True when this phone's data is in the backup.
    func run(force: Bool = true) async -> Bool {
        while let c = current {
            if c.code == Backup.code { return await c.task.value }
            _ = await c.task.value
        }
        guard let code = Backup.code else { reload(); return false }
        let task: Task<Bool, Never> = Task {
            let ok = await self.perform(code: code, force: force)
            if ok { UsageEvents.step("first_backup") }
            self.current = nil
            self.running = false
            return ok
        }
        current = (code, task)
        running = true
        return await task.value
    }

    /// Backs up if it's due (AutoBackup's rules), and waits for it. For the background refresh.
    func runIfDue() async -> Bool {
        guard current == nil else { return await run(force: false) }
        guard Backup.shouldAutoBackUp(hasCode: Backup.code != nil, offByChoice: Backup.offByChoice,
                                      lastAt: UserDefaults.hs.double(forKey: "lastBackupAt"),
                                      now: Date().timeIntervalSince1970, hasFolder: OwnBackup.hasFolder || Account.status.signedIn) else { return true }
        return await run(force: false)
    }

    /// When the app opens, comes back or goes to the background: backs up if it's due (going to the background
    /// [leaving]: whenever something changed), asking iOS for the time to finish if the app is leaving the screen.
    func autoIfDue(leaving: Bool = false) {
        guard current == nil,
              Backup.shouldAutoBackUp(hasCode: Backup.code != nil, offByChoice: Backup.offByChoice,
                                      lastAt: UserDefaults.hs.double(forKey: "lastBackupAt"),
                                      now: Date().timeIntervalSince1970, hasFolder: OwnBackup.hasFolder || Account.status.signedIn, leaving: leaving) else { return }
        let time = BackgroundTime(name: "HolySteps backup") { BackupRunner.shared.cancel() }
        Task {
            _ = await self.run(force: false)
            time.end()
            BackupSchedule.schedule()
        }
    }

    /// Waits until no backup is on its way (turning backup off and restoring must not overlap one).
    func settle() async {
        while let c = current { _ = await c.task.value }
    }

    /// Stops the backup on its way (iOS is ending the app's background time). It ends as cancelled, without an error.
    func cancel() { worker?.cancel() }

    func reload() {
        lastAt = UserDefaults.hs.double(forKey: "lastBackupAt")
        error = UserDefaults.hs.string(forKey: "lastBackupError")
    }

    /// "Backing up…", "Last backup: …" or "Not backed up yet", in the app's language.
    static func statusLine(running: Bool, lastAt: TimeInterval) -> String {
        if running { return tr("Backing up…") }
        guard lastAt > 0 else { return tr("Not backed up yet") }
        let when = Date(timeIntervalSince1970: lastAt).formatted(date: .abbreviated, time: .shortened)
        return tr("Last backup: \(when)")
    }

    private func perform(code: String, force: Bool) async -> Bool {
        // The screen is locked: walks, the baby log and the zones can't be read now. Wait quietly for the next one
        // rather than upload a snapshot without them (BackupGuard).
        guard UIApplication.shared.isProtectedDataAvailable else { return record(.cancelled, code: code) }
        let stored = UserDefaults.hs.string(forKey: Backup.hashKey)
        let w = Task.detached(priority: force ? .userInitiated : .utility) {
            await Backup.upload(code: code, stored: stored, force: force)
        }
        worker = w
        let outcome = await Backup.value(of: w, within: Backup.deadline, otherwise: .failed(Backup.offlineMessage))
        worker = nil
        return record(outcome, code: code)
    }

    private func record(_ outcome: Backup.Outcome, code: String) -> Bool {
        let d = UserDefaults.hs
        var ok = false
        switch outcome {
        case .uploaded(let fp), .unchanged(let fp):
            ok = true
            // The code changed while this ran: it says nothing about the backup with the new code.
            if Backup.code == code {
                d.set(Date().timeIntervalSince1970, forKey: "lastBackupAt")
                d.removeObject(forKey: "lastBackupError")
                d.set(fp, forKey: Backup.hashKey)
            }
        case .failed(let message):
            d.set(message, forKey: "lastBackupError")
        case .cancelled:
            break
        }
        reload()
        return ok
    }
}

/// A little time from iOS to finish a backup after the app leaves the screen (beginBackgroundTask).
@MainActor
private final class BackgroundTime {
    private var id: UIBackgroundTaskIdentifier = .invalid

    init(name: String, onExpire: @escaping @MainActor @Sendable () -> Void) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated {
                onExpire()
                self?.end()
            }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// The hourly background refresh (BGAppRefreshTask, registered at launch like DailyCheck): it backs up if it's due
/// and asks for the next one an hour later. iOS decides when it really runs (battery, how the phone is used), so the
/// backups when the app opens and leaves the screen do most of the work; this covers the hours it isn't opened.
enum BackupSchedule {
    static let identifier = "com.holysteps.app.backup"

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            let done = BackgroundTaskDone(task)
            task.expirationHandler = {
                Task { @MainActor in BackupRunner.shared.cancel() }
                schedule()
                done.complete(false)
            }
            Task { @MainActor in
                let ok = await BackupRunner.shared.runIfDue()
                schedule()
                done.complete(ok)
            }
        }
    }

    /// The next refresh an hour from now, while backup is on.
    static func schedule() {
        guard Backup.code != nil, !Backup.offByChoice else { cancel(); return }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: Backup.autoEvery)
        try? BGTaskScheduler.shared.submit(request)
    }

    static func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
    }
}

/// Tells iOS a background task is done exactly once (it may expire while the backup is still finishing).
private final class BackgroundTaskDone: @unchecked Sendable {
    private let task: BGTask
    private let lock = NSLock()
    private var done = false

    init(_ task: BGTask) { self.task = task }

    func complete(_ success: Bool) {
        lock.lock()
        let first = !done
        done = true
        lock.unlock()
        if first { task.setTaskCompleted(success: success) }
    }
}
