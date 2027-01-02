import XCTest
@testable import HolySteps

final class HomeLayoutTests: XCTestCase {
    func testExplicitRouteOpensOutsideFocusWithoutAddingABarButton() {
        let opened = RootTabs(focus: 1, teen: false, target: 2, routedFocus: 1)
        XCTAssertEqual(opened.active, 2)
        XCTAssertEqual(opened.bar, [0, 1, 4])
        XCTAssertEqual(opened.pages, [0, 1, 2, 4])
        let home = RootTabs(focus: 1, teen: false, target: 0, routedFocus: nil)
        XCTAssertEqual(home.active, 0)
        XCTAssertEqual(home.pages, opened.bar)
    }

    func testFocusChangesAndStartupDoNotRevealUnrequestedTabs() {
        XCTAssertEqual(RootTabs(focus: 1, teen: false, target: 2, routedFocus: nil).active, 0)
        XCTAssertEqual(RootTabs(focus: 3, teen: false, target: 2, routedFocus: 1).active, 0)
        XCTAssertEqual(RootTabs(focus: 3, teen: false, target: 4, routedFocus: 1).active, 4)
        XCTAssertEqual(RootTabs(focus: 3, teen: false, target: 9, routedFocus: 3).active, 0)
        XCTAssertEqual(RootTabs(focus: 1, teen: true, target: 2, routedFocus: nil).bar, Array(0..<5))
        XCTAssertEqual(RootTabs(focus: 0, teen: false, target: 3, routedFocus: nil).pages, Array(0..<5))
    }

    func testOrderAndModeFiltering() {
        let raw = "walk,devotion,prayer,walk,unknown,week"
        XCTAssertEqual(HomeBlock.read(raw, faith: true), [.walk,.devotion,.prayer,.week])
        XCTAssertEqual(HomeBlock.read(raw, faith: false), [.walk,.week])
        XCTAssertEqual(HomeBlock.read("bible,verse,season", faith: false), HomeBlock.defaults)
        XCTAssertEqual(HomeBlock.read("", faith: true), HomeBlock.defaults)
    }

    func testMigrationKeepsCustomOrderAndHonorsExplicitVisionOptOut() {
        XCTAssertEqual(HomeBlock.layout("", faith: true, legacyPinned: nil), [.progress, .vision])
        XCTAssertEqual(HomeBlock.layout("", faith: false, legacyPinned: true), [.progress, .vision])
        XCTAssertEqual(HomeBlock.layout("", faith: true, legacyPinned: false), [.progress])
        let legacy = "sleep,bible,walk,sleep,unknown"
        XCTAssertEqual(HomeBlock.layout(legacy, faith: true, legacyPinned: nil), [.progress, .vision, .sleep, .bible, .walk])
        XCTAssertEqual(HomeBlock.layout(legacy, faith: false, legacyPinned: false), [.progress, .sleep, .walk])
    }

    func testMovesAndSavedLayoutsNeverReinsertRemovedSections() {
        let items: [HomeBlock] = [.progress, .vision]
        XCTAssertEqual(HomeBlock.move(items, index: 1, delta: -1), [.vision, .progress])
        XCTAssertEqual(HomeBlock.move(items, index: 1, delta: 1), items)
        XCTAssertEqual(HomeBlock.move(items, index: 0, delta: -1), items)
        let layouts: [[HomeBlock]] = [[.vision], [.progress], [.week], [.vision, .progress]]
        for layout in layouts {
            let raw = HomeBlock.encode(layout)
            XCTAssertEqual(HomeBlock.layout(raw, faith: true, legacyPinned: false), layout)
            XCTAssertEqual(HomeBlock.layout(raw, faith: false, legacyPinned: true), layout)
        }
    }

    func testCycleFollowsTrackingUntilExplicitChoiceAndOtherChoicesSurvive() {
        let initial: Set<HomeMetric> = [.fitness, .faith, .wellness]
        XCTAssertEqual(HomeMetric.read("", includeCycle: false), initial)
        let automatic = HomeMetric.toggle("", metric: .fitness, enabled: false, includeCycle: false)
        XCTAssertEqual(HomeMetric.read(automatic, includeCycle: false), [.faith, .wellness])
        XCTAssertEqual(HomeMetric.read(automatic, includeCycle: true), [.faith, .wellness, .cycle])
        let off = HomeMetric.toggle(automatic, metric: .cycle, enabled: false, includeCycle: true)
        let edited = HomeMetric.toggle(off, metric: .fitness, enabled: true, includeCycle: false)
        XCTAssertEqual(HomeMetric.read(edited, includeCycle: true), initial)
        let on = HomeMetric.toggle(edited, metric: .cycle, enabled: true, includeCycle: false)
        XCTAssertEqual(HomeMetric.read(on, includeCycle: false), Set(HomeMetric.allCases))
        XCTAssertEqual(HomeMetric.read("unknown", includeCycle: false), initial)
    }

    func testHomeSettingsCanBeBackedUpWithoutLinkingFeaturedGoalsToComputer() {
        for mode in ["faith", "wellness"] {
            for key in ["homeLayout.", "homeMetrics.", "homeGoal."] {
                XCTAssertFalse(Backup.isDeviceKey(key + mode))
                XCTAssertTrue(Backup.isLinkExcludedKey(key + mode))
            }
            XCTAssertEqual(SealedDefaults.dataClass(for: "homeGoal." + mode), .fg)
        }
    }
}
