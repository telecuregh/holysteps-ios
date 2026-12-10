import XCTest
@testable import HolySteps

/// Kids mode survives a relaunch (QA-KIDS-1) and the parent PIN can be changed (QA-KIDS-4).
final class KidsModeTests: XCTestCase {

    // MARK: Kids mode reopens after the app is closed (QA-KIDS-1)

    private let a = Kids.Profile(id: "a", name: "Ava", age: 6, emoji: "🦁")
    private let b = Kids.Profile(id: "b", name: "Ben", age: 4, emoji: "🐑")

    func testKidsModeReopensForTheSavedChild() {
        XCTAssertEqual(KidsStore.resume(savedId: "b", kids: [a, b], pinSet: true), b)
        XCTAssertNil(KidsStore.resume(savedId: nil, kids: [a, b], pinSet: true), "Kids mode wasn't open")
        XCTAssertNil(KidsStore.resume(savedId: "gone", kids: [a, b], pinSet: true), "the profile no longer exists")
        XCTAssertNil(KidsStore.resume(savedId: "a", kids: [a, b], pinSet: false), "no PIN, nothing to lock it with")
    }

    @MainActor func testOpenChildIsSavedUntilThePinClosesIt() {
        let store = KidsStore.shared, d = UserDefaults.standard
        let was = store.active
        defer { store.active = was }
        store.active = a
        XCTAssertEqual(d.string(forKey: KidsMode.activeKey), "a")
        XCTAssertTrue(KidsMode.active)
        store.active = nil
        XCTAssertNil(d.string(forKey: KidsMode.activeKey))
        XCTAssertFalse(KidsMode.active)
    }

    func testOpenChildStaysOnThisPhone() {
        XCTAssertTrue(Backup.isDeviceKey(KidsMode.activeKey), "a restore never opens a child's space or carries it away")
    }

    // MARK: Changing the parent PIN (QA-KIDS-4)

    @MainActor func testParentPinChangeNeedsTheCurrentPin() {
        let store = KidsStore.shared, d = UserDefaults.standard
        let hash = d.string(forKey: "kidsPinHash"), salt = d.string(forKey: "kidsPinSalt")
        defer {
            if let hash { d.set(hash, forKey: "kidsPinHash") } else { d.removeObject(forKey: "kidsPinHash") }
            if let salt { d.set(salt, forKey: "kidsPinSalt") } else { d.removeObject(forKey: "kidsPinSalt") }
        }
        store.setPin("1234")
        XCTAssertEqual(store.changePin(current: "0000", new: "5678"), .wrongCurrent)
        XCTAssertTrue(store.check("1234"), "a wrong current PIN changes nothing")
        XCTAssertEqual(store.changePin(current: "1234", new: "56a8"), .badNew)
        XCTAssertEqual(store.changePin(current: "1234", new: "567"), .badNew)
        XCTAssertTrue(store.check("1234"))
        XCTAssertEqual(store.changePin(current: "1234", new: "5678"), .changed)
        XCTAssertTrue(store.check("5678"))
        XCTAssertFalse(store.check("1234"), "the old PIN no longer leaves kids mode")
        d.removeObject(forKey: "kidsPinHash"); d.removeObject(forKey: "kidsPinSalt")
        XCTAssertEqual(store.changePin(current: "", new: "1111"), .wrongCurrent, "no PIN yet: it's set, not changed")
    }
}
