import Foundation

/// Teen Mode's bundled content (audit/teen/content, built by teen_build.py), shipped as Resources/teen_<pack>_<lang>.json.
/// Everything is read from the app itself: no network, works offline. Spanish falls back to English per pack.
enum TeenContent {
    // MARK: Narrated packs ("narrated_script_v2")
    struct Session: Decodable, Identifiable, Hashable {
        let id: String
        let title: String
        var group: String? = nil
        var subtitle: String? = nil
        var day: Int? = nil
        var series: String? = nil
        let minutes: Int
        let free: Bool
        var plan: String? = nil
        var verses: [String]? = nil
        var review: String? = nil
        let script: String
    }
    struct NarratedPack: Decodable {
        let pack: String
        let title: String
        var about: String? = nil
        var plan_when_locked: String? = nil
        var kind: String? = nil
        var review: String? = nil
        let studies: [Session]
    }

    // MARK: Card packs ("cards_v1", the Ready puberty guide)
    struct Card: Decodable, Identifiable, Hashable {
        let id: String
        let section: String
        let title: String
        var `for`: String? = nil
        let body: String
        var sources: [String]? = nil
        var review: String? = nil
    }
    struct CardPack: Decodable {
        let pack: String
        var title: String? = nil
        var about: String? = nil
        var sections: [String]? = nil
        let cards: [Card]
    }

    // MARK: Day packs ("daily_prompts_v1": Phone Fast, Walk & Pray)
    struct Day: Decodable, Identifiable, Hashable {
        let id: String
        let day: Int
        let title: String
        let free: Bool
        var plan: String? = nil
        var verse: String? = nil
        var theme: String? = nil
        var challenge: String? = nil
        var walk: String? = nil
        var review: String? = nil
        let prompts: [Prompt]
    }
    /// One prompt of a day: "start", "verse", "middle", "end" (Walk & Pray) or "text", "prayer" (Phone Fast).
    struct Prompt: Decodable, Hashable {
        let kind: String
        let text: String
        /// Faith content, left out when Faith in Fitness is Off.
        var isFaith: Bool { kind == "verse" || kind == "prayer" }
    }
    struct DayPack: Decodable {
        let pack: String
        var title: String? = nil
        var about: String? = nil
        var free_days: Int? = nil
        var plan_when_locked: String? = nil
        var faith_in_fitness_off: String? = nil
        let days: [Day]
    }

    // MARK: Teen sermon topics ("sermon_topics_v1")
    struct Topic: Decodable, Identifiable, Hashable {
        let id: String
        let title: String
        var summary: [String]? = nil
        var bible_stories: [String]? = nil
        var key_verses: [String]? = nil
        var real_life: [String]? = nil
        var takeaways: [String]? = nil
    }
    struct TopicPack: Decodable {
        let pack: String
        var title: String? = nil
        var about: String? = nil
        let topics: [Topic]
    }

    /// The narrated packs, in the order the hub lists them.
    static let gracePack = "grace_for_teens"
    static let bodyImagePack = "body_image"
    static let seasonPacks = ["season_school_week", "season_finals_week", "season_game_day", "season_tryouts", "season_team_losses"]
    /// Sports seasons are faith content: hidden when Faith in Fitness is Off (teen_build.py notes).
    static let faithFitnessPacks: Set<String> = ["season_game_day", "season_tryouts", "season_team_losses"]
    static let examPack = "exam_week_calm"
    static let sleepPack = "teen_sleep"
    static let readyPack = "ready_puberty_guide"
    static let phoneFastPack = "phone_fast"
    static let walkPrayPack = "walk_and_pray"
    static let sermonTopicsPack = "teen_sermon_topics"

    /// The teen health guides a clinician signs off in the console (teenCore.ts TEEN_HEALTH_ITEMS: the Ready puberty and
    /// first-period guide, body image, teen sleep). Until that sign-off is recorded they are left out of Teen Mode
    /// altogether: no screen, row, tile or search result leads to them, and no "Awaiting medical review" line is shown.
    static let healthGuidePacks: Set<String> = [readyPack, bodyImagePack, sleepPack]

    /// THE switch for those guides: on only once the console records the clinician sign-off, that is, the teen content
    /// profile (GET /teen/content, cached by TeenServer.refreshContentProfile) names a reviewer and marks every teen
    /// health item reviewed. Nothing cached (first launch, offline) keeps them hidden. No build is needed to flip it.
    static var healthGuidesSignedOff: Bool { signedOff(UserDefaults.standard.data(forKey: TeenServer.reviewKey)) }

    /// Pure (TeenHealthGuideTests): the cached profile shows a named reviewer and every listed item "reviewed".
    static func signedOff(_ data: Data?) -> Bool {
        guard let data, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let h = j["health"] as? [String: Any], let r = h["reviewer"] as? [String: Any],
              let name = r["name"] as? String, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let items = h["items"] as? [[String: Any]], !items.isEmpty else { return false }
        return items.allSatisfy { (item: [String: Any]) -> Bool in (item["status"] as? String) == "reviewed" }
    }

    /// Whether Teen Mode may show [pack] now: everything except the health guides, and those once signed off.
    static func shows(_ pack: String) -> Bool { !healthGuidePacks.contains(pack) || healthGuidesSignedOff }

    static var allPackNames: [String] {
        [gracePack, bodyImagePack] + seasonPacks + [examPack, sleepPack, readyPack, phoneFastPack, walkPrayPack, sermonTopicsPack]
    }

    static func fileName(_ pack: String, _ lang: String) -> String { "teen_\(pack)_\(lang).json" }

    private static func data(_ pack: String, lang: String = I18n.shared.spanish ? "es" : "en") -> Data? {
        Bundle.main.resourceData(fileName(pack, lang)) ?? (lang == "en" ? nil : Bundle.main.resourceData(fileName(pack, "en")))
    }

    static func narrated(_ pack: String, lang: String? = nil) -> NarratedPack? {
        let d = lang.map { data(pack, lang: $0) } ?? data(pack)
        return d.flatMap { try? JSONDecoder().decode(NarratedPack.self, from: $0) }
    }
    static func cards(_ pack: String = readyPack, lang: String? = nil) -> CardPack? {
        let d = lang.map { data(pack, lang: $0) } ?? data(pack)
        return d.flatMap { try? JSONDecoder().decode(CardPack.self, from: $0) }
    }
    static func days(_ pack: String, lang: String? = nil) -> DayPack? {
        let d = lang.map { data(pack, lang: $0) } ?? data(pack)
        return d.flatMap { try? JSONDecoder().decode(DayPack.self, from: $0) }
    }
    static func topics(lang: String? = nil) -> TopicPack? {
        let d = lang.map { data(sermonTopicsPack, lang: $0) } ?? data(sermonTopicsPack)
        return d.flatMap { try? JSONDecoder().decode(TopicPack.self, from: $0) }
    }

    /// The Ready guide's sections by their ids, as people read them.
    static let sectionTitles: [String: String] = [
        "whats_normal": "What's normal", "cycle_basics": "Cycle basics", "products": "Period products",
        "pms_and_cramps": "PMS and cramps", "school_and_sports": "School and sports", "first_years": "The first years",
        "when_to_talk": "When to talk to someone",
    ]
    static func sectionTitle(_ id: String) -> String { sectionTitles[id] ?? id.replacingOccurrences(of: "_", with: " ").capitalized }

    /// Which plan a locked item needs (Faith, Fitness, Wellness), from the content's own "plan" field.
    static func plan(_ raw: String?) -> Plan? { raw.flatMap { Plan(rawValue: $0) } }

    /// Whether a session or day is open: free ones always; the rest with the plan it names.
    @MainActor static func isOpen(free: Bool, plan raw: String?) -> Bool {
        if free { return true }
        guard let p = plan(raw) else { return true }
        let a = AccountStore.shared
        // No Firebase file (a development build): everything open, like canUse.
        return !a.configured || a.runningPlans.contains(p) || a.hasAnyPlan && a.runningPlans.isEmpty
    }

    /// Cards in Ready for this person: "girls", "boys" or "all" (both sexes get a respectful version of the other's basics).
    static func cardsFor(gender: String, in pack: CardPack) -> [Card] { pack.cards }

    /// The script split into paragraphs to read or show.
    /// Grace's pause tags ("[PAUSE 5]") are timing for the narration, never shown or read out as words.
    static func paragraphs(_ script: String) -> [String] {
        spoken(script).components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
    static func spoken(_ script: String) -> String {
        script.replacingOccurrences(of: #"\[PAUSE \d+\]"#, with: "", options: [.regularExpression, .caseInsensitive])
    }
}
