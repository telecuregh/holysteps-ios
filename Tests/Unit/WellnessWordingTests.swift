import XCTest
@testable import HolySteps

/// Wording found while testing the web app: Wellness (Faith content off) shows no faith words, and the
/// corrections overlay fixes wrong certified lines without changing their placeholders.
final class WellnessWordingTests: XCTestCase {
    func testWellnessLadderHasTheSameThresholdsAndNoFaithNames() {
        XCTAssertEqual(Points.faithLevels.map(\.3), Points.wellnessLevels.map(\.3))
        let names = Points.levelsFor(faith: false).map(\.1)
        for faithWord in ["Believer", "Disciple", "Faithful", "Shepherd", "Overcomer", "Seeker"] {
            XCTAssertFalse(names.contains(faithWord), faithWord)
        }
        XCTAssertEqual(Points.levelsFor(faith: true).first?.1, "Seeker")
    }

    func testCorrectionsOverlayKeepsPlaceholdersAndFixesKnownLines() throws {
        let placeholder = try NSRegularExpression(pattern: #"\{\d+\}"#)
        func holes(_ s: String) -> [String] {
            placeholder.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { String(s[Range($0.range, in: s)!]) }.sorted()
        }
        let expected = ["de": ("Save", "Speichern"), "es-419": ("Galatians", "Gálatas"), "es-ES": ("John", "Juan"), "it": ("Jeremiah", "Geremia")]
        for (locale, pair) in expected {
            let url = try XCTUnwrap(Bundle.main.url(forResource: "ios_corrections_\(locale)", withExtension: "json"), locale)
            let table = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: String])
            XCTAssertEqual(table[pair.0], pair.1, locale)
            for (en, translated) in table {
                XCTAssertFalse(translated.trimmingCharacters(in: .whitespaces).isEmpty, "\(locale): \(en)")
                XCTAssertEqual(holes(en), holes(translated), "\(locale): \(en)")
            }
        }
    }
}
