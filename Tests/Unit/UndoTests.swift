import XCTest
@testable import HolySteps

/// Add-only controls got a way back: "I prayed" can be taken back today, one day at a time.
final class UndoTests: XCTestCase {
    func testIPrayedCanBeTakenBackToday() {
        var p = PrayerItem(text: "For my mother")
        p.prayed(today: "2026-12-04")
        p.prayed(today: "2026-12-05")
        p.prayed(today: "2026-12-05")
        XCTAssertEqual(p.timesPrayed, 3)
        XCTAssertEqual(p.daysPrayed, 2)
        XCTAssertTrue(p.canUndoPrayed(today: "2026-12-05"))
        p.undoPrayed(today: "2026-12-05")
        XCTAssertEqual(p.timesPrayed, 2)
        XCTAssertEqual(p.daysPrayed, 2)   // one tap is still on today
        XCTAssertEqual(p.lastPrayedDay, "2026-12-05")
        p.undoPrayed(today: "2026-12-05")
        XCTAssertEqual(p.timesPrayed, 1)
        XCTAssertEqual(p.daysPrayed, 1)   // today no longer counts
        XCTAssertEqual(p.lastPrayedDay, "2026-12-04")
        XCTAssertFalse(p.canUndoPrayed(today: "2026-12-05"))
        p.undoPrayed(today: "2026-12-05")   // nothing left to take back today
        XCTAssertEqual(p.timesPrayed, 1)
    }

    func testYesterdaysPrayerCantBeTakenBackToday() {
        var p = PrayerItem(text: "Work")
        p.prayed(today: "2026-12-04")
        XCTAssertFalse(p.canUndoPrayed(today: "2026-12-05"))
    }

    func testOldSavedPrayersStillDecode() throws {
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","text":"Old","daysPrayed":4,"timesPrayed":6,"lastPrayedDay":"2026-11-01"}"#
        let p = try JSONDecoder().decode(PrayerItem.self, from: Data(json.utf8))
        XCTAssertEqual(p.daysPrayed, 4)
        XCTAssertEqual(p.tapsOnLastDay, 0)
        XCTAssertFalse(p.canUndoPrayed(today: "2026-11-01"))
    }
}
