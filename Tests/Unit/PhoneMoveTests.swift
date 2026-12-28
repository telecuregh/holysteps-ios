import XCTest
@testable import HolySteps

final class PhoneMoveTests: XCTestCase {
    func testTransfer() throws {
        let key = Data(repeating: 0, count: 32)
        let code = "HS-MOVE1|192.168.2.4|54545|" + HSLink.base64url(key)
        XCTAssertEqual(PhoneMoveWire.parse(code)?.2, key)
        XCTAssertNil(PhoneMoveWire.parse(code.replacingOccurrences(of: "192.168.2.4", with: "127.0.0.1")))
        let box = "AAAAAAAAAAAAAAAAtYU0H3dCGQtkK6yl39HgCJvoet5xT4NMHnLQtm3ueA"
        XCTAssertEqual(HSLink.open(box, key: key, sid: "move1|a|fp", from: .web)?["t"] as? String, "receive")
        XCTAssertNil(HSLink.open(box, key: key, sid: "move1|b|fp", from: .web))
        XCTAssertEqual(PhoneMoveWire.frame(box).prefix(4), Data([0,0,0,UInt8(box.utf8.count)]))
    }
}
