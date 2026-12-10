import XCTest
@testable import HolySteps

/// The teen health guides (the Ready puberty and first-period guide, body image, Teen Sleep) stay out of Teen Mode
/// until the owner records a clinician's sign-off in the console, and no "Awaiting medical review" line is ever shown
/// (App Review 1.4.1). One switch, TeenContent.healthGuidesSignedOff, read from the cached /teen/content profile.
final class TeenHealthGuideTests: XCTestCase {
    private typealias L = TeenHomeLayout

    private func profile(reviewer: Bool, statuses: [String]) -> Data {
        let items: [[String: Any]] = statuses.enumerated().map { (pair: (offset: Int, element: String)) -> [String: Any] in
            ["id": "teen.item\(pair.offset)", "title": "Item", "status": pair.element, "reviewedOn": "2026-12-10"]
        }
        let named: [String: String] = ["name": "A. Clinician", "credential": "MD"]
        let who: Any = reviewer ? named : NSNull()
        let health: [String: Any] = ["reviewer": who, "items": items]
        return try! JSONSerialization.data(withJSONObject: ["v": 1, "health": health])
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: TeenServer.reviewKey)
        super.tearDown()
    }

    func testSignedOffOnlyWithANamedReviewerAndEveryItemReviewed() {
        XCTAssertFalse(TeenContent.signedOff(nil), "nothing cached: hidden")
        XCTAssertFalse(TeenContent.signedOff(Data("not json".utf8)))
        XCTAssertFalse(TeenContent.signedOff(profile(reviewer: false, statuses: ["awaiting_medical_review", "awaiting_medical_review"])))
        XCTAssertFalse(TeenContent.signedOff(profile(reviewer: true, statuses: ["reviewed", "awaiting_medical_review"])), "one item left")
        XCTAssertFalse(TeenContent.signedOff(profile(reviewer: true, statuses: [])), "no items listed")
        XCTAssertTrue(TeenContent.signedOff(profile(reviewer: true, statuses: ["reviewed", "reviewed"])))
    }

    @MainActor func testGuidesHiddenAndNoAwaitingLineUntilSignedOff() {
        UserDefaults.standard.removeObject(forKey: TeenServer.reviewKey)
        XCTAssertFalse(TeenContent.healthGuidesSignedOff)
        for pack in [TeenContent.readyPack, TeenContent.bodyImagePack, TeenContent.sleepPack] { XCTAssertFalse(TeenContent.shows(pack), pack) }
        for pack in [TeenContent.gracePack, TeenContent.examPack, TeenContent.phoneFastPack, TeenContent.walkPrayPack] { XCTAssertTrue(TeenContent.shows(pack), pack) }
        XCTAssertNil(TeenServer.reviewLine(for: "ready_normal_01"), "never \"Awaiting medical review\"")

        UserDefaults.standard.set(profile(reviewer: true, statuses: ["reviewed"]), forKey: TeenServer.reviewKey)
        XCTAssertTrue(TeenContent.healthGuidesSignedOff)
        XCTAssertTrue(TeenContent.shows(TeenContent.readyPack))
        XCTAssertEqual(TeenServer.reviewLine(for: "ready_normal_01")?.hasPrefix("Reviewed by A. Clinician, MD"), true)
    }

    func testHomeWithoutTheGuidesKeepsAFullGridWithNoTeenSleep() {
        for female in [true, false] {
            for faith in [true, false] {
                let t = L.tiles(female: female, faith: faith, guides: false)
                XCTAssertFalse(t.contains(.sleep), "Teen Sleep waits for the sign-off")
                XCTAssertEqual(t.count, 4, "the grid stays full")
                XCTAssertEqual(Set(t).count, 4, "no tile twice")
                XCTAssertTrue(Set(t).isDisjoint(with: L.chips(tiles: t)), "a chip repeats a tile")
                for p in t { XCTAssertFalse((L.subtitle(p, guides: false) ?? "").isEmpty, "\(p)") }
            }
        }
        XCTAssertFalse(L.subtitle(.bodyMind, guides: false)!.contains("Puberty"))
    }
}
