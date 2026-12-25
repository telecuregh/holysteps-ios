import Foundation

/// Anonymous usage counts, v2: which features are opened and used, where plan locks show, which feature opened Plans,
/// checkouts and purchases, handled errors, slow screens, failed requests and crashes. Spec: analytics-events.md; the
/// rules and the lists are in UsageEventsLogic.swift (tested). This file only connects the app to them.
///
/// The same rules as the daily counts (UsageCounts):
///  - nothing while "Share anonymous usage counts" is off, in Teen Mode or a Kids Profile, or before the age is known
///    (every call goes through `UsageCounts.record`, which checks all of that);
///  - a wellness area is a yes/no "opened" a day: no use, no hour (UsageLogic.event / hour enforce it);
///  - labels and counts only: never a title typed by a person, an entry, a value, an id, or a number other than a count;
///  - kept on this phone (sealed) and sent once a day with the counts, with no time finer than the day except the hour of
///    day histogram.
enum UsageEvents {
    // MARK: Gate

    /// Debounce: the same screen reported twice within two seconds is one open (a link opens it and its tile appears).
    private static let gate = NSLock()
    nonisolated(unsafe) private static var lastScreen: (id: String, at: Date)?
    nonisolated(unsafe) private static var lastAppOpen = Date.distantPast
    static let debounceSeconds: Double = 2
    static let appOpenDebounceSeconds: Double = 60

    private static var hour: Int { Calendar.current.component(.hour, from: Date()) }
    private static var now: Double { Date().timeIntervalSince1970 }

    // MARK: App and screens

    /// The app opened or came back to the front. Also keeps the install's first local day (never sent: only its bucket).
    static func appOpened() {
        guard AppTelemetry.running else { return }
        gate.lock()
        let again = Date().timeIntervalSince(lastAppOpen) < appOpenDebounceSeconds
        if !again { lastAppOpen = Date() }
        gate.unlock()
        guard !again else { return }
        let h = hour
        UsageCounts.shared.record { e, day in e.appOpen(hour: h, &day) }
        UsageCounts.shared.noteFirstDay()
    }

    /// A screen opened (once per navigation to it), by the feature it is. nil: no id fits, nothing is counted.
    static func screenOpened(_ feature: String?) {
        guard AppTelemetry.running, let id = feature else { return }
        gate.lock()
        if let l = lastScreen, l.id == id, Date().timeIntervalSince(l.at) < debounceSeconds { gate.unlock(); return }
        lastScreen = (id, Date())
        gate.unlock()
        let h = hour, t = now
        if id != "bible" && id != "devotion" { Task { @MainActor in await SharedCounts.shared.send(id) } }
        LinkedUsage.shared.screenOpened(id)   // only when "Screens and features I use" is on (never a route's arguments)
        UsageCounts.shared.record { e, day in
            e.screenOpen(id, hour: h, &day)
            // Plans opened: attributed to the screen shown before it.
            if id == "plans" { e.plansOpened(now: t, &day) }
        }
    }

    /// From a screen's key ("bible_reader", "sanctuary", "paywall"…).
    static func screen(key: String) { screenOpened(UsageLogic.feature(forKey: key)) }

    /// From a title (search, tool tiles, Home, Profile rows, reminders).
    static func screen(title: String) {
        screenOpened(UsageLogic.feature(forTitle: title) ?? UsageLogic.feature(forKey: AppTelemetry.titles[title] ?? title))
    }

    /// A tab was chosen. Faith's sections count as the area they open (Pray, Bible, Listen, Mind, Together).
    static func tab(_ i: Int, faithSection: Int = 0) {
        let d = UserDefaults.hs
        switch i {
        case 0: screenOpened("home")
        case 1:
            if ContentMode.current == .wellness { screenOpened("wellness_tab") }
            else if faithSection != 0 { screen(key: AppTelemetry.faithSectionName(faithSection)) }
            else { screenOpened("faith_tab") }
        case 2: screenOpened("fitness_tab")
        case 3: screen(key: AppTelemetry.tabName(3, male: d.string(forKey: "gender") == "male", postMenopause: d.string(forKey: "lifeStage") == "POSTMENOPAUSE"))
        default: screenOpened("profile")
        }
    }

    /// Faith's section changed while Faith was showing.
    static func faithSection(_ i: Int) { tab(1, faithSection: i) }

    // MARK: Use, locks, plans, purchases

    /// Something saved or done in a feature (an entry logged, a session finished, a sermon played). A wellness area never
    /// counts a use (UsageLogic.event drops it).
    static func use(_ feature: String?) {
        guard let id = feature else { return }
        UsageCounts.shared.record { e, day in e.use(id, &day) }
    }

    /// A plan lock was shown on a paid feature (the paywall card, the full-screen lock, a locked tile tapped, Plans opened
    /// for that feature): once per screen open.
    static func upgrade(_ source: String) {
        guard ["sleep","treadmill","widgets"].contains(source) else { return }
        UsageCounts.shared.record { e, day in e.lock(source, &day) }
    }

    static func lock(_ paid: Feature?) {
        guard let paid, let id = UsageLogic.feature(forPaidFeature: paid.rawValue) else { return }
        UsageCounts.shared.record { e, day in e.lock(id, &day) }
    }

    /// The purchase flow (the StoreKit sheet) is about to start for a store item such as "faith_yearly".
    static func checkoutStarted(item: String) {
        let t = now
        UsageCounts.shared.record { e, day in e.checkoutStarted(item: item, now: t, &day) }
    }

    /// StoreKit finished the purchase and it verified.
    static func purchased() {
        let t = now
        UsageCounts.shared.record { e, day in e.purchased(now: t, &day) }
    }

    /// A once-per-install milestone ("first_backup", "first_reminder", "notice_ok").
    static func step(_ id: String) {
        UsageCounts.shared.record { e, day in e.step(id, &day) }
    }

    // MARK: Errors, slow screens, failed requests, crashes

    /// A handled problem (FeatureUse.problem): on the feature it names, else the screen shown. No detail is kept.
    static func problem(kind: String) {
        let id = UsageLogic.feature(forProblem: kind)
        UsageCounts.shared.record { e, day in e.problem(id, &day) }
    }

    /// A screen that showed its content [since] a moment ago: counted when it took more than 1500 ms.
    static func slow(_ feature: String?, since start: Date) {
        guard let id = feature else { return }
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        guard ms > UsageLists.slowMs else { return }
        UsageCounts.shared.record { e, day in e.slow(id, ms: ms, &day) }
    }

    /// A request to HolySteps' API ended: a network error or a 5xx counts as a failed request on its route. Only the
    /// route (relay, rooms, ai…) is kept, never the address, a parameter or the answer.
    static func requestEnded(_ url: URL?, status: Int?, failed: Bool) {
        guard let url, url.host == URL(string: AppLinks.site)?.host else { return }
        guard failed || (status ?? 0) >= 500, let route = UsageLogic.route(forPath: url.path) else { return }
        UsageCounts.shared.record { e, day in e.failed(route: route, &day) }
    }

    /// Runs a request and notes it when it failed (a network error or a 5xx). The request and answer are untouched.
    static func watch(_ r: URLRequest, _ run: () async throws -> (Data, URLResponse)) async throws -> (Data, URLResponse) {
        do {
            let out = try await run()
            requestEnded(r.url, status: (out.1 as? HTTPURLResponse)?.statusCode, failed: false)
            return out
        } catch {
            if (error as? URLError)?.code != .cancelled { requestEnded(r.url, status: nil, failed: true) }
            throw error
        }
    }

    /// MetricKit delivered a crash diagnostic for a window ending at [end]: the day it fell on is not crash-free. Needs no
    /// opt-in for crash reports of their own (CrashReports): it is one yes/no for the day, with no detail.
    static func crashed(windowEnd end: Date) {
        let day = AppStore.dayKey(min(end, Date()))
        UsageCounts.shared.record(on: day) { e, d in e.crashed(&d) }
    }

    // MARK: Segments (computed here, never an id)

    /// The segment labels for a batch's day: plan group, content mode, language and install age.
    static func segments(day: String) async -> [String: String] {
        let (items, running, lang) = await MainActor.run {
            (StoreKitManager.shared.ownedItems, Set(AccountStore.shared.runningPlans.map(\.rawValue)), I18n.shared.language)
        }
        return [
            "pid": UsageLogic.pid(items: items, running: running),
            "mode": ContentMode.current == .wellness ? "wellness" : "faith",
            "lang": UsageLogic.lang(lang),
            "age": UsageLogic.ageBucket(day: day, firstDay: UsageCounts.shared.firstDay),
        ]
    }
}

extension UsageCounts {
    /// Runs [change] on [day]'s counts and on the once-per-install memory, and saves them. Does nothing while the person's
    /// switch is off, in Teen Mode, in a Kids Profile, or before the age gate was answered.
    func record(on day: String = AppStore.dayKey(), _ change: (inout UsageEngine, inout [String: Int]) -> Void) {
        guard enabled, !Self.excluded, ageKnown() else { return }
        lock.lock(); defer { lock.unlock() }
        var all = (d.dictionary(forKey: Self.countsKey) as? [String: [String: Int]]) ?? [:]
        var today = all[day] ?? [:]
        var engine = UsageEngine.from(stored: d.dictionary(forKey: Self.engineKey))
        let (before, was) = (today, engine)
        change(&engine, &today)
        // The campaign counts (only with a campaign on file) and the linked details (only when allowed) follow the same events.
        let events = today
        var memo = InstallCampaign.load(d)
        let memoBefore = memo
        let kinds = AttributionLogic.kinds(before: before, after: today)
        if !kinds.isEmpty { AttributionLogic.add(kinds, to: &today, memo: &memo, now: Date().timeIntervalSince1970) }
        if memo != memoBefore { InstallCampaign.save(memo, d) }
        LinkedUsage.shared.observe(before: before, after: events, screen: engine.current)
        if today != before { all[day] = today; d.set(all, forKey: Self.countsKey) }
        if engine != was { d.set(engine.stored(), forKey: Self.engineKey) }
    }

    /// The local day of the first launch (kept on this phone only; the batch carries just the age bucket).
    var firstDay: String? { d.string(forKey: Self.firstDayKey) }

    /// Saves the first local day once: the install date when the phone knows it, else today.
    func noteFirstDay() {
        guard enabled, !Self.excluded, ageKnown(), firstDay == nil else { return }
        d.set(AppStore.dayKey(AppTelemetry.installedAt()), forKey: Self.firstDayKey)
    }
}
