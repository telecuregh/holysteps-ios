import XCTest
@testable import HolySteps

/// Faith in Fitness (Android's FitnessFaithTest): Full / Light / Off against Faith and Wellness mode, and the neutral
/// twins it swaps in.
final class FitnessFaithTests: XCTestCase {
    /// Android's FAITH_WORDS (ContentMode.kt): wording that only makes sense inside a faith setting.
    private static let faithWords = try! NSRegularExpression(
        pattern: "\\b(god|gods|lord|jesus|christ|christian|christians|holy|pray|prayer|prayers|praying|prayed|psalm|psalms|proverbs|"
            + "scripture|scriptures|bible|biblical|amen|spirit|gospel|church|churches|sermon|worship|bless|blessed|blessing|blessings|"
            + "heaven|heavenly|faith|faithful|savior|saviour|salvation|sin|sins|sinful|repent|repentance|temple|angel|angels|"
            + "devotional|devotion|verse|verses|hallelujah|praise|grace|lord's|father in|emmaus|sabbath|disciples?|apostle|"
            + "paul|peter|david|moses)\\b", options: [.caseInsensitive])

    private func firstFaithWord(_ text: String) -> String? {
        let ns = text as NSString
        guard let m = Self.faithWords.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: m.range)
    }
    private func looksFaith(_ text: String) -> Bool { firstFaithWord(text) != nil }

    func testResolverMatrix() {
        for level in FitnessFaith.allCases {
            // Faith mode: the setting applies as chosen.
            XCTAssertEqual(FitnessFaith.effective(.faith, level), level)
            // Wellness mode: no faith anywhere, whatever the setting says.
            XCTAssertEqual(FitnessFaith.effective(.wellness, level), .off)
        }
    }

    func testHelpersPerCell() {
        // (mode, level) → (on: faith at the finish and on share cards, full: faith mid-session)
        let expected: [(ContentMode, FitnessFaith, Bool, Bool)] = [
            (.faith, .full, true, true),
            (.faith, .light, true, false),
            (.faith, .off, false, false),
            (.wellness, .full, false, false),
            (.wellness, .light, false, false),
            (.wellness, .off, false, false),
        ]
        for (mode, level, on, full) in expected {
            XCTAssertEqual(FitnessFaith.isOn(mode, level), on, "on for \(mode) \(level)")
            XCTAssertEqual(FitnessFaith.isFull(mode, level), full, "full for \(mode) \(level)")
        }
    }

    func testDefaultsAndStoredNames() {
        XCTAssertEqual(FitnessFaith.fromName(nil), .full)
        XCTAssertEqual(FitnessFaith.fromName("SOMETHING_ELSE"), .full)
        XCTAssertEqual(FitnessFaith.fromName("LIGHT"), .light)
        XCTAssertEqual(FitnessFaith.fromName("OFF"), .off)
        XCTAssertEqual(FitnessFaith.full.rawValue, "FULL")   // Android's stored names
        XCTAssertEqual(FitnessFaith.key, "fitnessFaith")
        // Existing users (nothing stored) keep the app as it was.
        XCTAssertTrue(FitnessFaith.isFull(.faith, FitnessFaith.fromName(nil)))
    }

    func testWordingIsFitnessOnlyNeverSecular() {
        XCTAssertEqual(FitnessFaith.off.label, "Fitness only")
        for f in FitnessFaith.allCases {
            XCTAssertFalse(f.label.lowercased().contains("secular"))
            XCTAssertFalse(f.blurb.lowercased().contains("secular"))
        }
    }

    func testNeutralTwinsNeverGoSilentOrFaith() {
        for seed in -20...20 {
            let off = FitnessWords.finish(.off, seed: seed)
            XCTAssertFalse(off.text.trimmingCharacters(in: .whitespaces).isEmpty)
            XCTAssertTrue(off.reference.isEmpty)
            XCTAssertFalse(looksFaith(off.text), "faith word in '\(off.text)': \(firstFaithWord(off.text) ?? "")")
            let light = FitnessWords.finish(.light, seed: seed)
            XCTAssertFalse(light.reference.isEmpty)
            XCTAssertEqual(light, FitnessWords.finish(.full, seed: seed))
            XCTAssertEqual(light, FitnessWords.finish(.light, seed: seed))    // the same walk always gets the same line
        }
        XCTAssertFalse(looksFaith(FitnessWords.shareLine(.off)))
        XCTAssertTrue(looksFaith(FitnessWords.shareLine(.light)))
        XCTAssertEqual(FitnessWords.live(.light, faith: "faith", neutral: "neutral"), "neutral")
        XCTAssertEqual(FitnessWords.live(.off, faith: "faith", neutral: "neutral"), "neutral")
        XCTAssertEqual(FitnessWords.live(.full, faith: "faith", neutral: "neutral"), "faith")
    }

    func testTheSameWalkAlwaysGetsTheSameLine() {
        // Java's String.hashCode, as Android seeds the line with the walk id (Swift's hashValue changes each launch).
        XCTAssertEqual(FitnessWords.stableSeed(""), 0)
        XCTAssertEqual(FitnessWords.stableSeed("a"), 97)
        XCTAssertEqual(FitnessWords.stableSeed("abc"), 96354)
        let id = "E621E1F8-C36C-495A-93FC-0C247A3E6E5F"
        XCTAssertEqual(FitnessWords.stableSeed(id), FitnessWords.stableSeed(id))
        XCTAssertEqual(FitnessWords.finish(.off, seed: FitnessWords.stableSeed(id)), FitnessWords.finish(.off, seed: FitnessWords.stableSeed(id)))
    }

    func testNeutralWalkWordingCarriesNoFaithWords() {
        // The neutral twins the Fitness and Walk screens use when Faith in Fitness isn't Full.
        for text in ["Every step counts", "Kindness Walk Map", "A kind thought for each place you pass", "Music to walk with",
                     "Move and grow with friends", "Kind thoughts will appear as you move through your neighborhood", "Year in Steps",
                     "A kind thought for", "Next thought"] {
            XCTAssertFalse(looksFaith(text), "faith word in '\(text)'")
        }
    }
}
