import XCTest
@testable import HolySteps

/// Setup asks Faith or Wellness first (as Android does). Wellness leaves out the faith questions, and its words, its
/// daily reminder and its goals carry no faith wording; Faith keeps its words exactly. Every line has Spanish.
final class SetupCopyTests: XCTestCase {
    private static let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    private static var repoRoot: URL { testsDir.deletingLastPathComponent().deletingLastPathComponent() }
    private func source(_ relative: String) throws -> String {
        try String(contentsOf: Self.repoRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    private static let faithWords = ["pray", "god", "bible", "verse", "scripture", "church", "devotion", "sermon", "faith",
                                     "brother", "sister", "jesus", "christ", "amen", "worship", "gospel", "rosary"]

    private func wellnessLines() -> [String] {
        let w = false
        var lines: [String] = [SetupCopy.tagline(faith: w), SetupCopy.genderSubtitle(faith: w), SetupCopy.womanBlurb(faith: w),
                               SetupCopy.manBlurb(faith: w), SetupCopy.nameSubtitle(faith: w, male: true), SetupCopy.nameSubtitle(faith: w, male: false),
                               SetupCopy.defaultName(faith: w, male: true), SetupCopy.defaultName(faith: w, male: false),
                               SetupCopy.fitnessPersonaBlurb(faith: w), SetupCopy.reminderTitle(faith: w), SetupCopy.reminderSubtitle(faith: w),
                               SetupCopy.dailyReminder(faith: w).title, SetupCopy.dailyReminder(faith: w).body,
                               SetupCopy.coachRow(faith: w), SetupCopy.startButton(faith: w)]
        lines += SetupCopy.features(faith: w)
        lines += Profile.goals(male: true, faith: w) + Profile.goals(male: false, faith: w)
        return lines
    }

    func testWellnessWordsHaveNoFaithWording() {
        for line in wellnessLines() {
            let lower = line.lowercased()
            for word in Self.faithWords { XCTAssertFalse(lower.contains(word), "\"\(word)\" in Wellness setup: \(line)") }
        }
        XCTAssertEqual(SetupCopy.reminderTitle(faith: false), "When should we\nremind you to move?")
        XCTAssertEqual(SetupCopy.dailyReminder(faith: false).title, "Your moment for you")
        XCTAssertEqual(SetupCopy.defaultName(faith: false, male: true), "Friend")
    }

    func testFaithWordsAreUnchanged() {
        XCTAssertEqual(SetupCopy.reminderTitle(faith: true), "When should we\nnudge you to pray?")
        XCTAssertEqual(SetupCopy.dailyReminder(faith: true).title, "Time with God")
        XCTAssertEqual(SetupCopy.dailyReminder(faith: true).body, "Your verse and today's prayer are ready.")
        XCTAssertEqual(SetupCopy.nameSubtitle(faith: true, male: true), "We'll use it to greet you each day, brother.")
        XCTAssertEqual(SetupCopy.defaultName(faith: true, male: false), "Sister")
        XCTAssertEqual(Profile.goals(male: false, faith: true).first, "🙏 Deepen my prayer life")
    }

    func testPricePickerMatchesSetupPreferences() {
        XCTAssertEqual(Profile.preferredPlans(male: false, faith: false, interests: [.fitness]), [.fitness])
        XCTAssertEqual(Profile.preferredPlans(male: true, faith: true, interests: [.fitness, .faith]), [.fitness, .faith])
        XCTAssertEqual(Profile.preferredPlans(male: false, faith: false, interests: [.mensHealth, .faith, .cycle]), [.cycle])
        XCTAssertTrue(Profile.preferredPlans(male: nil, faith: true, interests: []).isEmpty)
    }

    func testFitnessSetupHonorsSelectedInterests() {
        for interests: [EngagementStore.Persona] in [[.fitness], [.faith], [.faith, .fitness], [.mensHealth]] {
            XCTAssertFalse(OnboardingView.includesCycle(female: true, teen: false, interests: interests))
        }
        XCTAssertTrue(OnboardingView.includesCycle(female: true, teen: false, interests: [.cycle, .fitness]))
        XCTAssertFalse(OnboardingView.includesCycle(female: false, teen: false, interests: [.cycle]))
        for male in [false, true] {
            XCTAssertEqual(Profile.fittingPlans(male: male, goals: [], stepGoal: 5000, faith: false, interests: [.fitness]), [.fitness])
        }
    }

    func testWellnessSkipsTheFaithQuestions() {
        let faithSteps: Set<OnboardingView.Step> = [.faith, .tradition, .fitnessFaith]
        let wellness = OnboardingView.flow(faith: false, teen: false, female: true, postMenopause: false, skipBackup: false)
        XCTAssertTrue(faithSteps.isDisjoint(with: wellness))
        XCTAssertTrue(wellness.contains(.reminder))
        XCTAssertTrue(wellness.contains(.periodStart))
        let faith = OnboardingView.flow(faith: true, teen: false, female: true, postMenopause: false, skipBackup: false)
        XCTAssertTrue(faithSteps.isSubset(of: Set(faith)))
        // Faith is unchanged: every step, in order, as before.
        XCTAssertEqual(faith, OnboardingView.Step.allCases)
        // Men and teens in Wellness: still no faith questions.
        for (female, teen) in [(false, false), (true, true), (false, true)] {
            let f = OnboardingView.flow(faith: false, teen: teen, female: female, postMenopause: false, skipBackup: true)
            XCTAssertTrue(faithSteps.isDisjoint(with: f))
            XCTAssertFalse(f.contains(.email))
        }
    }

    func testWellnessNeverSuggestsTheFaithPlan() {
        let w = Profile.fittingPlans(male: false, goals: ["😴 Sleep better"], stepGoal: 8000, faith: false)
        XCTAssertFalse(w.contains(.faith))
        XCTAssertEqual(w, [.cycle])
        // Nothing else fits: Fitness, never an empty card.
        XCTAssertEqual(Profile.fittingPlans(male: nil, goals: [], stepGoal: 5000, faith: false), [.fitness])
        XCTAssertEqual(Profile.fittingPlans(male: true, goals: ["👣 Walk more every day"], stepGoal: 8000, faith: false), [.wellness, .fitness])
        // Faith mode as before.
        XCTAssertEqual(Profile.fittingPlans(male: false, goals: [], stepGoal: 8000), [.cycle, .faith])
    }

    /// The question is on the first page, Faith or Wellness, with the same choices as Android; the answer is saved.
    func testSetupAsksAndSavesTheChoice() throws {
        XCTAssertEqual(ContentMode.allCases, [.faith, .wellness])
        XCTAssertEqual(ContentMode.key, "contentMode")
        let src = try source("Sources/Screens/Onboarding.swift")
        XCTAssertTrue(src.contains("ForEach(ContentMode.allCases)"))
        XCTAssertTrue(src.contains("ContentMode.current = contentMode"))
        XCTAssertFalse(src.contains("Scaffold(title: \"When should we\\nnudge you to pray?\""), "the reminder question follows the mode")
    }

    /// Notifications follow the mode: the daily reminder's words, no prayer-streak nudge and no sermon reminder in Wellness.
    func testNotificationsFollowTheMode() throws {
        let onboarding = try source("Sources/Screens/Onboarding.swift")
        XCTAssertTrue(onboarding.contains("SetupCopy.dailyReminder(faith: ContentMode.isFaith)"))
        let nudges = try source("Sources/Core/DayAutomations.swift")
        XCTAssertTrue(nudges.contains("if ContentMode.isFaith, streakAtRisk("))
        let sermons = try source("Sources/Sermons/SermonViews.swift")
        XCTAssertTrue(sermons.contains("guard week.remind, ContentMode.isFaith else { return }"))
    }

    /// Wellness mode's second tab is Mind, never the Faith tab under another name; Home shows no Bible verse there.
    func testWellnessTabsHaveNoFaithScreens() throws {
        let tabs = try source("Sources/Screens/RootTabView.swift")
        XCTAssertTrue(tabs.contains("if contentMode == ContentMode.wellness.rawValue { MindView() } else { FaithView() }"))
        let home = try source("Sources/Screens/HomeView.swift")
        XCTAssertTrue(home.contains("if ContentMode.isFaith {\n                let v = todaysVerse(live.today)"))
        // The reflection on Mind is the coach's plain one, which has no faith words (FitnessFaithTests checks them all).
        XCTAssertEqual(FitnessFaith.effective(.wellness, .full), .off)
    }

    func testEveryNewSetupLineHasSpanish() {
        let table = I18n.Table.parse(I18n.spanishEntries())
        var lines: [String] = wellnessLines().filter { $0 != "Friend" }
        lines += [SetupCopy.modeQuestion, SetupCopy.modeSubtitle, SetupCopy.teenDataLine, SetupCopy.coachRow(faith: true)]
        lines += ContentMode.allCases.flatMap { [$0.label, $0.blurb] }
        // Setup shows each goal without its emoji.
        for g in Profile.goals(male: true, faith: true) + Profile.goals(male: false, faith: true) + Profile.goals(male: true, faith: false) + Profile.goals(male: false, faith: false) {
            let emoji = String(g.prefix { $0 != " " })
            lines.append(String(g.dropFirst(emoji.count + 1)))
        }
        for l in lines { XCTAssertNotEqual(table.translate(l, depth: 0), l, "no Spanish: \(l)") }
        XCTAssertEqual(table.translate("Friend", depth: 0), "Amigo")
    }

    // MARK: Teen setup

    /// Teen setup: no AI rows and no plans or prices on the last page, no sign-in or backup links, and one plain line on
    /// where a teen's data lives.
    func testTeenSetupHasNoAIRowsNoPricesAndSaysWhereDataLives() throws {
        let src = try source("Sources/Screens/Onboarding.swift")
        let start = try XCTUnwrap(src.range(of: "private var ready: some View {"))
        let end = try XCTUnwrap(src.range(of: "private func finish()", range: start.upperBound..<src.endIndex))
        let ready = String(src[start.upperBound..<end.lowerBound])
        for word in ["Faith Chat", "Coach chat", "chat", "AI ", "smart feature"] {
            XCTAssertFalse(ready.contains(word), "AI row in setup: \(word)")
        }
        // The plans and their prices are only in the branch Teen Mode doesn't take.
        let teen = try XCTUnwrap(ready.range(of: "if TeenProfile.isTeen {"))
        let other = try XCTUnwrap(ready.range(of: "} else {", range: teen.upperBound..<ready.endIndex))
        let teenBranch = ready[teen.upperBound..<other.lowerBound]
        XCTAssertTrue(teenBranch.contains("SetupCopy.teenDataLine"))
        XCTAssertFalse(teenBranch.contains("StorePrices"))
        XCTAssertFalse(teenBranch.contains("Plans made for you"))
        // Only the actual StoreKit picker should quote prices, including for adults.
        XCTAssertFalse(ready.contains("StorePrices.shared.shown"))
        XCTAssertFalse(ready.contains("_yearly"))
        let fits = try XCTUnwrap(ready.range(of: "Profile.fittingPlans("))
        XCTAssertGreaterThan(fits.lowerBound, other.lowerBound)
        // Both header and welcome actions must be inside the signed-out adult branch.
        XCTAssertTrue(src.contains("private var canOfferAccount: Bool { !TeenProfile.isTeen && !Account.status.signedIn }"))
        let offers = src.components(separatedBy: "if canOfferAccount {").dropFirst().map { branch in
            branch.components(separatedBy: "\n").prefix { $0.trimmingCharacters(in: .whitespaces) != "}" }.joined(separator: "\n")
        }
        XCTAssertEqual(offers.count, 2)
        for offer in offers { XCTAssertTrue(offer.contains("Button { signingIn = true }")) }
        XCTAssertTrue(offers.contains { $0.contains("Button { restoringBackup = true }") })
        XCTAssertEqual(src.components(separatedBy: "signingIn = true").count - 1, 2)
        XCTAssertEqual(src.components(separatedBy: "restoringBackup = true").count - 1, 1)
        let compact = src.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        XCTAssertTrue(compact.contains("guard !TeenProfile.isTeen, ExistingAccountSetup.skipsQuestions"))
        XCTAssertTrue(src.contains("if !TeenProfile.isTeen && Account.status.signedIn { Task { await Backup.backUpNow() } }"))
        for faith in [true, false] {
            let steps = OnboardingView.flow(faith: faith, teen: true, female: true, postMenopause: false, skipBackup: false)
            XCTAssertFalse(steps.contains(.email))
            XCTAssertEqual(steps.last, .ready)
        }
    }

    func testTeenDataLine() throws {
        XCTAssertTrue(SetupCopy.teenDataLine.contains("stays on this phone only"))
        XCTAssertTrue(SetupCopy.teenDataLine.contains("isn't backed up"))
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_cx.json"))
        let es = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        let spanish = try XCTUnwrap(es[SetupCopy.teenDataLine])
        XCTAssertTrue(spanish.contains("solo en este teléfono"))
        XCTAssertTrue(spanish.contains("no tiene copia de seguridad"))
    }

    /// Teen Mode never shows a website price (TEEN-CONTRACT): only the App Store's own, once it has loaded.
    @MainActor func testTeenNeverSeesWebsitePrices() {
        if StoreKitManager.shared.product(for: "faith_yearly") == nil {
            XCTAssertNil(StorePrices.shared.shown("faith_yearly", teen: true))
            XCTAssertNotNil(StorePrices.shared.shown("faith_yearly", teen: false))
        }
    }
}
