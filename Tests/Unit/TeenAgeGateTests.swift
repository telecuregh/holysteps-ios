import XCTest
@testable import HolySteps

/// The neutral age gate (legal drafts §1, TEEN-CONTRACT §1): month and year only, the younger answer when in doubt,
/// the store's answer can't be raised by typing, under 13 keeps nothing but a 24-hour flag, and only the band is kept.
final class TeenAgeGateTests: XCTestCase {
    private let keys = [AgeGate.bandKey, AgeGate.checkedKey, AgeGate.sourceKey, AgeGate.blockedUntilKey, TeenServer.sentKey,
                        "lifeStage", "cycleGoal", "aiBirthYear", "aiAgeConfirmed", "signsSex"]
    private var saved: [String: Any] = [:]
    private let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()

    override func setUp() {
        super.setUp()
        for k in keys { if let v = UserDefaults.hs.object(forKey: k) { saved[k] = v } }
        for k in keys { UserDefaults.hs.removeObject(forKey: k) }
    }
    override func tearDown() {
        for k in keys { UserDefaults.hs.removeObject(forKey: k) }
        for (k, v) in saved { UserDefaults.hs.set(v, forKey: k) }
        super.tearDown()
    }

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }

    func testAgeIsWorkedOutTheSafeWay() {
        let now = day(2026, 12, 9)
        // In the birth month itself the birthday may not have passed: the younger age.
        XCTAssertEqual(AgeGate.age(birthYear: 2013, birthMonth: 12, now: now, calendar: cal), 12)
        XCTAssertEqual(AgeGate.age(birthYear: 2013, birthMonth: 11, now: now, calendar: cal), 13)
        // Year only: the birthday is taken as not yet passed.
        XCTAssertEqual(AgeGate.age(birthYear: 2013, birthMonth: nil, now: now, calendar: cal), 12)
        XCTAssertEqual(AgeGate.band(birthYear: 2013, birthMonth: 12, now: now, calendar: cal), .under13)
        XCTAssertEqual(AgeGate.band(birthYear: 2013, birthMonth: 11, now: now, calendar: cal), .teen)
        XCTAssertEqual(AgeGate.band(birthYear: 2008, birthMonth: 12, now: now, calendar: cal), .teen)
        XCTAssertEqual(AgeGate.band(birthYear: 2008, birthMonth: 11, now: now, calendar: cal), .adult)
        XCTAssertEqual(AgeGate.band(birthYear: 1980, birthMonth: 6, now: now, calendar: cal), .adult)
        XCTAssertEqual(AgeGate.band(birthYear: 2020, birthMonth: 1, now: now, calendar: cal), .under13)
        XCTAssertEqual(AgeBand.of(age: 12), .under13)
        XCTAssertEqual(AgeBand.of(age: 13), .teen)
        XCTAssertEqual(AgeBand.of(age: 17), .teen)
        XCTAssertEqual(AgeBand.of(age: 18), .adult)
    }

    /// Apple's Declared Age Range answer, asked with the gates 13 and 18.
    func testDeclaredAgeRangeMapping() {
        XCTAssertEqual(AgeGate.band(lowerBound: nil, upperBound: 12), .under13)
        XCTAssertEqual(AgeGate.band(lowerBound: 13, upperBound: 17), .teen)
        XCTAssertEqual(AgeGate.band(lowerBound: 18, upperBound: nil), .adult)
        XCTAssertEqual(AgeGate.band(lowerBound: 18, upperBound: 17), .teen)   // any upper bound under 18 is a minor
    }

    /// The store's answer wins: typing can make the band younger, never older.
    func testSignalCantBeRaisedByTyping() {
        XCTAssertEqual(AgeGate.combine(signal: .teen, typed: .adult), .teen)
        XCTAssertEqual(AgeGate.combine(signal: .adult, typed: .teen), .teen)
        XCTAssertEqual(AgeGate.combine(signal: .teen, typed: .under13), .under13)
        XCTAssertEqual(AgeGate.combine(signal: nil, typed: .adult), .adult)
        XCTAssertNil(AgeGate.combine(signal: nil, typed: nil))
    }

    func testUnder13KeepsNothingAndWaits24Hours() {
        let now = Date()
        AgeGate.record(.under13, source: .typed, now: now)
        XCTAssertNil(AgeGate.band)
        XCTAssertNil(UserDefaults.hs.string(forKey: AgeGate.bandKey))
        XCTAssertTrue(AgeGate.blocked)
        XCTAssertFalse(TeenProfile.isTeen)
        let until = UserDefaults.hs.double(forKey: AgeGate.blockedUntilKey)
        XCTAssertEqual(until - now.timeIntervalSince1970, 24 * 3600, accuracy: 1)
        XCTAssertTrue(AgeGate.isBlocked(blockedUntil: until, now: now.addingTimeInterval(23 * 3600)))
        XCTAssertFalse(AgeGate.isBlocked(blockedUntil: until, now: now.addingTimeInterval(25 * 3600)))
    }

    /// Only "13-17" or "18+" and the day are kept (TEEN-CONTRACT §1.1); a teen answer can't be typed away.
    func testOnlyTheBandIsKept() {
        AgeGate.record(.teen, source: .typed)
        XCTAssertEqual(UserDefaults.hs.string(forKey: AgeGate.bandKey), "13-17")
        XCTAssertNotNil(UserDefaults.hs.string(forKey: AgeGate.checkedKey))
        XCTAssertTrue(TeenProfile.isTeen)
        XCTAssertEqual(UserDefaults.hs.string(forKey: "lifeStage"), "CYCLING")
        XCTAssertFalse(AIAge.confirmed)
        // Typing an adult date later doesn't leave Teen Mode; only the server's raise at 18 does.
        AgeGate.record(.adult, source: .typed)
        XCTAssertEqual(AgeGate.band, .teen)
        AgeGate.record(.adult, source: .raised)
        XCTAssertEqual(AgeGate.band, .adult)
        XCTAssertEqual(UserDefaults.hs.string(forKey: AgeGate.bandKey), "18+")
        // No birth date of any kind is stored.
        let all = UserDefaults.hs.dictionaryRepresentation().keys
        XCTAssertFalse(all.contains { $0.lowercased().contains("birthmonth") || $0 == "ageGateBirthYear" })
    }

    /// The retired routes (410) are never called: the "turned 18" check is made on this phone from the month and year.
    func testRaiseIsDecidedOnThePhone() throws {
        let now = Date(timeIntervalSince1970: 1_797_000_000)   // mid December 2026
        XCTAssertEqual(TeenServer.raiseResult(year: 2000, month: 1, now: now), .adult)
        XCTAssertEqual(TeenServer.raiseResult(year: 2010, month: 3, now: now), .notYet)
        XCTAssertEqual(TeenServer.raiseResult(year: 2020, month: 3, now: now), .inconsistent)
        // The birth month itself still counts as not yet turned (the younger answer is the safer one).
        XCTAssertEqual(TeenServer.raiseResult(year: 2008, month: 12, now: now), .notYet)
        var path = URL(fileURLWithPath: #filePath)
        while path.path != "/", !FileManager.default.fileExists(atPath: path.appendingPathComponent("Sources").path) { path.deleteLastPathComponent() }
        let src = try String(contentsOf: path.appendingPathComponent("Sources/Core/TeenServer.swift"), encoding: .utf8)
        for retired in ["/teen/age-band", "/teen/family-seat"] { XCTAssertFalse(src.contains("\"" + retired), retired) }
    }

    /// What the server gets (TEEN-CONTRACT §2.1): "teen" or "adult", from "gate" or "store". Nothing for under 13.
    func testServerBandBody() {
        XCTAssertEqual(TeenServer.bandBody(.teen, source: .typed), ["band": "teen", "src": "gate"])
        XCTAssertEqual(TeenServer.bandBody(.adult, source: .store), ["band": "adult", "src": "store"])
        XCTAssertEqual(TeenServer.bandBody(.adult, source: .earlier), ["band": "adult", "src": "gate"])
        XCTAssertNil(TeenServer.bandBody(.under13, source: .typed))
        let refusal = try? JSONSerialization.data(withJSONObject: ["error": "x", "code": "teen_restricted"])
        XCTAssertTrue(TeenServer.isTeenRestricted(status: 403, body: refusal))
        XCTAssertFalse(TeenServer.isTeenRestricted(status: 500, body: refusal))
    }

    /// Someone who already said they're 18 or older for AI chat isn't asked again.
    func testEarlierAdultAnswerIsKept() {
        AIAge.record(birthYear: 1990, hadBirthday: true)
        AgeGate.adoptEarlierAnswer()
        XCTAssertEqual(AgeGate.band, .adult)
    }

    /// The legal texts: an adult agrees to 18+, a teen to Teen Mode.
    func testTeenAgreeLine() {
        XCTAssertTrue(Legal.agreeLine.contains("at least 18"))
        XCTAssertTrue(Legal.teenAgreeLine.contains("13 to 17"))
        XCTAssertTrue(Legal.teenAgreeLine.contains("Teen Mode"))
        AgeGate.record(.teen, source: .typed)
        XCTAssertEqual(Legal.agreeLineNow, Legal.teenAgreeLine)
    }
}
