import XCTest
@testable import HolySteps

final class HomeLayoutTests: XCTestCase {
    func testOrderAndModeFiltering() {
        let raw = "walk,devotion,prayer,walk,unknown,week"
        XCTAssertEqual(HomeBlock.read(raw, faith: true), [.walk,.devotion,.prayer,.week])
        XCTAssertEqual(HomeBlock.read(raw, faith: false), [.walk,.week])
        XCTAssertEqual(HomeBlock.read("bible,verse,season", faith: false), HomeBlock.defaults)
        XCTAssertEqual(HomeBlock.read("", faith: true), HomeBlock.defaults)
    }
}
