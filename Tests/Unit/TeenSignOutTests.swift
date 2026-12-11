import XCTest
@testable import HolySteps

/// "Sign out of this phone" in Teen Mode (owner report Dec 10 2026: a teen couldn't sign out). Teen Mode has no account,
/// so signing out erases this iPhone's HolySteps data and the next start is a first start; only the age band stays, so
/// answering the gate again can't turn a teen into an adult. Mirrors Android's TeenSignOutTest.
final class TeenSignOutTests: XCTestCase {
    private let keys = [AgeGate.bandKey, AgeGate.checkedKey, AgeGate.sourceKey, AgeGate.blockedUntilKey, TeenServer.sentKey,
                        "lifeStage", "cycleGoal", "aiBirthYear", "aiAgeConfirmed", "signsSex"]
    private var saved: [String: Any] = [:]
    private let suite = "teenSignOutTest"

    override func setUp() {
        super.setUp()
        for k in keys { if let v = UserDefaults.standard.object(forKey: k) { saved[k] = v } }
        for k in keys { UserDefaults.standard.removeObject(forKey: k) }
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }
    override func tearDown() {
        for k in keys { UserDefaults.standard.removeObject(forKey: k) }
        for (k, v) in saved { UserDefaults.standard.set(v, forKey: k) }
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private static func sourcesRoot() -> URL? {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while root.path != "/", !FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources").path) {
            root.deleteLastPathComponent()
        }
        return root.path == "/" ? nil : root
    }

    private func source(_ relative: String) throws -> String {
        let root = try XCTUnwrap(Self.sourcesRoot(), "Could not locate the repo from \(#filePath)")
        return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }

    // MARK: What stays

    func testOnlyTheTeenBandItsDayAndSourceStay() {
        let teen: [String: Any] = [AgeGate.bandKey: "13-17", AgeGate.checkedKey: "2026-11-02", AgeGate.sourceKey: "store",
                                   TeenServer.sentKey: "13-17", "name": "Ana", "cycleLog": [1, 2], "legalAcceptedVersion": "7"]
        let kept = TeenSignOut.kept(from: teen)
        XCTAssertEqual(Set(kept.keys), [AgeGate.bandKey, AgeGate.checkedKey, AgeGate.sourceKey])
        XCTAssertEqual(kept[AgeGate.bandKey] as? String, "13-17")
        XCTAssertEqual(kept[AgeGate.sourceKey] as? String, "store")
        // Not "sent": the fresh anonymous sign-in sends the teen band again (TEEN-CONTRACT §2.1).
        XCTAssertNil(kept[TeenServer.sentKey])
        XCTAssertTrue(TeenSignOut.kept(from: [AgeGate.bandKey: "18+", "name": "Ana"]).isEmpty)
        XCTAssertTrue(TeenSignOut.kept(from: ["name": "Ana"]).isEmpty)
    }

    func testTheNextStartIsAFirstStart() {
        let after = TeenSignOut.afterErase(from: [AgeGate.bandKey: "13-17", "onboarded": true, "legalAcceptedVersion": "7"], pending: true)
        XCTAssertEqual(after["onboarded"] as? Bool, false)
        XCTAssertNil(after["legalAcceptedVersion"], "the Terms are asked again")
        XCTAssertEqual(after[TeenSignOut.pendingKey] as? Bool, true)
        XCTAssertNil(TeenSignOut.afterErase(from: [AgeGate.bandKey: "13-17"], pending: false)[TeenSignOut.pendingKey])
        XCTAssertTrue(TeenSignOut.afterErase(from: [AgeGate.bandKey: "18+"], pending: true).isEmpty)
    }

    func testSettingsEraseKeepsOnlyTheBand() throws {
        let d = try XCTUnwrap(UserDefaults(suiteName: suite))
        d.set("13-17", forKey: AgeGate.bandKey); d.set("2026-11-02", forKey: AgeGate.checkedKey); d.set("typed", forKey: AgeGate.sourceKey)
        d.set("13-17", forKey: TeenServer.sentKey); d.set("Ana", forKey: "name"); d.set(true, forKey: "onboarded")
        d.set(["2026-11-01"], forKey: "teen.doneDays"); d.set("7", forKey: "legalAcceptedVersion")
        XCTAssertTrue(TeenSignOut.eraseSettings(d, domain: suite, pending: true))
        let left = d.persistentDomain(forName: suite) ?? [:]
        XCTAssertEqual(Set(left.keys), [AgeGate.bandKey, AgeGate.checkedKey, AgeGate.sourceKey, "onboarded", TeenSignOut.pendingKey])
        XCTAssertEqual(d.string(forKey: AgeGate.bandKey), "13-17")
        XCTAssertFalse(d.bool(forKey: "onboarded"))
        // The next start: the erase runs once more and the note goes.
        d.set("x", forKey: "writtenBackBeforeClosing")
        XCTAssertTrue(TeenSignOut.eraseSettings(d, domain: suite, pending: false))
        XCTAssertEqual(Set((d.persistentDomain(forName: suite) ?? [:]).keys), [AgeGate.bandKey, AgeGate.checkedKey, AgeGate.sourceKey, "onboarded"])
    }

    func testNothingIsErasedOutsideTeenMode() throws {
        let d = try XCTUnwrap(UserDefaults(suiteName: suite))
        d.set("18+", forKey: AgeGate.bandKey); d.set("Ana", forKey: "name"); d.set(true, forKey: TeenSignOut.pendingKey)
        XCTAssertFalse(TeenSignOut.eraseSettings(d, domain: suite, pending: true))
        XCTAssertEqual(d.string(forKey: "name"), "Ana")
        XCTAssertEqual(d.string(forKey: AgeGate.bandKey), "18+")
        XCTAssertNil(d.object(forKey: TeenSignOut.pendingKey))
    }

    func testFoldersAreEmptiedButKept() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent("teenSignOut-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: home) }
        let folders = TeenSignOut.folders(home: home)
        XCTAssertEqual(folders.map { (u: URL) -> String in u.lastPathComponent }, ["Documents", "Application Support", "Caches", "tmp"])
        for f in folders {
            try fm.createDirectory(at: f.appendingPathComponent("sub", isDirectory: true), withIntermediateDirectories: true)
            try Data("x".utf8).write(to: f.appendingPathComponent("sub/notes.json"))
            try Data("x".utf8).write(to: f.appendingPathComponent("cycle.plist"))
        }
        try fm.createDirectory(at: home.appendingPathComponent("Library/Preferences"), withIntermediateDirectories: true)
        for f in folders { TeenSignOut.empty(f) }
        for f in folders {
            XCTAssertTrue(fm.fileExists(atPath: f.path), f.path)
            XCTAssertEqual(try fm.contentsOfDirectory(atPath: f.path), [], f.path)
        }
        XCTAssertTrue(fm.fileExists(atPath: home.appendingPathComponent("Library/Preferences").path), "settings go through UserDefaults")
    }

    // MARK: Age band rules

    /// With the band kept, the gate doesn't ask again, and neither typing nor a store answer moves a teen to adult: only
    /// the server's 18 check (`.raised`) does.
    func testAKeptTeenBandCantBecomeAdultByAnsweringAgain() {
        AgeGate.record(.teen, source: .typed)
        XCTAssertFalse(AgeGate.needsCheck, "the gate comes back already answered")
        XCTAssertEqual(AgeGate.record(.adult, source: .typed), .teen)
        XCTAssertEqual(AgeGate.record(.adult, source: .store), .teen)
        XCTAssertEqual(AgeGate.band, .teen)
        XCTAssertTrue(TeenProfile.isTeen)
        XCTAssertEqual(AgeGate.record(.adult, source: .raised), .adult)
    }

    func testLaunchFinishesTheEraseBeforeAnythingReadsSettings() throws {
        let app = try source("Sources/Core/HolyStepsApp.swift")
        let finish = try XCTUnwrap(app.range(of: "TeenSignOut.finishIfPending()"))
        let adopt = try XCTUnwrap(app.range(of: "AgeGate.adoptEarlierAnswer()\n"))
        let gate = try XCTUnwrap(app.range(of: "_gateOpen = State(initialValue: AgeGate.needsCheck || AgeGate.blocked)"))
        XCTAssertTrue(finish.lowerBound < adopt.lowerBound)
        XCTAssertTrue(finish.lowerBound < gate.lowerBound)
        // A registered account on a teen phone still moves to a fresh anonymous sign-in, keeping the phone's data.
        let server = try source("Sources/Core/TeenServer.swift")
        XCTAssertTrue(server.contains("reply[\"code\"] as? String == \"teen_needs_anonymous\", band.isTeen"))
        XCTAssertTrue(server.contains("case 200..<300:\n            AgeGate.record(.adult, source: .raised)"))
    }

    func testTeenProfileOffersItAndAsksFirst() throws {
        let profile = try source("Sources/Screens/ProfileView.swift")
        XCTAssertTrue(profile.contains("if TeenProfile.isTeen {\n                                item(\"rectangle.portrait.and.arrow.right\", TeenSignOut.rowTitle"))
        XCTAssertTrue(profile.contains(".alert(tr(TeenSignOut.title), isPresented: $confirmTeenSignOut)"))
        XCTAssertTrue(profile.contains("TeenSignOut.run(erase: { () -> Void in eraseThisPhone() })"))
        XCTAssertTrue(profile.contains("message: { Text(TeenSignOut.message()) }"))
        let run = try source("Sources/Core/TeenSignOut.swift")
        let body = try XCTUnwrap(run.components(separatedBy: "static func run(erase: () -> Void) -> Bool {").last?.components(separatedBy: "\n    }").first)
        let order = ["guard TeenProfile.isTeen", "Account.signOut()", "AccountStore.shared.forgetDeletedAccount()", "erase()",
                     "eraseStorage(pending: true)", "TeenSignedOutCover.show()"].map { (s: String) -> Int in
            body.range(of: s).map { (r: Range<String.Index>) -> Int in body.distance(from: body.startIndex, to: r.lowerBound) } ?? -1
        }
        XCTAssertFalse(order.contains(-1), "\(order)")
        XCTAssertEqual(order, order.sorted())
    }

    func testTheWordsSayWhatHappensInEnglishAndSpanish() throws {
        let all = TeenSignOut.explain.joined(separator: " ")
        for w in ["doesn't use an account", "erases everything HolySteps keeps on this iPhone", "cycle log", "notes", "progress",
                  "can't be brought back", "no backup", "App Store", "restore them", "stays in Teen Mode"] {
            XCTAssertTrue(all.contains(w), w)
        }
        XCTAssertNil(all.lowercased().range(of: "trial"))
        XCTAssertNil(all.range(of: #"\d{3}"#, options: .regularExpression), "no phone numbers")
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_teen.json"))
        let teenFile = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        for line in TeenSignOut.explain + [TeenSignOut.rowTitle, TeenSignOut.rowValue, TeenSignOut.title, TeenSignOut.confirm,
                                           TeenSignOut.doneTitle, TeenSignOut.doneBody, TeenSignOut.howToClose] {
            let es = try XCTUnwrap(teenFile[line], "no Spanish for \"\(line)\"")
            XCTAssertFalse(es.trimmingCharacters(in: .whitespaces).isEmpty, line)
        }
    }
}
