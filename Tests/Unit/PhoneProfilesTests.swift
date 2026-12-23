import XCTest
@testable import HolySteps

final class PhoneProfilesTests: XCTestCase {
    func testAccountAndKeyMustBothMatch() throws {
        let code = Backup.newCode()
        let now = Date()
        let body: [String: Any] = ["v": 1, "localProfile": PhoneProfiles.slot("alpha"), "defaults": ["name": "Alice"]]
        let blob = try XCTUnwrap(Backup.sealedBlob(Backup.keys(code), body: body, createdAt: now))
        let data = OwnBackup.file(sealed: blob, at: now)
        guard case .found(let copy) = PhoneProfiles.validate(data, uid: "alpha", code: code) else { return XCTFail() }
        XCTAssertEqual(copy.defaults["name"] as? String, "Alice")
        if case .found = PhoneProfiles.validate(data, uid: "beta", code: code) { XCTFail() }
        if case .found = PhoneProfiles.validate(data, uid: "alpha", code: Backup.newCode()) { XCTFail() }
        if case .found = PhoneProfiles.validate(Data(), uid: "alpha", code: code) { XCTFail() }
    }
}
