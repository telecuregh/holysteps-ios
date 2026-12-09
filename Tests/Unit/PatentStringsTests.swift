import XCTest
@testable import HolySteps

/// The patent design-around lines (Resources/ios_es_patent.json) all have Spanish and load through I18n, and Form
/// Coach's moves each have a target, words and (where Grace recorded one) a correction (P1).
final class PatentStringsTests: XCTestCase {
    override func tearDown() { I18n.shared.setChoice(.system); super.tearDown() }

    func testEveryPatentLineHasSpanish() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_patent.json"))
        let table = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        XCTAssertGreaterThan(table.count, 30)
        I18n.shared.setChoice(.es)
        for (en, es) in table where !en.contains("{0}") {
            XCTAssertFalse(es.trimmingCharacters(in: .whitespaces).isEmpty, en)
            XCTAssertEqual(I18n.shared.tr(en), es, "loaded by I18n: \(en)")
        }
        XCTAssertEqual(I18n.shared.tr("\(3) in position"), "3 en posición")
        XCTAssertNotEqual(I18n.shared.tr(FormCoachMode.whatChanged), FormCoachMode.whatChanged)
        XCTAssertNotEqual(I18n.shared.tr("Get ready · 3"), "Get ready · 3")
    }

    func testEveryMoveHasACoachPacedTargetAndWords() {
        for name in FormCoachPickerView.exercises.map(\.id) + ["Jumping jacks"] {
            let m = PoseMove.from(name)
            XCTAssertFalse(m.moveWord.isEmpty || m.returnWord.isEmpty, name)
            let t = m.pacedTarget
            XCTAssertEqual(t.atOrAbove, m == .arms, name)
            XCTAssertEqual(t.threshold, m == .arms ? m.up : m.down, name)
        }
        XCTAssertEqual(PoseMove.from("Squats").correction, "Go a little deeper.")
        XCTAssertFalse(FormCoachMode.autoCountEnabled)
    }
}
