import XCTest
@testable import HolySteps

/// Church care (Android's ChurchCareTest, the same cases for the parts iOS has): sermon to week, check on me, care
/// buddies, a new member's first six months and pastor care. Plus the sealed-state fields Android reads.
final class ChurchCareTests: XCTestCase {
    private let day: Int64 = 86_400_000

    // MARK: Sermon to week

    func testSermonBecomesFiveMomentsFromWhatWasPosted() {
        let m = SundayToWeek.moments(title: "Walking in the light", passages: "John 8:12; 1 John 1:5-7", outline: "1. God is light\n- We walk with Him\n• We walk with each other")
        XCTAssertEqual(m.count, 5)
        XCTAssertEqual(m[0].passage, "John 8:12")
        XCTAssertEqual(m[1].passage, "1 John 1:5-7")
        XCTAssertTrue(m[1].body.contains("God is light"))
        XCTAssertTrue(m[2].body.contains("We walk with Him"))
        XCTAssertTrue(m[3].body.contains("We walk with each other"))
        XCTAssertTrue(m[4].body.contains("Walking in the light"))
    }

    func testSermonWithNoOutlineOrPassagesStillHasAWeek() {
        let m = SundayToWeek.moments(title: "Hope", passages: "", outline: "")
        XCTAssertEqual(m.count, 5)
        XCTAssertTrue(m.allSatisfy { !$0.body.isEmpty })
        XCTAssertTrue(m[0].body.contains("\"Hope\""))
    }

    func testSermonWeekRunsMondayToFriday() {
        XCTAssertEqual(SundayToWeek.dayIndex(sermonDate: "2026-11-15", today: "2026-11-15"), -1)
        XCTAssertEqual(SundayToWeek.dayIndex(sermonDate: "2026-11-15", today: "2026-11-16"), 0)
        XCTAssertEqual(SundayToWeek.dayIndex(sermonDate: "2026-11-15", today: "2026-11-20"), 4)
        XCTAssertEqual(SundayToWeek.dayIndex(sermonDate: "2026-11-15", today: "2026-11-21"), -1)
        XCTAssertEqual(SundayToWeek.dayIndex(sermonDate: "bad", today: "2026-11-21"), -1)
    }

    func testDaysDoneAreBitsAndTotalsCountPeopleNotNames() {
        var bits = SundayToWeek.withDone(0, 0); bits = SundayToWeek.withDone(bits, 2)
        XCTAssertTrue(SundayToWeek.isDone(bits, 0)); XCTAssertFalse(SundayToWeek.isDone(bits, 1)); XCTAssertEqual(SundayToWeek.doneCount(bits), 2)
        XCTAssertEqual(SundayToWeek.withoutDone(bits, 0), 4)
        let members = [ChurchMemberState(uid: "a", sermonId: "s1", sermonDays: 1), ChurchMemberState(uid: "b", sermonId: "s1", sermonDays: 3),
                       ChurchMemberState(uid: "c", sermonId: "old", sermonDays: 31)]
        XCTAssertEqual(SundayToWeek.totals(members, sermonId: "s1"), [2, 1, 0, 0, 0])
    }

    // MARK: Check on me

    func testOnlyOptedInAndQuietForTwoWeeksAndNotYetCalled() {
        let today = "2026-11-30"
        XCTAssertTrue(ChurchQuiet.mightCall(ChurchCareDoc(optIn: true, lastActive: "2026-11-10"), today: today))
        XCTAssertFalse(ChurchQuiet.mightCall(ChurchCareDoc(optIn: false, lastActive: "2026-11-01"), today: today))
        XCTAssertFalse(ChurchQuiet.mightCall(ChurchCareDoc(optIn: true, lastActive: "2026-11-20"), today: today))
        XCTAssertFalse(ChurchQuiet.mightCall(ChurchCareDoc(optIn: true, lastActive: "2026-11-10", checkedAt: "2026-11-25"), today: today))
        XCTAssertTrue(ChurchQuiet.mightCall(ChurchCareDoc(optIn: true, lastActive: "2026-11-10", checkedAt: "2026-11-01"), today: today))
        let list = ChurchQuiet.list([ChurchCareDoc(uid: "x", optIn: true, lastActive: "2026-11-12"), ChurchCareDoc(uid: "y", optIn: true, lastActive: "2026-11-01")], today: today)
        XCTAssertEqual(list.map(\.uid), ["y", "x"])
    }

    /// The care box carries what Android's ChurchCareDoc reads, and nothing about what the person did.
    func testCarePayloadMatchesAndroid() {
        let c = ChurchCareDoc(uid: "u1", optIn: true, name: "Ann", lastActive: "2026-11-30")
        XCTAssertEqual(Set(c.payload.keys), ["from", "uid", "optIn", "name", "lastActive", "checkedAt", "checkedBy"])
        let back = ChurchCareDoc(c.payload.mapValues(SG.fs))
        XCTAssertEqual(back, c)
    }

    // MARK: Care buddies

    func testBuddiesCountWeeksTalkedAndEndAfterTwelve() {
        let b = CareBuddyDoc(aUid: "a", aName: "Ann", bUid: "b", bName: "Ben", startDate: "2026-11-01")
        XCTAssertEqual(b.otherName("a"), "Ben")
        XCTAssertFalse(CareBuddies.talkedThisWeek(b, today: "2026-11-03"))
        var talked = b; talked.callWeeks = CareBuddies.markTalked(b, today: "2026-11-03")
        XCTAssertTrue(CareBuddies.talkedThisWeek(talked, today: "2026-11-05"))
        XCTAssertFalse(CareBuddies.talkedThisWeek(talked, today: "2026-11-09"))
        XCTAssertEqual(CareBuddies.weeksTalked(talked), 1)
        XCTAssertFalse(CareBuddies.isOver(b, today: "2027-01-23"))
        XCTAssertTrue(CareBuddies.isOver(b, today: "2027-01-24"))
    }

    func testBuddyPayloadRoundTripsWithAndroidFields() {
        let b = CareBuddyDoc(id: "abc", aUid: "a", aName: "Ann", bUid: "b", bName: "Ben", startDate: "2026-11-01", createdBy: "l", callWeeks: 5, lastCall: "2026-11-09")
        XCTAssertEqual(b.payload["t"] as? String, "buddy")
        XCTAssertEqual(CareBuddyDoc(id: "abc", b.payload.mapValues(SG.fs)), b)
    }

    func testUnpairedLeavesOutPeopleInARunningPairing() {
        let members = ["a", "b", "c"].map { ChurchMemberState(uid: $0, name: $0) }
        let pairs = [CareBuddyDoc(aUid: "a", bUid: "b", startDate: "2026-11-01")]
        XCTAssertEqual(CareBuddies.unpaired(members, pairs, today: "2026-11-10").map(\.uid), ["c"])
        XCTAssertEqual(CareBuddies.unpaired(members, pairs, today: "2027-03-01").count, 3)
    }

    // MARK: First six months

    func testOnTrackFollowsTheDaysSinceJoining() {
        let now: Int64 = 1_800_000_000_000
        let tenDays = ChurchMemberState(uid: "a", joinedAt: now - 10 * day)
        let twentyDays = ChurchMemberState(uid: "b", joinedAt: now - 20 * day)
        XCTAssertTrue(NewcomerPath.onTrack(tenDays, nowMs: now))
        XCTAssertFalse(NewcomerPath.onTrack(twentyDays, nowMs: now))
        var grouped = twentyDays; grouped.path = NewcomerPath.group
        XCTAssertTrue(NewcomerPath.onTrack(grouped, nowMs: now))
        XCTAssertFalse(NewcomerPath.isNew(ChurchMemberState(uid: "c", joinedAt: now - 200 * day), nowMs: now))
        let s = NewcomerPath.summary([tenDays, twentyDays, ChurchMemberState(uid: "d", joinedAt: now - 300 * day)], nowMs: now)
        XCTAssertEqual(s.new, 2); XCTAssertEqual(s.onTrack, 1)
    }

    // MARK: Pastor care

    func testPastorCheckInsStayOnePerDayAndNoticeRunningLow() {
        var raw = PastorCare.add(nil, day: "2026-11-01", answer: 2)
        raw = PastorCare.add(raw, day: "2026-11-01", answer: 0)
        XCTAssertEqual(PastorCare.parse(raw).map(\.day), ["2026-11-01"])
        XCTAssertEqual(PastorCare.parse(raw).map(\.answer), [0])
        raw = PastorCare.add(raw, day: "2026-11-08", answer: 2); raw = PastorCare.add(raw, day: "2026-11-15", answer: 2); raw = PastorCare.add(raw, day: "2026-11-22", answer: 2)
        XCTAssertTrue(PastorCare.runningLow(PastorCare.parse(raw)))
        XCTAssertTrue(PastorCare.answeredThisWeek(PastorCare.parse(raw), weekStart: "2026-11-16"))
        XCTAssertFalse(PastorCare.answeredThisWeek(PastorCare.parse(raw), weekStart: "2026-11-23"))
        XCTAssertEqual(PastorCare.weekStart("2026-11-19"), "2026-11-16")   // a Thursday
        XCTAssertEqual(PastorCare.weekStart("2026-11-16"), "2026-11-16")   // a Monday
        // Android: epochDay(weekStart) / 7 % 3.
        XCTAssertEqual(PastorCare.question(weekStart: "2026-11-16"), PastorCare.questions[(20773 / 7) % 3])
    }

    // MARK: Words

    /// No church is named, no number to call, and every fixed line has Spanish.
    func testCareWordsHaveSpanishAndNameNoChurch() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_parity.json"))
        let es = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        var lines = ["Sunday, all week", "Starts Monday", "I did this", "Done (tap to undo)", "Looking after each other", "Check on me if I go quiet",
                     "We talked this week", "For leaders", "Pair two people", "For you, leader", "Only on your phone. Nobody else sees this.",
                     "YOUR FIRST SIX MONTHS", "Might appreciate a call", "I reached out", "Thank you for checking in this week."]
        lines += SundayToWeek.moments(title: "{0}", passages: "", outline: "").map(\.title)
        lines += NewcomerPath.steps.flatMap { [$0.title, $0.hint] } + PastorCare.questions + PastorCare.answers
        lines += (0..<5).map(SundayToWeek.dayName)
        for l in lines {
            XCTAssertNotNil(es[l], "No Spanish for: \(l)")
            for banned in ["Baptist", "Catholic", "Methodist", "Lutheran", "Presbyterian", "Pentecostal", "Anglican", "Orthodox", "Adventist"] {
                XCTAssertFalse(l.contains(banned), l)
            }
        }
    }
}
