import XCTest
@testable import HolySteps

/// Android's SiteBlockSettingsTest and AccountabilityPartnerTest (and the Freedom streak rules), on iOS.
final class FreedomTests: XCTestCase {
    private let t0: Int64 = 1_700_000_000_000
    private let min: Int64 = 60_000
    private var on: BlockSettings { var s = BlockSettings(); s.enabled = true; s.delayMin = 10; return s }

    private func applied(_ s: BlockSettings, _ e: BlockEdit, _ now: Int64? = nil) -> BlockSettings {
        guard case .applied(let r) = s.request(e, now: now ?? t0) else { XCTFail("expected applied for \(e)"); return s }
        return r
    }
    private func waiting(_ s: BlockSettings, _ e: BlockEdit, _ now: Int64? = nil) -> (BlockSettings, PendingChange)? {
        guard case .waiting(let r, let c) = s.request(e, now: now ?? t0) else { XCTFail("expected waiting for \(e)"); return nil }
        return (r, c)
    }
    private func isRefused(_ r: EditResult) -> Bool { if case .refused = r { return true }; return false }
    private func isApplied(_ r: EditResult) -> Bool { if case .applied = r { return true }; return false }
    private func isWaiting(_ r: EditResult) -> Bool { if case .waiting = r { return true }; return false }

    // MARK: Site blocking rules

    func testTypedNamesAreCleanedUp() {
        XCTAssertEqual(BlockSettings.normalizeDomain("https://www.Example.com/page?x=1#top"), "example.com")
        XCTAssertEqual(BlockSettings.normalizeDomain("  EXAMPLE.com:8080 "), "example.com")
        XCTAssertEqual(BlockSettings.normalizeDomain("http://user:pw@sub.example.co.uk/"), "sub.example.co.uk")
        XCTAssertEqual(BlockSettings.normalizeDomain("example.com."), "example.com")
    }

    func testThingsThatAreNotSiteNamesAreRefused() {
        for bad in ["", "   ", "localhost", "example", "192.168.1.1", "[::1]", "-bad.com", "bad-.com", "a..com", "exa mple.com",
                    String(repeating: "a", count: 64) + ".com", "https://", "x.1", "exam_ple.com", "http://[2001:db8::1]/"] {
            XCTAssertNil(BlockSettings.normalizeDomain(bad), "'\(bad)' should be refused")
        }
    }

    func testStrengtheningChangesApplyAtOnce() {
        var s = on; s.adult = false; s.gambling = false
        XCTAssertTrue(applied(s, .flag(.ADULT, true)).adult)
        XCTAssertTrue(applied(s, .addCustom("reddit.com")).custom.contains("reddit.com"))
        XCTAssertEqual(applied(s, .delay(60)).delayMin, 60)
        var n = s; n.resolver = .NETWORK
        XCTAssertEqual(applied(n, .resolver(.FAMILY)).resolver, .FAMILY)
        var a = s; a.allowed = ["x.com"]
        XCTAssertFalse(applied(a, .removeAllowed("x.com")).allowed.contains("x.com"))
    }

    func testWeakeningChangesWaitAndThenNeedConfirming() throws {
        let (s, c) = try XCTUnwrap(waiting(on, .flag(.ADULT, false)))
        XCTAssertTrue(s.adult, "still on while it waits")
        XCTAssertEqual(c.readyMs, t0 + 10 * min)
        XCTAssertEqual(c.expiresMs, t0 + 40 * min)
        let early = s.confirmPending(now: t0 + 9 * min)
        XCTAssertTrue(isRefused(early)); XCTAssertTrue(early.settings.adult); XCTAssertNotNil(early.settings.pending)
        let done = s.confirmPending(now: t0 + 10 * min)
        XCTAssertTrue(isApplied(done)); XCTAssertFalse(done.settings.adult); XCTAssertNil(done.settings.pending)
    }

    func testAWaitingChangeExpiresIfNotConfirmedInTime() throws {
        let (s, _) = try XCTUnwrap(waiting(on, .master(false)))
        let late = s.confirmPending(now: t0 + 41 * min)
        XCTAssertTrue(isRefused(late)); XCTAssertNil(late.settings.pending); XCTAssertTrue(late.settings.enabled)
        XCTAssertNil(s.expire(t0 + 41 * min).pending)
        XCTAssertNotNil(s.expire(t0 + 30 * min).pending)
    }

    func testOnlyOneWeakeningChangeCanWaitAtATime() throws {
        let (s, _) = try XCTUnwrap(waiting(on, .flag(.ADULT, false)))
        XCTAssertTrue(isRefused(s.request(.flag(.LOOPHOLES, false), now: t0 + min)))
        XCTAssertTrue(isApplied(s.request(.flag(.GAMBLING, true), now: t0 + min)))
        XCTAssertTrue(isWaiting(s.request(.flag(.LOOPHOLES, false), now: t0 + 41 * min)))
    }

    func testCancelDropsTheWaitingChange() throws {
        let (s, _) = try XCTUnwrap(waiting(on, .master(false)))
        let c = s.cancelPending()
        XCTAssertNil(c.pending); XCTAssertTrue(c.enabled)
    }

    func testEverythingAppliesAtOnceWhileOff() {
        var off = BlockSettings(); off.custom = ["a.com"]
        XCTAssertTrue(isApplied(off.request(.removeCustom("a.com"), now: t0)))
        XCTAssertTrue(isApplied(off.request(.delay(5), now: t0)))
        XCTAssertTrue(isApplied(off.request(.addAllowed("b.com"), now: t0)))
    }

    func testEachKindOfWeakeningIsCaught() {
        var s = on; s.custom = ["a.com"]; s.allowed = ["ok.com"]; s.delayMin = 30; s.resolver = .FAMILY
        XCTAssertTrue(s.weakens(.master(false)))
        XCTAssertTrue(s.weakens(.flag(.LOOPHOLES, false)))
        XCTAssertTrue(s.weakens(.removeCustom("a.com")))
        XCTAssertTrue(s.weakens(.addAllowed("new.com")))
        XCTAssertTrue(s.weakens(.delay(10)))
        XCTAssertTrue(s.weakens(.resolver(.CLOUDFLARE)))
        XCTAssertTrue(s.weakens(.resolver(.NETWORK)))
        XCTAssertFalse(s.weakens(.flag(.GAMBLING, true)))
        XCTAssertFalse(s.weakens(.flag(.GAMBLING, false)))
        XCTAssertFalse(s.weakens(.addCustom("b.com")))
        XCTAssertFalse(s.weakens(.removeAllowed("ok.com")))
        XCTAssertFalse(s.weakens(.delay(60)))
    }

    func testAddingToOneListTakesTheNameOffTheOther() throws {
        var s = on; s.custom = ["a.com"]; s.allowed = ["b.com"]
        let (w, _) = try XCTUnwrap(waiting(s, .addAllowed("a.com")))
        XCTAssertTrue(w.custom.contains("a.com"), "stays blocked until the wait is over")
        let done = w.confirmPending(now: t0 + 10 * min).settings
        XCTAssertTrue(done.allowed.contains("a.com")); XCTAssertFalse(done.custom.contains("a.com"))
        let blocked = applied(s, .addCustom("b.com"))
        XCTAssertTrue(blocked.custom.contains("b.com")); XCTAssertFalse(blocked.allowed.contains("b.com"))
    }

    func testDuplicatesLimitsAndBadChoicesAreRefused() {
        var s = on; s.custom = ["a.com"]
        XCTAssertTrue(isRefused(s.request(.addCustom("a.com"), now: t0)))
        XCTAssertTrue(isRefused(s.request(.removeCustom("zzz.com"), now: t0)))
        XCTAssertTrue(isRefused(s.request(.delay(7), now: t0)))
        XCTAssertTrue(isRefused(s.request(.delay(s.delayMin), now: t0)))
        var full = on; full.custom = Set((1...BlockSettings.maxCustom).map { "site\($0).com" })
        XCTAssertTrue(isRefused(full.request(.addCustom("one-more.com"), now: t0)))
    }

    func testTheAppsOwnServicesCannotBeBlocked() throws {
        XCTAssertTrue(isRefused(on.request(.addCustom("holysteps.org"), now: t0)))
        XCTAssertTrue(isRefused(on.request(.addCustom("firestore.googleapis.com"), now: t0)))
        let loaded = try JSONDecoder().decode(BlockSettings.self, from: Data(#"{"custom":["getonthejob.com","ok.com"]}"#.utf8))
        XCTAssertEqual(loaded.custom, ["ok.com"])
    }

    func testTurningBackOnClearsARevokedFlag() {
        let s = on.markRevoked(t0)
        XCTAssertTrue(s.revoked); XCTAssertEqual(s.revokedMs, t0)
        XCTAssertFalse(applied(s, .master(true)).revoked)
        XCTAssertFalse(BlockSettings().markRevoked(t0).revoked)
    }

    func testSettingsSurviveSavingAndLoading() throws {
        var s = on
        s.gambling = true; s.safeSearch = false; s.closeLoopholes = false; s.custom = ["a.com", "b.org"]; s.allowed = ["c.net"]
        s.resolver = .CLOUDFLARE; s.delayMin = 60; s.revoked = true; s.revokedMs = t0
        for e: BlockEdit in [.master(false), .flag(.YOUTUBE, false), .removeCustom("a.com"), .addAllowed("a.com"), .delay(5), .resolver(.NETWORK), .addCustom("z.com"), .removeAllowed("z.com")] {
            s.pending = PendingChange(edit: e, requestedMs: t0, readyMs: t0 + min, expiresMs: t0 + 2 * min)
            let back = try JSONDecoder().decode(BlockSettings.self, from: JSONEncoder().encode(s))
            XCTAssertEqual(back, s)
        }
    }

    func testDamagedSettingsFallBackToSafeDefaults() throws {
        let odd = #"{"enabled":true,"delayMin":3,"resolver":"NOPE","custom":["not a site","ok.com","192.168.0.1"],"pending":{"edit":{"zzz":{}}}}"#
        let s = try JSONDecoder().decode(BlockSettings.self, from: Data(odd.utf8))
        XCTAssertTrue(s.enabled)
        XCTAssertEqual(s.delayMin, BlockSettings.defaultDelay)
        XCTAssertEqual(s.resolver, .FAMILY)
        XCTAssertEqual(s.custom, ["ok.com"])
        XCTAssertNil(s.pending)
    }

    func testWaitingTimesInPlainWords() {
        XCTAssertEqual(BlockSettings.minutesLeft(30_000), "a minute")
        XCTAssertEqual(BlockSettings.minutesLeft(9 * min - 1), "9 minutes")
        XCTAssertEqual(BlockSettings.minutesLeft(90 * min), "1 h 30 min")
    }

    func testNamedSitesStayWithinApplesLimitAndRespectAllowed() {
        var s = on; s.gambling = true; s.adult = true
        s.custom = Set((1...BlockSettings.maxCustom).map { "site\($0).com" }); s.allowed = ["draftkings.com"]
        let named = BlockPolicy.namedSites(s)
        XCTAssertLessThanOrEqual(named.count, BlockSettings.maxNamedSites)
        XCTAssertTrue(named.contains("site1.com"))
        XCTAssertFalse(named.contains("draftkings.com"))
    }

    // MARK: Streaks, milestones and what the log shows

    private func struggle(start: Int64, created: Int64? = nil) -> FreedomStruggle {
        FreedomStruggle(id: "s1", kind: .PORN, createdMs: created ?? start, streakStartMs: start)
    }

    func testASlipKeepsTotalsAndBest() {
        let day = Freedom.dayMs
        var s = struggle(start: t0)
        s = s.slipped(t0 + 10 * day)
        XCTAssertEqual(s.currentDays(t0 + 13 * day), 3)
        XCTAssertEqual(s.bestDays(t0 + 13 * day), 10)
        XCTAssertEqual(s.totalCleanDays(t0 + 13 * day), 13)
    }

    func testMilestonesAreNeverFarmedByBackdating() {
        let day = Freedom.dayMs
        let backdated = struggle(start: t0 - 30 * day, created: t0)
        XCTAssertEqual(backdated.dueMilestones(t0 + 1), [])
        let fresh = struggle(start: t0)
        XCTAssertEqual(fresh.dueMilestones(t0 + 7 * day + 1), [1, 3, 7])
        XCTAssertEqual(Freedom.milestoneLabel(7), "1 week")
        XCTAssertEqual(Freedom.milestoneLabel(730), "2 years")
        XCTAssertEqual(Freedom.nextMilestone(7), 14)
    }

    func testCounterWording() {
        XCTAssertEqual(Freedom.counter(5 * 60_000).1, "minutes free")
        XCTAssertEqual(Freedom.counter(3_600_000).1, "hour free")
        XCTAssertEqual(Freedom.counter(Freedom.dayMs).1, "day free")
        XCTAssertEqual(Freedom.counter(12 * Freedom.dayMs).0, "12")
    }

    func testOneCheckInPerStrugglePerDay() {
        var fs = FreedomState()
        fs = fs.withCheckIn(FreedomCheckIn(date: "2026-11-30", struggleId: "a", status: .FREE))
        fs = fs.withCheckIn(FreedomCheckIn(date: "2026-11-30", struggleId: "a", status: .HELD))
        fs = fs.withCheckIn(FreedomCheckIn(date: "2026-11-30", struggleId: "b", status: .FREE))
        XCTAssertEqual(fs.checkIns.count, 2)
        XCTAssertEqual(fs.checkIn(for: "a", on: "2026-11-30")?.status, .HELD)
    }

    func testInsightsNeedEnoughBehindThem() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let late = Int64(cal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 23))!.timeIntervalSince1970 * 1000)
        let u = { (i: Int64) in UrgeLog(atMs: late + i * Freedom.dayMs, struggleId: "s", intensity: 3, triggers: [.TIRED], outcome: .RODE_IT_OUT) }
        XCTAssertNil(Freedom.insights([u(0), u(1)], "s", calendar: cal))
        let ins = Freedom.insights([u(0), u(1), u(2)], "s", calendar: cal)
        XCTAssertEqual(ins?.rodeOut, 3)
        XCTAssertEqual(ins?.hardestTime, "Late at night (9 p.m.–5 a.m.)")
        XCTAssertEqual(ins?.topTriggers, [.TIRED])
    }

    func testLifeInsightsWaitForEnoughData() {
        var fs = FreedomState()
        let s = struggle(start: t0)
        fs.struggles = [s]; fs.activeId = s.id
        let r = LifeInsights.report(fs, s.id, now: t0 + Freedom.dayMs)
        XCTAssertFalse(r.enoughData)
        XCTAssertEqual(r.weeks.count, 8)
        XCTAssertNil(r.riskMap)
    }

    func testFreedomStateSurvivesSavingAndOldDataDecodes() throws {
        var fs = FreedomState()
        var s = struggle(start: t0); s.nickname = "Goliath"; s.milestonesAwarded = [1, 3]
        fs.struggles = [s]; fs.activeId = s.id; fs.trusted = TrustedPerson(name: "Mike", phone: "5551234567"); fs.reminderHour = 22
        fs = fs.withUrge(UrgeLog(atMs: t0, struggleId: s.id, intensity: 4, triggers: [.LONELY], outcome: .REACHED_OUT))
        let back = try JSONDecoder().decode(FreedomState.self, from: JSONEncoder().encode(fs))
        XCTAssertEqual(back, fs)
        let minimal = try JSONDecoder().decode(FreedomState.self, from: Data(#"{"reminderHour":99}"#.utf8))
        XCTAssertEqual(minimal.reminderHour, -1)
        XCTAssertFalse(minimal.isSetUp)
    }

    // MARK: Accountability partner: what is shared

    @MainActor func testNothingIsSharedUntilEachItemIsSwitchedOn() {
        var fs = FreedomState()
        var s = struggle(start: t0); s.why = "For my kids"
        fs.struggles = [s]; fs.activeId = s.id
        fs = fs.withCheckIn(FreedomCheckIn(date: "2026-11-30", struggleId: s.id, status: .FREE))
        var l = PartnerLink(pairId: "p"); l.myName = "  Sam  "; l.sharesFreedom = true; l.struggleId = s.id
        XCTAssertEqual(PartnerModel.shareContent(fs, l), PartnerShareContent(displayName: "Sam", streakStart: nil, lastCheckIn: nil))
        l.shareStreak = true; l.shareCheckIns = true
        XCTAssertEqual(PartnerModel.shareContent(fs, l), PartnerShareContent(displayName: "Sam", streakStart: t0, lastCheckIn: "2026-11-30"))
        // A supporter shares only a name.
        l.sharesFreedom = false
        XCTAssertEqual(PartnerModel.shareContent(fs, l), PartnerShareContent(displayName: "Sam", streakStart: nil, lastCheckIn: nil))
    }

    @MainActor func testTheNameIsCappedAndDefaulted() {
        var l = PartnerLink(pairId: "p"); l.myName = String(repeating: "x", count: 80)
        XCTAssertEqual(PartnerModel.shareContent(FreedomState(), l).displayName.count, PartnerText.nameMax)
        l.myName = "   "
        XCTAssertEqual(PartnerModel.shareContent(FreedomState(), l).displayName, "Your partner")
    }

    func testASlipIsNoticedOnlyForTheSharedStruggle() {
        var before = FreedomState()
        let a = FreedomStruggle(id: "a", kind: .PORN, createdMs: t0, streakStartMs: t0)
        let b = FreedomStruggle(id: "b", kind: .GAMING, createdMs: t0, streakStartMs: t0)
        before.struggles = [a, b]
        let after = before.withStruggle(b.slipped(t0 + Freedom.dayMs))
        XCTAssertTrue(FreedomStore.slipRecorded(before, after, "b"))
        XCTAssertFalse(FreedomStore.slipRecorded(before, after, "a"))
        XCTAssertFalse(FreedomStore.slipRecorded(before, after, ""))
        XCTAssertFalse(FreedomStore.slipRecorded(nil, after, "b"))
    }

    func testPresetMessagesFitTheLimitAndTheInviteNamesNoStruggle() {
        for m in PartnerText.encouragements + [PartnerText.struggling, PartnerText.nudge, PartnerText.slip, PartnerText.protection] {
            XCTAssertLessThanOrEqual(m.count, PartnerText.messageMax)
        }
        let invite = PartnerText.invite("PAIR-ABC").lowercased()
        for k in FreedomKind.allCases where k != .OTHER && k != .PRIVATE { XCTAssertFalse(invite.contains(k.short)) }
    }
}
