import XCTest
@testable import HolySteps

final class WellnessBoundaryTests: XCTestCase {
    @MainActor func testAITopicContextDoesNotImpersonateHealthProfessionals() throws {
        let prompt = Experts.Specialist.allCases.map { topic in
            Experts.forQuestion(topic.words.first ?? "wellness")
        }.joined(separator: "\n")
        let pattern = #"(?i)(?:as|like|the way) (?:an? )?(?:ACSM-certified personal trainer|women's health nurse practitioner|sleep specialist|registered dietitian|men's health physician|pediatric nurse|pharmacist)"#
        XCTAssertNil(prompt.range(of: pattern, options: .regularExpression))
        XCTAssertTrue(prompt.contains("You are an AI, not a person"))
        XCTAssertTrue(prompt.contains("Never diagnose"))
    }

    func testShippedSourceDoesNotRestoreUnsafeTreatmentClaims() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let sources = root.appendingPathComponent("Sources")
        let files = try FileManager.default.subpathsOfDirectory(atPath: sources.path)
            .filter { $0.hasSuffix(".swift") }
        XCTAssertGreaterThan(files.count, 50)
        let forbidden = [
            "exercise equals antidepressants",
            "significantly more effective than antidepressants",
            "3–5 years before heart disease",
            "1200 milligrams per day",
            "compatible with pregnancy, especially",
            "sleep restriction therapy, the core",
        ]
        for path in files {
            let text = try String(contentsOf: sources.appendingPathComponent(path), encoding: .utf8).lowercased()
            for phrase in forbidden {
                XCTAssertFalse(text.contains(phrase.lowercased()), "Unsafe claim returned in \(path): \(phrase)")
            }
        }
    }
}
