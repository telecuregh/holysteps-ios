import XCTest
@testable import HolySteps

/// The privacy and sharing lines added in the Dec 8 fix round all have Spanish (Resources/ios_es_privacy.json), and
/// walk pictures never carry the sharer's referral code.
final class PrivacyStringsTests: XCTestCase {
    override func tearDown() { I18n.shared.setChoice(.system); super.tearDown() }

    func testEveryNewPrivacyLineHasSpanish() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_privacy.json"))
        let table = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        XCTAssertGreaterThan(table.count, 40)
        I18n.shared.setChoice(.es)
        for (en, es) in table {
            XCTAssertFalse(es.trimmingCharacters(in: .whitespaces).isEmpty, en)
            XCTAssertEqual(I18n.shared.tr(en), es, "loaded by I18n: \(en)")
        }
        // A few that must never fall back to English.
        for en in ["Hide where your walks start", "Join leagues", "Use my data in AI replies",
                   "Unlock your iPhone to load your private zones. Until then, only the numbers can be shared."] {
            XCTAssertNotEqual(I18n.shared.tr(en), en)
        }
    }

    func testWalkSharesCarryNoReferralCode() {
        XCTAssertFalse(ShareLinks.carriesReferral(.walk))
        XCTAssertFalse(ShareLinks.text(.walk).contains("r="), ShareLinks.text(.walk))
        XCTAssertTrue(ShareLinks.carriesReferral(.verse))
    }

    /// "Map" came back on Dec 9 2026 as the label-free map (LabelFreeMap.swift: no street, place or business names),
    /// and it is the default, as on Android. WalkCardTests checks that no label layer can be drawn.
    func testMapStyleIsTheLabelFreeMapAndTheDefault() {
        XCTAssertEqual(WalkShareStyle.offered.first, .map)
        XCTAssertEqual(WalkShareStyle.default, .map)
        XCTAssertEqual(WalkShareStyle.map.detail, "Your route on a quiet map with no street names")
        XCTAssertTrue(WalkShareStyle.offered.contains(.route))
    }
}
