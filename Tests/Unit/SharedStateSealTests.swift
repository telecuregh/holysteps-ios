import XCTest
import CryptoKit
@testable import HolySteps

/// What the app hands the widgets (SharedState, app group) is sealed too: no step count, streak, prayer day or Teen
/// Mode flag readable in the app group's plist, and older plain saves still read until the first sealed save.
final class SharedStateSealTests: XCTestCase {
    private var suite: String!
    private var d: UserDefaults!
    private let key = SymmetricKey(size: .bits256)

    override func setUp() {
        super.setUp()
        suite = "shared-seal-\(UUID().uuidString)"
        d = UserDefaults(suiteName: suite)
    }

    override func tearDown() { d.removePersistentDomain(forName: suite); super.tearDown() }

    func testRoundTripLeavesNothingReadable() throws {
        let v: [String: Any] = ["w.steps": 4321, "w.goal": 8000, "w.streak": 12, "w.prayedDay": "2026-12-15", "w.teen": true]
        SharedState.write(v, to: d, key: key)
        let domain = d.persistentDomain(forName: suite) ?? [:]
        XCTAssertEqual(Set(domain.keys), [SharedState.sealedKey], "only the sealed box is in the app group")
        let bytes = try XCTUnwrap(domain[SharedState.sealedKey] as? Data)
        XCTAssertNil(bytes.range(of: Data("2026-12-15".utf8)))
        let back = SharedState.read(from: d, key: key)
        XCTAssertEqual((back["w.steps"] as? NSNumber)?.intValue, 4321)
        XCTAssertEqual((back["w.streak"] as? NSNumber)?.intValue, 12)
        XCTAssertEqual(back["w.prayedDay"] as? String, "2026-12-15")
        XCTAssertEqual((back["w.teen"] as? NSNumber)?.boolValue, true)
    }

    func testOlderPlainKeysAreReadThenRemoved() {
        d.set(900, forKey: "w.steps"); d.set(true, forKey: "w.faith")
        let legacy = SharedState.read(from: d, key: key)
        XCTAssertEqual((legacy["w.steps"] as? NSNumber)?.intValue, 900)
        XCTAssertTrue(SharedState.faithOpen(untilMs: (legacy["w.faithUntil"] as? NSNumber)?.int64Value, now: Date()))
        SharedState.write(legacy, to: d, key: key)
        XCTAssertNil(d.object(forKey: "w.steps"))
        XCTAssertNil(d.object(forKey: "w.faith"))
    }

    func testWithoutAKeyNothingIsWrittenInTheClear() {
        d.set(900, forKey: "w.steps")
        SharedState.write(["w.steps": 1234], to: d, key: nil)
        XCTAssertNil(d.object(forKey: "w.steps"))
        XCTAssertNil(d.object(forKey: SharedState.sealedKey))
    }

    func testAnotherKeyOpensNothing() {
        SharedState.write(["w.steps": 1234], to: d, key: key)
        XCTAssertTrue(SharedState.read(from: d, key: SymmetricKey(size: .bits256)).isEmpty)
        XCTAssertTrue(SharedState.read(from: d, key: nil).isEmpty)
    }
}
