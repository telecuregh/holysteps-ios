import XCTest
@testable import HolySteps

/// The step allowance worked out exactly as firestore.rules' stepAllowance/stepsFit (and Android's StepTrust), so a
/// walker averaging over 15,000 steps a day is neither refused nor silently cut after 15 December 2026 once the server
/// has their report (iOS audit X1), and leagues are opt-in with a nickname (owner decision D4).
final class StepTrustTests: XCTestCase {
    private let before = StepTrust.graceEndMs - 3_600_000          // 14 Dec 2026, 23:00 UTC
    private let after = StepTrust.graceEndMs + 2 * 86_400_000      // 17 Dec 2026, 00:00 UTC

    func testOpenAllowanceDropsOnDecember15() {
        XCTAssertEqual(StepTrust.utcMidnightMs("2026-12-15"), StepTrust.graceEndMs)
        XCTAssertEqual(StepTrust.openAllowance(nowMs: before), 35_000)
        XCTAssertEqual(StepTrust.openAllowance(nowMs: StepTrust.graceEndMs), 15_000)
        XCTAssertEqual(StepTrust.openAllowance(nowMs: after), 15_000)
    }

    func testTheServersNumberCountsLikeTheRules() {
        // Nothing heard from the server: the open allowance.
        XCTAssertEqual(StepTrust.allowance(stored: nil, fresh: false, signed: false, iosRecord: false, nowMs: after), 15_000)
        // A current iPhone record at full: 35,000 after the 15th, with no signature (the rules' platform == 'ios').
        XCTAssertEqual(StepTrust.allowance(stored: 35_000, fresh: true, signed: false, iosRecord: true, nowMs: after), 35_000)
        // A current record and a signed write: the server's number.
        XCTAssertEqual(StepTrust.allowance(stored: 35_000, fresh: true, signed: true, iosRecord: false, nowMs: after), 35_000)
        // Stale, or neither signed nor an iPhone record: never above the open allowance.
        XCTAssertEqual(StepTrust.allowance(stored: 35_000, fresh: false, signed: true, iosRecord: true, nowMs: after), 15_000)
        XCTAssertEqual(StepTrust.allowance(stored: 35_000, fresh: true, signed: false, iosRecord: false, nowMs: after), 15_000)
        // A lower number always counts, however old; a block is zero.
        XCTAssertEqual(StepTrust.allowance(stored: 15_000, fresh: false, signed: false, iosRecord: false, nowMs: before), 15_000)
        XCTAssertEqual(StepTrust.allowance(stored: 0, fresh: true, signed: true, iosRecord: true, nowMs: before), 0)
        XCTAssertEqual(StepTrust.allowance(stored: 99_999, fresh: true, signed: true, iosRecord: true, nowMs: before), 35_000)
    }

    func testRoomMatchesStepsFit() {
        // A week that started Monday 14 Dec, written on Thursday 17 Dec: days since 3, + 2 = 5 days' worth.
        XCTAssertEqual(StepTrust.room(allowance: 35_000, startYmd: "2026-12-14", maxDays: StepTrust.weekDays, nowMs: after + 3_600_000), 175_000)
        // Never more than the week's 8 days.
        XCTAssertEqual(StepTrust.room(allowance: 15_000, startYmd: "2026-12-01", maxDays: StepTrust.weekDays, nowMs: after), 120_000)
        // A start later today in UTC (east of Greenwich): one day's worth; far ahead: nothing.
        XCTAssertEqual(StepTrust.room(allowance: 15_000, startYmd: "2026-12-17", maxDays: 8, nowMs: after - 3_600_000), 15_000)
        XCTAssertEqual(StepTrust.room(allowance: 15_000, startYmd: "2026-12-20", maxDays: 8, nowMs: after), 0)
        XCTAssertEqual(StepTrust.room(allowance: 15_000, startYmd: "not a day", maxDays: 8, nowMs: after), 0)
        // Clipping: a 22,000-a-day walker's 4-day total goes in full with the full allowance, and is lowered (not
        // refused) at the open one.
        let total = 4 * 22_000
        XCTAssertEqual(StepTrust.clip(total, allowance: 35_000, startYmd: "2026-12-14", maxDays: 8, nowMs: after + 3_600_000), total)
        XCTAssertEqual(StepTrust.clip(total, allowance: 15_000, startYmd: "2026-12-14", maxDays: 8, nowMs: after + 3_600_000), 75_000)
        XCTAssertEqual(StepTrust.clip(-5, allowance: 15_000, startYmd: "2026-12-14", maxDays: 8, nowMs: after), 0)
    }

    func testSignedPayloadsAreTheRulesOwn() {
        XCTAssertEqual(StepTrust.leaguePayload(leagueId: "L1", steps: 12_000, workouts: 3), "L1:12000:3")
        XCTAssertEqual(StepTrust.missionPayload(groupId: "G1", start: "2026-12-01", steps: 500), "G1:2026-12-01:500")
    }

    func testReportDaysLeaveOutTypedSteps() {
        let days = ["2026-12-10", "2026-12-11", "2026-12-12"]
        let r = StepTrust.reportDays(stepsByDay: ["2026-12-10": 9_000, "2026-12-11": 30_000, "2026-12-12": 1_000],
                                     manualByDay: ["2026-12-10": 2_000, "2026-12-12": 1_000],
                                     walkStepsByDay: ["2026-12-11": 40_000], days: days)
        XCTAssertEqual(r["2026-12-10"], [7_000, 0])
        XCTAssertEqual(r["2026-12-11"], [30_000, 30_000], "walk steps never above the day's steps")
        XCTAssertNil(r["2026-12-12"], "a day of typed-in steps only isn't reported")
    }

    func testStepTotalsLeaveThePhoneOnlyForLeaguesAndGroups() {
        XCTAssertFalse(StepSharing.needed(leagueOptIn: false, inGroup: false))
        XCTAssertTrue(StepSharing.needed(leagueOptIn: true, inGroup: false))
        XCTAssertTrue(StepSharing.needed(leagueOptIn: false, inGroup: true))
    }

    func testGroupNumbersNeedTheirOwnYes() {
        // The separate health-data consent: not asked yet and "not now" both keep everything on the phone.
        XCTAssertFalse(ShareConsent.groupsAllowed(stored: nil))
        XCTAssertFalse(ShareConsent.groupsAllowed(stored: false))
        XCTAssertTrue(ShareConsent.groupsAllowed(stored: true))
    }

    func testLeaguesShowANicknameUnlessTheNameIsChosen() {
        XCTAssertEqual(LeagueNames.nickname(4821), "Walker 4821")
        XCTAssertEqual(LeagueNames.nickname(7), "Walker 0007")
        XCTAssertTrue(LeagueNames.isNickname("Walker 4821"))
        XCTAssertFalse(LeagueNames.isNickname("Walker Texas"))
        XCTAssertEqual(LeagueNames.shown(showName: false, name: "Grace Lee", nickname: "Walker 4821", clean: true), "Walker 4821")
        XCTAssertEqual(LeagueNames.shown(showName: true, name: "Grace Lee", nickname: "Walker 4821", clean: true), "Grace Lee")
        XCTAssertEqual(LeagueNames.shown(showName: true, name: "  ", nickname: "Walker 4821", clean: true), "Walker 4821")
        XCTAssertEqual(LeagueNames.shown(showName: true, name: "bad word", nickname: "Walker 4821", clean: false), "Walker 4821")
    }
}
