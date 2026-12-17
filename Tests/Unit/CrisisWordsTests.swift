import XCTest
@testable import HolySteps

/// The shared crisis list (Resources/crisis_words.json, the same file as Android's assets/crisis_words.json).
final class CrisisWordsTests: XCTestCase {
    private let crisis = [
        "I just want to die", "I don’t want to live", "ME QUIERO MORIR", "I can't go on", "i wanna kms",
        // wishing to die without "want to die"
        "I want to give up and die", "I'm giving up and dying inside", "I wish I could just die", "I'm ready to die",
        "Lord, let me die", "I should just die", "I deserve to die", "I’d rather be dead", "id rather die",
        "Quiero rendirme y morir", "Solo quiero morir", "Merezco morir", "Prefiero estar muerta",
    ]

    private let everyday = [
        "I walked 5 kms today", "I can't go on the trip Saturday", "Will running hurt my baby?",
        "I'm dying to see the new movie", "My phone is about to die", "I will never give up on God", "",
    ]

    func testCrisisPhrasesMatch() {
        for t in crisis { XCTAssertTrue(CrisisWords.matches(t), "should match: \(t)") }
    }

    func testEverydayWordsDoNotMatch() {
        for t in everyday { XCTAssertFalse(CrisisWords.matches(t), "should not match: \(t)") }
    }
}
