import XCTest
@testable import HolySteps

final class WellnessPreferenceTests: XCTestCase {
    private let code = "0123456789ABCDEFGHJKMNPQ"

    func testAndroidPreferenceOnlyAppliesToOwner() {
        // Generated with the Android app's production codec and a synthetic account.
        let box = "SFNWATEUYBuTqt7k8M+zgmK1aQdlUdHDmCQLtow+608G"
        XCTAssertEqual(WellnessPreference.decode(uid: "test-1", code: code, box: box), "male")
        XCTAssertNil(WellnessPreference.decode(uid: "test-2", code: code, box: box))
        XCTAssertNil(WellnessPreference.decode(uid: "test-1", code: String(code.reversed()), box: box))
    }

    func testExplicitChoicesOnly() throws {
        XCTAssertNil(WellnessPreference.encode(uid: "test-1", code: code, gender: ""))
        for selection in ["male", "female"] {
            let box = try XCTUnwrap(WellnessPreference.encode(uid: "test-1", code: code, gender: selection))
            XCTAssertEqual(box.count, 44)
            XCTAssertEqual(WellnessPreference.decode(uid: "test-1", code: code, box: box), selection)
        }
    }
}
