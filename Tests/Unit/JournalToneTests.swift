import XCTest
@testable import HolySteps

/**
 The journal's tone is worked out on the device so the entry's text never leaves it — that is what makes Profile →
 Privacy's promise ("stored only on this iPhone") true. These tests cover the two things that can go wrong:

 1. The classifier reads an entry wrongly and the coach strikes the wrong note on a hard day.
 2. Someone later "simplifies" JournalTone into something that sends text, or widens the API so the text can be
    read back out. `tonesAreAClosedVocabulary` is the guard for that.
 */
final class JournalToneTests: XCTestCase {

    // MARK: Nothing to read

    func testEmptyAndVeryShortEntriesAreSteady() {
        XCTAssertEqual(JournalTone.of(""), .steady)
        XCTAssertEqual(JournalTone.of("ok"), .steady)
        XCTAssertEqual(JournalTone.of("fine"), .steady)
    }

    func testAnEntryWithNoEmotionalSignalIsSteady() {
        XCTAssertEqual(JournalTone.of("Walked 3 miles today and it felt fine."), .steady)
        XCTAssertEqual(JournalTone.of("Read two chapters of Luke before work this morning."), .steady)
    }

    // MARK: The tones

    func testHeavyEntries() {
        XCTAssertEqual(JournalTone.of("I am grieving my mother and I cannot stop crying."), .heavy)
        XCTAssertEqual(JournalTone.of("Feeling hopeless and worthless lately."), .heavy)
        XCTAssertEqual(JournalTone.of("I feel so lonely and ashamed of failing again."), .heavy)
    }

    func testAnxiousEntries() {
        XCTAssertEqual(JournalTone.of("I'm anxious about the appointment and worried I'll panic."), .anxious)
        XCTAssertEqual(JournalTone.of("Overwhelmed and stressed, totally on edge all week."), .anxious)
    }

    func testTiredEntries() {
        XCTAssertEqual(JournalTone.of("Completely exhausted, running on empty with no energy."), .tired)
        XCTAssertEqual(JournalTone.of("So tired and drained today, worn out."), .tired)
    }

    func testHopefulAndGratefulEntries() {
        XCTAssertEqual(JournalTone.of("I'm hopeful and excited, really looking forward to this."), .hopeful)
        XCTAssertEqual(JournalTone.of("Grateful and thankful for how blessed this week was."), .grateful)
    }

    // MARK: Word-boundary traps
    // These are the cases a naive `contains` gets wrong, and getting them wrong is worse than useless: it would
    // have the coach congratulate someone who wrote that they feel hopeless.

    func testHopelessIsNotHope() {
        XCTAssertEqual(JournalTone.of("Feeling hopeless about everything right now."), .heavy)
    }

    func testRestlessIsNotRest() {
        XCTAssertEqual(JournalTone.of("I was restless but it is fine otherwise."), .steady)
    }

    // MARK: Spanish, since the app ships it

    func testSpanishEntries() {
        XCTAssertEqual(JournalTone.of("Estoy agotada y sin energia hoy."), .tired)
        XCTAssertEqual(JournalTone.of("Tengo mucha ansiedad y miedo por esto."), .anxious)
        XCTAssertEqual(JournalTone.of("Estoy agradecida y muy feliz hoy."), .grateful)
        XCTAssertEqual(JournalTone.of("Siento un duelo profundo y estoy llorando."), .heavy)
    }

    func testSpanishAccentsAreFolded() {
        // "pánico" written with and without its accent must land the same way.
        XCTAssertEqual(JournalTone.of("Siento panico y mucho miedo ahora."),
                       JournalTone.of("Siento pánico y mucho miedo ahora."))
    }

    // MARK: What the coach is told

    func testGentlenessIsFlaggedForHardEntriesOnly() {
        XCTAssertTrue(JournalTone.heavy.needsGentleness)
        XCTAssertTrue(JournalTone.anxious.needsGentleness)
        XCTAssertFalse(JournalTone.tired.needsGentleness)
        XCTAssertFalse(JournalTone.hopeful.needsGentleness)
        XCTAssertFalse(JournalTone.grateful.needsGentleness)
        XCTAssertFalse(JournalTone.steady.needsGentleness)
    }

    /// The label sent to the service must be from a fixed vocabulary and must never be able to carry the person's
    /// own words. If this fails, something has started passing journal text through.
    func testTonesAreAClosedVocabulary() {
        let journal = "I am grieving my mother Margaret and I cannot stop crying about the diagnosis."
        let label = JournalTone.of(journal).promptLabel
        for word in ["Margaret", "mother", "diagnosis", "grieving", "crying"] {
            XCTAssertFalse(label.localizedCaseInsensitiveContains(word),
                           "the prompt label leaked \"\(word)\" from the entry")
        }
        let every: [JournalTone] = [.heavy, .anxious, .tired, .hopeful, .grateful, .steady]
        for t in every {
            XCTAssertFalse(t.promptLabel.isEmpty)
            XCTAssertTrue(t.promptLabel.hasPrefix(t.rawValue), "\(t) should lead with its own name")
        }
    }
}
