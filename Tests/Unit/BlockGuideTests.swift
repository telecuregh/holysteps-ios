import XCTest
import Foundation
#if LOGIC_CHECK
@testable import Logic
#else
@testable import HolySteps
#endif

/// The iPhone "Block adult sites" fallback guide (BlockGuide.swift): shown whenever the on-phone blocker is unavailable, plain text
/// with no links, Apple's Screen Time path, the free DNS filter in Settings and the honest Safari note. Also built on Linux.
final class BlockGuideTests: XCTestCase {
    func testShowsOnlyWhileTheShieldIsUnavailable() {
        XCTAssertTrue(BlockGuide.shows(shieldAvailable: false))
        XCTAssertFalse(BlockGuide.shows(shieldAvailable: true))
    }

    func testPlainTextWithNoLinksOrPhoneNumbers() {
        for t in BlockGuide.allText {
            for bad in ["http", "www.", "tel:", ".org", ".com", "://"] { XCTAssertFalse(t.lowercased().contains(bad), "\(bad) in: \(t)") }
            XCTAssertNil(t.range(of: #"\d{3}[\s.-]\d{3}[\s.-]\d{4}"#, options: .regularExpression), t)
            for word in ["tracking", "advertis", "trial", " ads"] { XCTAssertFalse(t.lowercased().contains(word), "\(word) in: \(t)") }
            for w in ["god", "lord", "pray", "bible", "church", "scripture"] { XCTAssertFalse(t.lowercased().contains(w), "\(w) in: \(t)") }
        }
    }

    func testTheStepsNameAppleSettingsAndTheFilter() {
        let all = BlockGuide.steps.map(\.body).joined(separator: " ")
        XCTAssertTrue(all.contains("Settings → Screen Time → Content & Privacy Restrictions"))
        XCTAssertTrue(all.contains("Content Restrictions → Web Content → Limit Adult Websites"))
        XCTAssertTrue(all.contains("Lock Screen Time Settings"))
        XCTAssertTrue(all.contains("Configure DNS → Manual"))
        XCTAssertTrue(all.contains(BlockGuide.dnsPrimary)); XCTAssertTrue(all.contains(BlockGuide.dnsSecondary))
        XCTAssertEqual(BlockGuide.steps.count, 5)
        XCTAssertTrue(BlockGuide.notes.contains { $0.contains("Safari") })
        XCTAssertEqual(BlockGuide.dnsPrimary, "185.228.168.10"); XCTAssertEqual(BlockGuide.dnsSecondary, "185.228.169.11")
    }
}
