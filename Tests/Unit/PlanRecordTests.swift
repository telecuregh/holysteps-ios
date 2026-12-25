import XCTest
@testable import HolySteps

/// When the plan-recovery record is sent (PlanRecord.swift): a new code, every restore, otherwise at most weekly;
/// never in Teen Mode; a failure waits and tries again.
final class PlanRecordTests: XCTestCase {
    private var suite = ""
    private var d: UserDefaults!
    private var sent: [(String, String)] = []
    private var status = 200
    private var teen = false
    private var code: String? = Backup.newCode()
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 86_400

    private var savedSend: ((String, String) async -> Int)!
    private var savedTeen: (() -> Bool)!
    private var savedCode: (() -> String?)!

    override func setUp() {
        suite = "plan-record-\(UUID().uuidString)"
        d = UserDefaults(suiteName: suite)
        savedSend = PlanRecord.send; savedTeen = PlanRecord.isTeen; savedCode = PlanRecord.currentCode
        PlanRecord.send = { [unowned self] l, a in self.sent.append((l, a)); return self.status }
        PlanRecord.isTeen = { [unowned self] in self.teen }
        PlanRecord.currentCode = { [unowned self] in self.code }
    }

    override func tearDown() {
        PlanRecord.send = savedSend; PlanRecord.isTeen = savedTeen; PlanRecord.currentCode = savedCode
        d.removePersistentDomain(forName: suite)
    }

    private func run(at t: Date) async -> PlanRecord.Result? { await PlanRecord.sendIfDue(defaults: d, now: t) }

    func testSentWhenACodeIsMadeWithTheBackupKeys() async throws {
        PlanRecord.markChanged(defaults: d)
        let r = await run(at: now)
        XCTAssertEqual(r, .recorded)
        let k = Backup.keys(try XCTUnwrap(code))
        XCTAssertEqual(sent.count, 1)
        XCTAssertEqual(sent.first?.0, k.lookup)
        XCTAssertEqual(sent.first?.1, k.secret)
        XCTAssertEqual(k.lookup.count, 32); XCTAssertEqual(k.secret.count, 64)
        XCTAssertFalse(d.bool(forKey: PlanRecord.pendingKey))
    }

    func testAtMostWeeklyOtherwise() async {
        PlanRecord.markChanged(defaults: d)
        _ = await run(at: now)
        let none1 = await run(at: now.addingTimeInterval(1 * day))
        let none6 = await run(at: now.addingTimeInterval(6 * day))
        XCTAssertNil(none1); XCTAssertNil(none6)
        XCTAssertEqual(sent.count, 1)
        _ = await run(at: now.addingTimeInterval(7 * day))
        XCTAssertEqual(sent.count, 2, "a week later it's refreshed (records untouched 400 days are deleted)")
    }

    func testEveryRestoreAndNewCodeSendsAgain() async {
        PlanRecord.markChanged(defaults: d)
        _ = await run(at: now)
        // A restore (or a new recovery code) an hour later.
        code = Backup.newCode()
        PlanRecord.markChanged(defaults: d)
        _ = await run(at: now.addingTimeInterval(3600))
        XCTAssertEqual(sent.count, 2)
        XCTAssertEqual(sent.last?.0, Backup.keys(code!).lookup)
    }

    func testNeverInTeenModeOrWithoutACode() async {
        teen = true
        PlanRecord.markChanged(defaults: d)
        let r = await run(at: now)
        XCTAssertNil(r)
        teen = false; code = nil
        let r2 = await run(at: now)
        XCTAssertNil(r2)
        XCTAssertTrue(sent.isEmpty)
    }

    func testFailureWaitsThenRetries() async {
        status = 429
        PlanRecord.markChanged(defaults: d)
        let first = await run(at: now)
        XCTAssertEqual(first, .later)
        let soon = await run(at: now.addingTimeInterval(60))
        XCTAssertNil(soon, "not hammered")
        status = 200
        let later = await run(at: now.addingTimeInterval(PlanRecord.retryAfter + 1))
        XCTAssertEqual(later, .recorded)
        XCTAssertEqual(sent.count, 2)
        // Offline (0) is later too; 400 and 404 wait for the weekly refresh.
        XCTAssertEqual(PlanRecord.result(status: 0), .later)
        XCTAssertEqual(PlanRecord.result(status: 401), .later)
        XCTAssertEqual(PlanRecord.result(status: 400), .gaveUp)
        XCTAssertEqual(PlanRecord.result(status: 404), .gaveUp)
    }

    func testDueRules() {
        let t = now.timeIntervalSince1970
        XCTAssertTrue(PlanRecord.isDue(teen: false, hasCode: true, pending: false, sentAt: 0, triedAt: 0, now: t), "never sent")
        XCTAssertFalse(PlanRecord.isDue(teen: false, hasCode: true, pending: false, sentAt: t - day, triedAt: 0, now: t))
        XCTAssertTrue(PlanRecord.isDue(teen: false, hasCode: true, pending: true, sentAt: t - 60, triedAt: 0, now: t))
        XCTAssertTrue(PlanRecord.isDue(teen: false, hasCode: true, pending: false, sentAt: t + day, triedAt: 0, now: t), "clock moved back")
        XCTAssertFalse(PlanRecord.isDue(teen: true, hasCode: true, pending: true, sentAt: 0, triedAt: 0, now: t))
    }

    /// The calls are wired where the code is made or changed, after a restore, at launch and on coming back.
    func testWiredIntoTheApp() throws {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while root.path != "/", !FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources").path) { root.deleteLastPathComponent() }
        let backup = try String(contentsOf: root.appendingPathComponent("Sources/Screens/Backup.swift"), encoding: .utf8)
        XCTAssertTrue(backup.contains("if old != newValue, newValue != nil { PlanRecord.changedSoon() }"))
        XCTAssertTrue(backup.contains("code = c\n        // After every restore: refresh the plan-recovery record for this code (PlanRecord), in the background.\n        PlanRecord.changedSoon()"))
        // Local-only: the server keeps no plan-recovery record any more, so the app never sends one.
        let app = try String(contentsOf: root.appendingPathComponent("Sources/Core/HolyStepsApp.swift"), encoding: .utf8)
        XCTAssertEqual(app.components(separatedBy: "await PlanRecord.sendIfDue()").count - 1, 0)
        XCTAssertTrue(Backup.isDeviceKey(PlanRecord.pendingKey))
        XCTAssertTrue(Backup.isDeviceKey(PlanRecord.sentAtKey))
    }
}

extension PlanRecordTests {
    @MainActor
    func testRetiredClaimNeverRequestsRetryOrReportsTransfer() async {
        XCTAssertEqual(PlanRecord.result(status: 410), .gaveUp)
        let claim = PlanClaim()
        claim.begin(lookup: "test", auth: "test")
        await claim.resume()
        await claim.retry()
        XCTAssertFalse(claim.working)
        XCTAssertFalse(claim.needsRetry)
        XCTAssertFalse(claim.moved)
    }
}
