import Foundation
import SwiftUI
import StoreKit

/// Anonymous daily usage counts (owner, Dec 15 2026; format in audit/local-only/METRICS-API.md). The phone keeps daily
/// counters per feature in its sealed store and, once a day at a random time, sends one batch per finished day with no
/// id of any kind: no IDFV, IDFA, install id, account id or session id, and no time finer than the day.
///
///  - On by default in every country; a one-time, non-blocking notice says so, with "Turn off".
///  - Never in Teen Mode or a Kids Profile: nothing is even counted there.
///  - Cycle, pregnancy and journal: only the coarse "cycle_opened" / "journal_opened", never anything about content.
final class UsageCounts: @unchecked Sendable {
    static let shared = UsageCounts()

    static let enabledKey = "usageCounts.enabled"
    static let noticeKey = "usageCounts.noticeShown"
    static let countsKey = "usageCounts.days"
    static let sentKey = "usageCounts.sentThrough"
    static let sendAfterKey = "usageCounts.sendAfter"
    /// When a failed send may be tried again (epoch seconds): one try an hour, so a refusal doesn't repeat on every open.
    static let retryAfterKey = "usageCounts.retryAfter"
    /// The local day of the install's first launch, and the once-per-install memory (UsageEngine). Never sent.
    static let firstDayKey = "usageCounts.firstDay"
    static let engineKey = "usageCounts.engine"
    static let retryAfterSeconds: Double = 3600
    static let url = URL(string: AppLinks.site + "/holysteps/api/metrics/daily")!
    static let maxNames = 80
    static let maxCount = 999
    static let keepDays = 7

    let lock = NSLock()
    let d: UserDefaults
    private var sending = false

    init(defaults: UserDefaults = .hs) { d = defaults }

    /// Whether the age group has been answered (under 13 never is). The feature events wait for it, also for an install
    /// from before the age gate that is still in its grace (FirstRun): no band yet, so nothing is sent yet. Tests replace it.
    var ageKnown: () -> Bool = { AgeGate.band != nil }

    /// The person's switch (Settings → Privacy → "Share anonymous usage counts"). On unless they turned it off.
    var enabled: Bool {
        get { d.object(forKey: Self.enabledKey) == nil ? true : d.bool(forKey: Self.enabledKey) }
        set {
            d.set(newValue, forKey: Self.enabledKey)
            if !newValue {
                d.removeObject(forKey: Self.countsKey)
                d.removeObject(forKey: Self.retryAfterKey)
                // The campaign on file and the linked details (their ID is deleted on the server too) go with the counts.
                InstallCampaign.forget(d)
                LinkedUsage.shared.countsTurnedOff()
                if d === UserDefaults.hs { Task { @MainActor in
                    if SharedCounts.shared.choice == true { SharedCounts.shared.choose(false) }
                } }
                // What opened Plans and which purchase was started: not kept either (the once-per-install memory stays).
                lock.lock(); defer { lock.unlock() }
                var e = UsageEngine.from(stored: d.dictionary(forKey: Self.engineKey))
                e.src = nil; e.ck = nil; e.current = nil; e.locksThisOpen = []
                d.set(e.stored(), forKey: Self.engineKey)
            }
        }
    }

    /// Nothing is counted or sent in Teen Mode or while a Kids Profile is open.
    static var excluded: Bool { TeenProfile.isTeen || KidsMode.active }

    /// Pure (tested): the name a use is counted under. Anything about the cycle, pregnancy or fertility becomes the one
    /// coarse "cycle_opened"; anything about the journal becomes "journal_opened".
    static let areaFlags: Set<String> = ["cycle_opened", "baby_opened", "freedom_opened", "wellness_opened"]

    static func countedName(_ raw: String) -> String? {
        let k = FeatureUse.key(raw)
        guard !k.isEmpty else { return nil }
        let cycleWords = ["cycle", "period", "pregnan", "fertil", "ovulat", "postpartum", "bbt", "mucus", "contraction",
                          "kick", "birth_control", "her_cycle", "menstru", "pms", "loss"]
        if cycleWords.contains(where: { k.contains($0) }) { return "cycle_opened" }
        // Sensitive areas: one "opened" flag per area, never a sub-feature (owner, Dec 15).
        if ["baby", "infant", "diaper", "nursing", "breastfe", "bottle_feed", "newborn"].contains(where: { k.contains($0) }) { return "baby_opened" }
        if ["freedom", "porn", "urge", "relapse", "sobriety", "addiction", "temptation"].contains(where: { k.contains($0) }) { return "freedom_opened" }
        if ["wellness", "mood", "sleep", "skin", "body_energy", "body_basics", "symptom", "weight", "menopause", "anxiety"].contains(where: { k.contains($0) }) { return "wellness_opened" }
        if k.contains("journal") || k.contains("diary") { return "journal_opened" }
        return k
    }

    /// One use. Kept for today, capped; dropped while off, in Teen Mode or in a Kids Profile.
    func count(_ raw: String, day: String = AppStore.dayKey()) {
        guard enabled, !Self.excluded, let name = Self.countedName(raw) else { return }
        lock.lock(); defer { lock.unlock() }
        var all = (d.dictionary(forKey: Self.countsKey) as? [String: [String: Int]]) ?? [:]
        var today = all[day] ?? [:]
        guard today[name] != nil || today.count < Self.maxNames else { return }
        // The area flags are a once-a-day 0/1 "opened", never a count of what was done inside.
        today[name] = Self.areaFlags.contains(name) ? 1 : min(Self.maxCount, (today[name] ?? 0) + 1)
        all[day] = today
        d.set(all, forKey: Self.countsKey)
    }

    /// Pure (tested): the one request body for a day. Only these keys, never an id.
    static func payload(day: String, counts: [String: Int], version: String, osMajor: Int, country: String, paid: Bool) -> [String: Any] {
        ["day": day, "app": "ios", "ver": version, "os": String(osMajor), "cc": country, "plan": paid ? "paid" : "free",
         "counts": counts.mapValues { min(maxCount, max(0, $0)) }]
    }

    /// The App Store storefront country (two letters), else the phone's region; "ZZ" when unknown.
    static func country() async -> String {
        if let sf = await Storefront.current, let two = alpha2(fromAlpha3: sf.countryCode) { return two }
        return Locale.current.region?.identifier.uppercased() ?? "ZZ"
    }

    /// The storefront gives ISO alpha-3 codes; the batch uses alpha-2. nil for a code not in the table (then the region).
    static func alpha2(fromAlpha3 code: String) -> String? {
        let t: [String: String] = [
            "USA": "US", "CAN": "CA", "MEX": "MX", "GBR": "GB", "IRL": "IE", "DEU": "DE", "AUT": "AT", "CHE": "CH", "FRA": "FR",
            "ITA": "IT", "ESP": "ES", "PRT": "PT", "NLD": "NL", "BEL": "BE", "LUX": "LU", "DNK": "DK", "SWE": "SE", "NOR": "NO",
            "FIN": "FI", "ISL": "IS", "POL": "PL", "CZE": "CZ", "SVK": "SK", "HUN": "HU", "ROU": "RO", "BGR": "BG", "GRC": "GR",
            "HRV": "HR", "SVN": "SI", "EST": "EE", "LVA": "LV", "LTU": "LT", "MLT": "MT", "CYP": "CY", "AUS": "AU", "NZL": "NZ",
            "BRA": "BR", "ARG": "AR", "CHL": "CL", "COL": "CO", "PER": "PE", "VEN": "VE", "ECU": "EC", "GTM": "GT", "HND": "HN",
            "SLV": "SV", "NIC": "NI", "CRI": "CR", "PAN": "PA", "DOM": "DO", "PRI": "PR", "BOL": "BO", "PRY": "PY", "URY": "UY",
            "NGA": "NG", "GHA": "GH", "KEN": "KE", "ZAF": "ZA", "UGA": "UG", "TZA": "TZ", "ZMB": "ZM", "ZWE": "ZW", "ETH": "ET",
            "CMR": "CM", "CIV": "CI", "PHL": "PH", "IND": "IN", "KOR": "KR", "JPN": "JP", "SGP": "SG", "MYS": "MY", "IDN": "ID",
            "JAM": "JM", "TTO": "TT", "HTI": "HT", "BHS": "BS", "BRB": "BB",
        ]
        return t[code.uppercased()]
    }

    /// The days ready to send: finished, newer than a week, not sent yet. Pure (tested).
    static func readyDays(_ all: [String: [String: Int]], today: String, sentThrough: String?) -> [String] {
        let cutoff = AppStore.dayKey(Date().addingTimeInterval(-Double(keepDays) * 86400))
        return all.keys.filter { $0 < today && $0 >= cutoff && (sentThrough == nil || $0 > sentThrough!) && !(all[$0] ?? [:]).isEmpty }.sorted()
    }

    /// Once a day, after a random time past midnight that is chosen fresh each day (0-6 hours), sends each finished day.
    ///
    /// A day is proved to come from the real app (the integrity pass `X-HS-Integrity`, else a proof-of-work stamp
    /// `X-HS-Pow` for class "metrics") and is removed only after the server took it (204) or refused it for good (400).
    /// A 403 (integrity or update required, or a stamp that is too weak), 429, a server error or no answer keeps it for a
    /// later open (UsageLogic.decide). Before this, every answer under 500 removed the day, and the server answered 403
    /// to every batch because none carried proof, so nothing was ever stored.
    func sendIfDue(now: Date = Date()) {
        guard enabled, !Self.excluded else { return }
        let today = AppStore.dayKey(now)
        let todayStart = Calendar.current.startOfDay(for: now)
        var after = d.dictionary(forKey: Self.sendAfterKey) as? [String: Double] ?? [:]
        if after[today] == nil { after = [today: Double.random(in: 0...(6 * 3600))]; d.set(after, forKey: Self.sendAfterKey) }
        guard now.timeIntervalSince(todayStart) >= after[today] ?? 0 else { return }
        guard now.timeIntervalSince1970 >= d.double(forKey: Self.retryAfterKey) else { return }
        lock.lock()
        if sending { lock.unlock(); return }
        sending = true
        lock.unlock()
        Task {
            defer { self.lock.withLock { self.sending = false } }
            let all = (d.dictionary(forKey: Self.countsKey) as? [String: [String: Int]]) ?? [:]
            let days = Self.readyDays(all, today: today, sentThrough: d.string(forKey: Self.sentKey))
            guard !days.isEmpty else { prune(all, today: today); return }
            let version = ConfigGate.appVersion
            let os = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
            let cc = await Self.country()
            let paid = await MainActor.run { AccountStore.shared.hasAnyPlan }
            let pass = await Integrity.shared.current()
            for day in days {
                guard enabled, !Self.excluded else { return }
                let split = UsageLogic.split(all[day] ?? [:])
                // Nothing to report that day (only a marker): nothing to send, and nothing to keep.
                if split.counts.isEmpty && split.ev.isEmpty && split.att.isEmpty { d.set(day, forKey: Self.sentKey); continue }
                let att = AttributionLogic.body(ev: split.att, memo: InstallCampaign.load(d), now: Date().timeIntervalSince1970)
                let seg = await UsageEvents.segments(day: day)
                let body = UsageLogic.body(day: day, counts: split.counts, version: version, osMajor: os, country: cc, paid: paid,
                                           seg: seg, ev: split.ev, hr: split.hr, crash: split.crash, att: att)
                guard let data = try? JSONSerialization.data(withJSONObject: body) else { break }
                let decision = await Self.deliver(data, pass: pass, version: version)
                guard decision == .remove else {
                    d.set(Date().timeIntervalSince1970 + Self.retryAfterSeconds, forKey: Self.retryAfterKey)
                    break
                }
                d.set(day, forKey: Self.sentKey)
            }
            prune((d.dictionary(forKey: Self.countsKey) as? [String: [String: Int]]) ?? [:], today: today)
        }
    }

    /// One batch to the server (see UsageLogic.deliver): the integrity pass when there is one, else a proof-of-work stamp.
    static func deliver(_ data: Data, pass: String?, version: String) async -> UsageLogic.Decision {
        await UsageLogic.deliver(data, to: url, pass: pass, version: version, send: UsageCounts.perform)
    }

    /// The real network call: no cookies, no credentials, no cache.
    static func perform(_ r: URLRequest) async -> (Int?, Data?) {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false
        c.httpCookieStorage = nil
        c.urlCredentialStorage = nil
        c.urlCache = nil
        guard let (data, resp) = try? await URLSession(configuration: c).data(for: r) else { return (nil, nil) }
        return ((resp as? HTTPURLResponse)?.statusCode, data)
    }

    /// Drops days already sent or older than a week.
    private func prune(_ all: [String: [String: Int]], today: String) {
        let sent = d.string(forKey: Self.sentKey) ?? ""
        let cutoff = AppStore.dayKey(Date().addingTimeInterval(-Double(Self.keepDays) * 86400))
        lock.lock(); defer { lock.unlock() }
        let kept = all.filter { $0.key == today || ($0.key > sent && $0.key >= cutoff) }
        d.set(kept, forKey: Self.countsKey)
    }
}

/// The one-time, non-blocking notice on first launch (owner, Dec 15): usage counts are on, with "Turn off".
struct UsageCountsNotice: ViewModifier {
    @SealedStorage(UsageCounts.noticeKey) private var shown = false
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if visible {
                    VStack(alignment: .leading, spacing: 10) {
                        T("HolySteps counts how often features are used, with nothing that identifies you. You can turn this off in Settings.")
                            .font(.hs(14)).foregroundStyle(HS.text)
                        HStack {
                            Button(tr("Turn off")) { UsageCounts.shared.enabled = false; close() }
                            Spacer()
                            Button(tr("OK")) { UsageEvents.step("notice_ok"); close() }.fontWeight(.semibold)
                        }
                        .font(.hs(15))
                    }
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 16).fill(HS.solidSurface))
                    .padding(.horizontal, 16).padding(.bottom, 90)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .accessibilityElement(children: .contain)
                }
            }
            .onAppear {
                // UI tests start from fresh data each run: the notice would sit over what they tap.
                guard !shown, !UsageCounts.excluded, !ProcessInfo.processInfo.arguments.contains("-uiTestAcceptLegal") else { return }
                withAnimation(.easeOut.delay(1.5)) { visible = true }
            }
    }

    private func close() {
        shown = true
        withAnimation { visible = false }
    }
}

extension View {
    func usageCountsNotice() -> some View { modifier(UsageCountsNotice()) }
}

/// Settings → Privacy → "Share anonymous usage counts".
struct UsageCountsToggle: View {
    @State private var on = UsageCounts.shared.enabled
    var body: some View {
        Toggle(isOn: Binding(get: { on }, set: { on = $0; UsageCounts.shared.enabled = $0 })) {
            VStack(alignment: .leading, spacing: 3) {
                T("Share anonymous usage counts").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                T("Once a day, how often features were used, with nothing that identifies you. Never from Teen Mode or a Kids Profile.")
                    .font(.hs(12)).foregroundStyle(HS.textMuted)
            }
        }
        .disabled(UsageCounts.excluded)
    }
}
