import XCTest
@testable import HolySteps

/// First-run steps (language, age gate, setup and its sex question) appear only on a new install (FirstRunMigration.swift).
final class FirstRunMigrationTests: XCTestCase {
    private func store() -> UserDefaults {
        let name = "firstrun.test.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    func testFreshInstallIsNew() {
        let d = store()
        FirstRun.migrate(defaults: d, uiTest: false, ready: true, pinLanguage: { XCTFail("a new install keeps its language screen") })
        XCTAssertEqual(d.string(forKey: FirstRun.installKey), "new")
    }

    func testEarlierUseIsExistingAndPinsTheLanguageOnce() {
        for set: (UserDefaults) -> Void in [{ $0.set(true, forKey: "onboarded") }, { $0.set("Ann", forKey: "name") },
                                            { $0.set("2026-12-08.1", forKey: "legalAcceptedVersion") }, { $0.set("male", forKey: "gender") },
                                            { $0.set(1990, forKey: "aiBirthYear") }, { $0.set("[]", forKey: "prayers") }] {
            let d = store(); set(d)
            var pinned = 0
            FirstRun.migrate(defaults: d, uiTest: false, ready: true, pinLanguage: { pinned += 1 })
            XCTAssertEqual(d.string(forKey: FirstRun.installKey), "existing")
            XCTAssertEqual(pinned, 1)
            FirstRun.migrate(defaults: d, uiTest: false, ready: true, pinLanguage: { pinned += 1 })   // decided once
            XCTAssertEqual(pinned, 1)
        }
    }

    func testExistingWithALanguageKeepsIt() {
        let d = store(); d.set(true, forKey: "onboarded"); d.set("de", forKey: "hs_lang")
        FirstRun.migrate(defaults: d, uiTest: false, ready: true, pinLanguage: { XCTFail("already chosen") })
        XCTAssertEqual(d.string(forKey: "hs_lang"), "de")
    }

    func testPlainSettingsAloneDoNotMakeAnInstallExisting() {
        // An iCloud device restore brings hs_lang and themeMode but no sealed data: a new phone for these purposes.
        let d = store(); d.set("es-419", forKey: "hs_lang"); d.set("dark", forKey: "themeMode")
        FirstRun.migrate(defaults: d, uiTest: false, ready: true, pinLanguage: {})
        XCTAssertEqual(d.string(forKey: FirstRun.installKey), "new")
    }

    func testUITestsAndAnUnreadableStoreDecideNothingWrong() {
        let a = store(); a.set(true, forKey: "onboarded")
        FirstRun.migrate(defaults: a, uiTest: true, ready: true, pinLanguage: { XCTFail("ui test") })
        XCTAssertEqual(a.string(forKey: FirstRun.installKey), "new")
        let b = store(); b.set(true, forKey: "onboarded")
        FirstRun.migrate(defaults: b, uiTest: false, ready: false, pinLanguage: { XCTFail("not readable") })
        XCTAssertNil(b.string(forKey: FirstRun.installKey))
    }

    func testTheDecisionIsNeverBackedUp() {
        for k in FirstRun.deviceKeys { XCTAssertTrue(Backup.isDeviceKey(k), k) }
    }

    func testLanguageKeyMatchesI18n() { XCTAssertEqual(I18nKeys.language, I18n.preferenceKey) }

    func testGraceNeverCoversAChildSignal() {
        XCTAssertTrue(FirstRunPlan.graceActive(install: "existing", bandPresent: false, everBlocked: false))
        XCTAssertFalse(FirstRunPlan.graceActive(install: "existing", bandPresent: false, everBlocked: true))
        XCTAssertFalse(FirstRunPlan.graceActive(install: "new", bandPresent: false, everBlocked: false))
        XCTAssertFalse(FirstRunPlan.graceActive(install: nil, bandPresent: false, everBlocked: false))
        XCTAssertFalse(FirstRunPlan.graceActive(install: "existing", bandPresent: true, everBlocked: false))
    }
}
