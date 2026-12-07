import SwiftUI

/// Android's WeekRecapOffer + WeekRecapCard: on the 6th day of a new account's first week, a short "Your week" card on
/// Home recaps the paid features the person actually used (from this phone's own log) and the plans that keep them,
/// with a button to the plans. It shows on that one day only, never says "trial", never says how long anything lasts or
/// mentions the free week, and is gone after the week. Nothing shows when nothing paid was used, or for anyone who
/// already has a plan of their own.
enum WeekRecap {
    static let showDay = 6
    private static let useKey = "weekRecap.uses"
    static let closedKey = "weekRecap.closed"

    /// One kind of paid thing: its words in Faith and in Calm mode, and the plan that keeps it (nil = any plan).
    struct Kind { let key, emoji, faithTitle, calmTitle: String; let plan: (_ male: Bool) -> Plan? }
    struct Used: Equatable { let key, emoji, title: String; let days: Int; let plan: Plan? }
    struct Offer { let used: [Used]; let plans: [Plan]; var complete: Bool { plans.count >= 2 } }

    private static let body: (Bool) -> Plan? = { male in male ? .wellness : .cycle }
    static let kinds: [Kind] = [
        Kind(key: "audio", emoji: "🎧", faithTitle: "Prayer and calm sessions", calmTitle: "Calm sessions") { _ in .faith },
        Kind(key: "sleep", emoji: "🌙", faithTitle: "Bible sleep stories", calmTitle: "Sleep stories") { _ in .faith },
        Kind(key: "journeys", emoji: "🧭", faithTitle: "Bible journeys", calmTitle: "Walking journeys") { _ in .faith },
        Kind(key: "verses", emoji: "📖", faithTitle: "Scripture memory", calmTitle: "Memory practice") { _ in .faith },
        Kind(key: "devotional", emoji: "📖", faithTitle: "Devotional plans", calmTitle: "Guided plans") { _ in .faith },
        Kind(key: "music", emoji: "🎶", faithTitle: "Hymns and worship songs", calmTitle: "Music") { _ in .faith },
        Kind(key: "prayer_walk", emoji: "👣", faithTitle: "Prayer walk map", calmTitle: "Kindness walk map") { _ in .faith },
        Kind(key: "coach", emoji: "💪", faithTitle: "Adaptive Coach", calmTitle: "Adaptive Coach") { _ in .fitness },
        Kind(key: "programs", emoji: "🏋️", faithTitle: "Workout programs", calmTitle: "Workout programs") { _ in .fitness },
        Kind(key: "form", emoji: "📷", faithTitle: "Camera Form Coach", calmTitle: "Camera Form Coach") { _ in .fitness },
        Kind(key: "trends", emoji: "📈", faithTitle: "Life and Health Trends", calmTitle: "Life and Health Trends", plan: body),
        Kind(key: "new_parents", emoji: "💛", faithTitle: "New-parent care", calmTitle: "New-parent care", plan: body),
        Kind(key: "baby", emoji: "🍼", faithTitle: "The baby tracker", calmTitle: "The baby tracker", plan: body),
        Kind(key: "skin_journal", emoji: "📓", faithTitle: "Skin journal patterns", calmTitle: "Skin journal patterns") { _ in .cycle },
        Kind(key: "chat", emoji: "💬", faithTitle: "Faith Chat", calmTitle: "Coach Chat") { _ in nil },
        Kind(key: "journal", emoji: "📓", faithTitle: "Your journal", calmTitle: "Your journal") { _ in nil },
    ]

    /// The screen titles (tool tiles, search, Home) that count as each kind.
    static let titles: [String: String] = [
        "Audio Sanctuary": "audio", "Spatial Sanctuary": "audio", "Anxious moments": "audio",
        "Bible Sleep Stories": "sleep", "Sleep stories": "sleep",
        "Bible Journeys": "journeys", "Walk through the Bible": "journeys",
        "Verse Memory": "verses", "Devotional Plans": "devotional",
        "Hymns": "music", "Gospel songs": "music", "Walking music": "music",
        "Prayer Walk Map": "prayer_walk",
        "Adaptive Coach": "coach", "Workout programs": "programs", "Form Coach": "form",
        "Life & Health Trends": "trends", "Life & health trends": "trends",
        "New parents": "new_parents", "Baby tracker": "baby", "Baby log": "baby",
        "Skin journal": "skin_journal", "Skin Journal": "skin_journal",
        "Faith Chat": "chat", "Faith Journal": "journal",
    ]

    /// A screen opened by its title (Learning.recordOpen). Only the kind and the time are kept, on this phone, for two weeks.
    static func noteOpen(_ title: String, at date: Date = Date()) {
        guard let k = titles[title] else { return }
        let d = UserDefaults.standard
        var all = (d.dictionary(forKey: useKey) as? [String: [Double]]) ?? [:]
        let t = date.timeIntervalSince1970, cut = t - 14 * 86400
        var list = (all[k] ?? []).filter { $0 >= cut }
        if !list.contains(where: { abs($0 - t) < 3600 }) { list.append(t) }
        all[k] = Array(list.suffix(40))
        d.set(all, forKey: useKey)
    }

    static func erase() {
        UserDefaults.standard.removeObject(forKey: useKey)
        UserDefaults.standard.removeObject(forKey: closedKey)
    }

    /// "Once" / "On 3 days".
    static func often(_ days: Int) -> String { days <= 1 ? tr("Once") : tr("On {0} days").replacingOccurrences(of: "{0}", with: "\(days)") }

    /// Day 1 is the day the week started.
    static func dayOf(start: Date, now: Date = Date()) -> Int {
        let cal = Calendar.current
        return (cal.dateComponents([.day], from: cal.startOfDay(for: start), to: cal.startOfDay(for: now)).day ?? -1) + 1
    }

    /// The recap from what was opened since the week started. nil when nothing paid was used.
    /// [opens]: kind → times (seconds); [activity]: ActivityLog's day keys → events.
    static func build(start: Date, now: Date, faith: Bool, male: Bool, opens: [String: [Double]], activity: [String: [String]]) -> Offer? {
        let cal = Calendar.current
        let startDay = cal.startOfDay(for: start)
        func dayIndex(_ d: Date) -> Int { cal.dateComponents([.day], from: startDay, to: cal.startOfDay(for: d)).day ?? -1 }
        var days: [String: Set<Int>] = [:]
        for (k, times) in opens {
            for t in times {
                let d = Date(timeIntervalSince1970: t)
                guard d >= start.addingTimeInterval(-60), d <= now else { continue }
                days[k, default: []].insert(dayIndex(d))
            }
        }
        // Sessions and stories actually played count too (ActivityLog).
        let fmt = DateFormatter(); fmt.calendar = Calendar(identifier: .gregorian); fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = .current; fmt.dateFormat = "yyyy-MM-dd"
        for (key, events) in activity {
            guard let d = fmt.date(from: key), d >= startDay, d <= now else { continue }
            if events.contains("prayerAudio") { days["audio", default: []].insert(dayIndex(d)) }
            if events.contains("sleepStory") { days["sleep", default: []].insert(dayIndex(d)) }
        }
        let used = days.compactMap { k, d -> Used? in
            guard let kind = kinds.first(where: { $0.key == k }) else { return nil }
            let plan = kind.plan(male)
            return Used(key: k, emoji: kind.emoji, title: faith ? kind.faithTitle : kind.calmTitle, days: d.count, plan: plan)
        }
        .sorted { $0.days != $1.days ? $0.days > $1.days : $0.key < $1.key }
        .prefix(3)
        guard !used.isEmpty else { return nil }
        var plans: [Plan] = []
        for u in used { if let p = u.plan, !plans.contains(p) { plans.append(p) } }
        return Offer(used: Array(used), plans: plans)
    }

    /// Day 6 of the first week, for an account whose only plans are the first week's own (nothing bought yet).
    @MainActor static func due(now: Date = Date()) -> Date? {
        let account = AccountStore.shared
        guard let doc = account.doc, doc.trialUsedAt > 0, account.trialRunning, let end = account.trialEnds else { return nil }
        let start = Date(timeIntervalSince1970: Double(doc.trialUsedAt) / 1000)
        guard dayOf(start: start, now: now) == showDay else { return nil }
        if doc.runningTier(now: Int64(now.timeIntervalSince1970 * 1000)) > 0 { return nil }
        let weekEnd = Int64(end.timeIntervalSince1970 * 1000) + 300_000
        if Plan.allCases.contains(where: { doc.endsAt($0) > weekEnd }) { return nil }
        if !StoreKitManager.shared.ownedItems.isEmpty { return nil }
        return start
    }

    @MainActor static func offer(store: AppStore, now: Date = Date()) -> Offer? {
        guard !UserDefaults.standard.bool(forKey: closedKey), let start = due(now: now) else { return nil }
        return build(start: start, now: now, faith: ContentMode.isFaith, male: store.gender == "male",
                     opens: (UserDefaults.standard.dictionary(forKey: useKey) as? [String: [Double]]) ?? [:],
                     activity: ActivityLog.shared.days)
    }
}

/// Day 6 of a new account's first week: "Your week", what the person used most and the plans that keep it.
/// "Not now" hides it (remembered on this phone).
struct WeekRecapCard: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var account = AccountStore.shared
    @AppStorage(WeekRecap.closedKey) private var closed = false
    @State private var plans = false

    var body: some View {
        if !closed, let offer = WeekRecap.offer(store: store) {
            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        T("Your week").font(.hs(17, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button { closed = true } label: { T("Not now").font(.hs(12)).foregroundStyle(HS.textMuted).padding(6) }
                            .buttonStyle(.plain)
                    }
                    T("What you used most").font(.hs(12)).foregroundStyle(HS.textMuted)
                    ForEach(offer.used, id: \.key) { u in
                        HStack(spacing: 12) {
                            SymbolIcon(emoji: u.emoji, size: 18, fallback: "checkmark.circle").frame(width: 26)
                            VStack(alignment: .leading, spacing: 1) {
                                T(u.title).font(.hs(15, .semibold)).foregroundStyle(HS.text).lineLimit(1)
                                D(WeekRecap.often(u.days)).font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    T("Your 7-day Complete Preview ends automatically. There is no charge.")
                        .font(.hs(12)).foregroundStyle(HS.textSecondary)
                    D(keepsLine(offer)).font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                    GoldButton(title: "See the plans") { plans = true }
                }
            }
            .sheet(isPresented: $plans) { PlansView() }
        }
    }

    private func keepsLine(_ o: WeekRecap.Offer) -> String {
        if o.complete { return tr("Complete keeps all of it: {0}.").replacingOccurrences(of: "{0}", with: o.plans.map { tr($0.name) }.joined(separator: ", ")) }
        if let p = o.plans.first { return tr("The {0} plan keeps these.").replacingOccurrences(of: "{0}", with: tr(p.name)) }
        return tr("Any plan keeps these.")
    }
}
