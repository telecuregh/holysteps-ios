import XCTest
@testable import HolySteps
final class AccountCountRulesTests: XCTestCase {
    func testAccountConsent() {
        XCTAssertTrue(AccountCountRules.accepts("devotion", expandedConsent:false))
        for name in ["app_open","session_start","foreground_minute","workout_done","devotion_done"] {
            XCTAssertFalse(AccountCountRules.accepts(name, expandedConsent:false))
            XCTAssertTrue(AccountCountRules.accepts(name, expandedConsent:true))
        }
        for name in ["steps_sync","cycle","journal","prayer","arbitrary"] {
            XCTAssertFalse(AccountCountRules.accepts(name, expandedConsent:true))
        }
    }
    func testNewYorkAndVisitBoundary() throws {
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from:"2027-01-01T04:59:59Z"))
        XCTAssertEqual(AccountCountRules.day(date),"2026-12-31")
        XCTAssertEqual(AccountCountRules.day(date.addingTimeInterval(1)),"2027-01-01")
        XCTAssertFalse(AccountCountRules.newVisit(date, now:date.addingTimeInterval(1799)))
        XCTAssertTrue(AccountCountRules.newVisit(date, now:date.addingTimeInterval(1800)))
    }
}
