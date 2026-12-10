import XCTest
@testable import HolySteps

/// Live Scripture Duels' protocol version matches Android's (qa2/ANDROID-FAITH.md H1): v 3 in the queue, and verse rounds
/// only for an opponent at 3 or more. Android apps with the verse list now write 3, so a duel an Android phone sets up
/// gives iPhone players verse rounds too; an opponent still at 2 gets quiz rounds it can always show.
final class DuelVersionTests: XCTestCase {
    private static let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    private static var repoRoot: URL { testsDir.deletingLastPathComponent().deletingLastPathComponent() }
    private func source(_ relative: String) throws -> String {
        try String(contentsOf: Self.repoRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    func testVersionIsThreeLikeAndroid() {
        XCTAssertEqual(DuelContent.version, 3)
    }

    /// The same rule as Android's AppViewModel: the queue carries the version, and verse rounds need the opponent's
    /// version to be at least ours.
    func testQueueWritesTheVersionAndVerseRoundsNeedIt() throws {
        let duels = try source("Sources/Screens/Duels.swift")
        XCTAssertTrue(duels.contains("\"v\": .int(DuelContent.version)"))
        XCTAssertTrue(duels.contains("let bigPool = p[\"v\"].int >= DuelContent.version"))
        let opponent: (Int64) -> Bool = { (v: Int64) -> Bool in v >= DuelContent.version }
        XCTAssertTrue(opponent(3), "Android with the verse list, and this iPhone")
        XCTAssertFalse(opponent(2), "older Android (no verse list) and older iPhones: quiz rounds")
        XCTAssertFalse(opponent(0), "apps from before versions")
    }

    /// The verse rounds an Android phone makes use ids from the same 178 verses this iPhone carries.
    func testVerseRoundsComeFromTheSharedVerseList() {
        XCTAssertEqual(DuelContent.verses.count, 178)
        let ids = Set(DuelContent.verses.map(\.id))
        for mode in [DuelMode.whereIs, .finish] {
            let rounds: [[String: FSValue]] = DuelContent.buildRounds(mode, bigPool: true)
            XCTAssertEqual(rounds.count, mode.rounds)
            for r in rounds {
                XCTAssertEqual(r["kind"]?.string, mode.rawValue)
                XCTAssertTrue(ids.contains(r["verseId"]?.string ?? ""), "\(mode): \(r["verseId"]?.string ?? "none")")
            }
        }
    }
}
