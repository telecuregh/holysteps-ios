import XCTest
@testable import HolySteps

/// The Spanish Bible studies (Resources/bible_studies_es.json): the same 61 studies, same ids and order, read by
/// Grace in Spanish ("es_heart", pack "j_<id>" keyed by the Spanish words). In Spanish the list and the player use
/// them; a study with no Spanish version stays English.
final class SpanishBibleStudiesTests: XCTestCase {
    private func says(_ script: String) -> [String] {
        GraceSessionReader.items(script).compactMap { if case .say(let t) = $0 { return t } else { return nil } }
    }

    func testSpanishFileHasEveryStudyWithTheSameIds() {
        let en = BibleStudies.english, es = BibleStudies.spanish
        XCTAssertEqual(es.count, 61)
        XCTAssertEqual(es.map(\.id), en.map(\.id))
        for (e, s) in zip(en, es) {
            XCTAssertFalse(s.title.isEmpty || s.subtitle.isEmpty || s.group.isEmpty, s.id)
            XCTAssertEqual(s.minutes, 15, s.id)
            XCTAssertEqual(s.narrator, BibleStudies.spanishNarrator, s.id)
            XCTAssertNotEqual(s.script, e.script, "\(s.id) is not translated")
            let lines = says(s.script)
            XCTAssertTrue(lines.first?.hasPrefix("El estudio bíblico de hoy") ?? false, s.id)
            XCTAssertEqual(lines.last, "Este es el final del estudio bíblico de hoy.", s.id)
        }
    }

    func testSpanishModePicksTheSpanishScriptAndNarrator() {
        let en = BibleStudies.english, es = BibleStudies.spanish
        let shown = BibleStudies.localized(english: en, spanish: es, inSpanish: true)
        let prayer = shown.first { $0.id == "study_prayer" }!
        let esPrayer = es.first { $0.id == "study_prayer" }!
        let enPrayer = en.first { $0.id == "study_prayer" }!
        XCTAssertEqual(prayer.script, esPrayer.script)
        XCTAssertEqual(prayer.title, esPrayer.title)
        XCTAssertEqual(prayer.narrator, "es_heart")
        XCTAssertEqual(prayer.group, enPrayer.group)          // the chips still filter by the English group
        XCTAssertEqual(prayer.shownGroup, esPrayer.group)     // and show the Spanish one
        XCTAssertEqual(BibleStudies.session(prayer).script, esPrayer.script)
        // English: unchanged.
        let english = BibleStudies.localized(english: en, spanish: es, inSpanish: false).first { $0.id == "study_prayer" }!
        XCTAssertEqual(english.script, enPrayer.script)
        XCTAssertEqual(english.narrator, "af_heart")
    }

    func testAStudyWithNoSpanishVersionStaysEnglish() {
        let en = BibleStudies.english
        let partial = BibleStudies.spanish.filter { $0.id != "study_baptism" }
        let shown = BibleStudies.localized(english: en, spanish: partial, inSpanish: true)
        XCTAssertEqual(shown.count, en.count)
        XCTAssertEqual(shown.first { $0.id == "study_baptism" }?.script, en.first { $0.id == "study_baptism" }?.script)
        XCTAssertEqual(BibleStudies.localized(english: en, spanish: [], inSpanish: true).map(\.script), en.map(\.script))
    }

    /// Grace's English pack doesn't cover the Spanish script, so the reader says "Audio not available yet" instead of
    /// moving the captions in silence; her Spanish pack of the same words does.
    func testEnglishRecordingDoesNotCoverTheSpanishStudy() {
        let es = BibleStudies.spanish.first { $0.id == "study_prayer" }!
        let en = BibleStudies.english.first { $0.id == "study_prayer" }!
        let items = GraceSessionReader.items(es.script)
        let englishKeys = Set(says(en.script).map(Narration.key))
        let spanishKeys = Set(says(es.script).map(Narration.key))
        let missing = GraceSessionReader.unrecorded(items) { englishKeys.contains(Narration.key($0)) }
        XCTAssertGreaterThan(Double(missing.count), Double(GraceSessionReader.spokenLines(items)) * GraceSessionReader.maxUnrecordedShare)
        XCTAssertTrue(GraceSessionReader.unrecorded(items) { spanishKeys.contains(Narration.key($0)) }.isEmpty)
    }
}
