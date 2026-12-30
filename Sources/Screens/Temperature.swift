import SwiftUI
import HealthKit

/// Android's temperature check (data/TempLog.kt, TemperatureScreen.kt): a reading from a real thermometer and what it
/// means for the person it was taken for, using the published rules (AAP, Mayo Clinic, CDC Hear Her). HolySteps never
/// estimates a temperature. Not a diagnosis; readings stay on this phone.
enum TempLog {
    enum Site: String, Codable, CaseIterable { case RECTAL, FOREHEAD, EAR, ORAL, ARMPIT, OTHER
        var label: String { ["RECTAL": "Rectal", "FOREHEAD": "Forehead", "EAR": "Ear", "ORAL": "Mouth", "ARMPIT": "Armpit", "OTHER": "Other"][rawValue]! }
        var feverF: Double { self == .ORAL ? 100.0 : self == .ARMPIT ? 99.0 : 100.4 }
    }
    enum Age: String, Codable, CaseIterable { case UNDER_3M, M3_6, M6_24, Y2_PLUS, ADULT
        var label: String { ["UNDER_3M": "Baby under 3 months", "M3_6": "Baby 3 to 6 months", "M6_24": "6 months to 2 years", "Y2_PLUS": "Child 2 years and older", "ADULT": "Teen or adult"][rawValue]! }
    }
    enum Level { case check, normal, fever, callDoctor, callNow }
    struct Entry: Codable, Equatable { var at: Date; var f: Double; var site: Site; var age: Age; var who = "me" }
    struct Advice { let level: Level; let title: String; let lines: [String] }

    static func fmt(_ f: Double) -> String { String(format: "%.1f°F", f) }
    static func isFever(_ e: Entry) -> Bool { e.f >= e.site.feverF }
    static func feverHours(_ e: Entry, _ history: [Entry]) -> Double {
        guard isFever(e) else { return 0 }
        let mine = history.filter { $0.who == e.who && $0.at <= e.at && $0.at >= e.at.addingTimeInterval(-7 * 86400) }.sorted { $0.at < $1.at }
        var start = e.at
        for h in mine.reversed() { if isFever(h) { start = min(start, h.at) } else { break } }
        return e.at.timeIntervalSince(start) / 3600
    }
    private static func over104(_ e: Entry, _ history: [Entry]) -> Int {
        (history + [e]).filter { $0.who == e.who && $0.f > 104 && $0.at >= e.at.addingTimeInterval(-3 * 86400) && $0.at <= e.at }
            .reduce(into: [Entry]()) { if !$0.contains($1) { $0.append($1) } }.count
    }

    static func assess(_ e: Entry, _ history: [Entry], pregnantOrRecentBirth: Bool) -> Advice {
        guard (90...110).contains(e.f) else {
            return Advice(level: .check, title: "Check that reading", lines: ["\(fmt(e.f)) is outside what a body temperature can be. Take it again and check the °F or °C setting."])
        }
        let fever = isFever(e), hours = feverHours(e, history), baby = e.age != .ADULT
        let emergency = baby ? "Call your local emergency number for trouble breathing, blue or gray lips, a seizure, or if your child is very hard to wake."
            : "Get emergency care for trouble breathing, chest pain, confusion, a seizure, a stiff neck with a severe headache, or a rash that doesn't fade when pressed."
        let how = baby ? "How your child looks and acts matters as much as the number. A child who is playing and drinking is usually less worrying than one who is limp or won't drink."
            : "Rest and drink plenty. How you feel matters as much as the number."
        if e.age == .UNDER_3M && e.f < 97.5 && (e.site == .RECTAL || e.site == .FOREHEAD) {
            return Advice(level: .callNow, title: "Low temperature: call the doctor now", lines: [
                "Under 97.5°F is low for a young baby and can be a sign of infection.",
                "Hold your baby skin-to-skin, add a layer and a hat, and call your baby's doctor now, day or night.", emergency])
        }
        if e.age == .ADULT && e.f < 95 {
            return Advice(level: .callNow, title: "Very low: get emergency care", lines: ["A body temperature under 95°F is hypothermia, a medical emergency. Call your local emergency number, and warm up slowly with dry clothes and blankets."])
        }
        if !fever {
            var l = ["A fever \(e.site.label.lowercased()) starts at \(fmt(e.site.feverF))."]
            if e.site == .ARMPIT && e.f >= 98.6 && baby { l.append("Armpit readings run lower than rectal ones. If your child seems unwell, check with a rectal or forehead thermometer.") }
            return Advice(level: .normal, title: "No fever", lines: l)
        }
        if pregnantOrRecentBirth && e.age == .ADULT && e.who == "me" {
            return Advice(level: .callNow, title: "Get medical care right away", lines: [
                "A fever of 100.4°F or higher during pregnancy or in the year after giving birth is one of the CDC's urgent warning signs.",
                "Call your doctor or midwife now, or go to urgent care, and say you're pregnant or had a baby in the last year.", emergency])
        }
        switch e.age {
        case .UNDER_3M:
            return e.site == .ARMPIT
                ? Advice(level: .callDoctor, title: "Re-check now", lines: ["An armpit reading over 99°F in a baby under 3 months needs a rectal check right away.",
                                                                            "If the rectal temperature is 100.4°F or higher, call the doctor now, day or night.", emergency])
                : Advice(level: .callNow, title: "Call the doctor now", lines: ["Any fever of 100.4°F or more in a baby under 3 months needs a doctor now, day or night, even if your baby seems fine.",
                                                                                 "Don't give fever medicine before talking to the doctor.", emergency])
        case .M3_6:
            if e.f >= 101 || hours > 24 { return Advice(level: .callDoctor, title: "Call your baby's doctor", lines: [e.f >= 101 ? "For a baby 3 to 6 months old, 101°F or higher is a reason to call." : "This fever has lasted more than 24 hours.", how, emergency]) }
        case .M6_24:
            if e.f >= 103 || hours > 24 || over104(e, history) >= 2 { return Advice(level: .callDoctor, title: "Call your child's doctor", lines: [e.f >= 103 ? "For a child 6 months or older, 103°F or higher is a reason to call." : "Under age 2, a fever lasting more than 24 hours is a reason to call.", how, emergency]) }
        case .Y2_PLUS:
            if hours > 72 || over104(e, history) >= 2 { return Advice(level: .callDoctor, title: "Call your child's doctor", lines: [hours > 72 ? "This fever has lasted more than 3 days." : "The fever has gone above 104°F more than once.", how, emergency]) }
        case .ADULT:
            if e.f >= 103 || hours > 72 { return Advice(level: .callDoctor, title: "Call your doctor", lines: [e.f >= 103 ? "For an adult, 103°F or higher is a reason to call your doctor." : "This fever has lasted more than 3 days.", how, emergency]) }
        }
        let until = (e.age == .M3_6 || e.age == .M6_24) ? "more than 24 hours" : "more than 3 days"
        return Advice(level: .fever, title: "Fever", lines: ["A fever is the body fighting an infection. Check again in a few hours; call the doctor if it lasts \(until).", how, emergency])
    }

    /// Android's TempLog.trend: last night's wrist/skin temperature against the median of up to 30 nights before it.
    /// Needs 8 nights. A rise of 1 °C or more is notable (it can come before a cold or flu).
    struct Trend { let lastDate: String; let riseF: Double; let nights: Int; let notable: Bool }
    static func trend(_ nights: [(String, Double)]) -> Trend? {
        let s = nights.sorted { $0.0 < $1.0 }
        guard s.count >= 8, let last = s.last else { return nil }
        let prior = s.dropLast().suffix(30).map(\.1).sorted()
        let median = prior[prior.count / 2]
        let riseC = last.1 - median
        return Trend(lastDate: last.0, riseF: riseC * 1.8, nights: prior.count, notable: riseC >= 1.0)
    }
    static func cToF(_ c: Double) -> Double { c * 9 / 5 + 32 }

    static var entries: [Entry] {
        get { UserDefaults.hs.data(forKey: "tempLog").flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? [] }
        set { if let d = try? JSONEncoder().encode(Array(newValue.suffix(300))) { UserDefaults.hs.set(d, forKey: "tempLog") } }
    }
}

/// Android's TemperatureScreen: the latest reading and what it means, "Log a temperature", readings from a watch, ring
/// or thermometer app (through Apple Health), the night skin temperature, recent readings and how to take it well.
struct TemperatureView: View {
    @EnvironmentObject var store: AppStore
    @State private var logging = false
    // Load only inside the consent gate. Use the saved entries as the view's
    // state so a write or deletion immediately updates both summary and history.
    @State private var savedReadings: [TempLog.Entry]?
    @StateObject private var health = HealthTemps()
    @SealedStorage("cycleGoal") private var cycleGoal = "WELLNESS"

    private static let warm = Color(hex: 0xF97316)

    private func tone(_ l: TempLog.Level) -> Color {
        switch l {
        case .callNow: return Color(hex: 0xEF4444)
        case .callDoctor: return Self.warm
        case .fever: return Color(hex: 0xF59E0B)
        case .check: return Color(hex: 0xA78BFA)
        case .normal: return Color(hex: 0x10B981)
        }
    }
    private func whenText(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day().hour().minute().locale(I18n.shared.locale)) }
    private func whoText(_ e: TempLog.Entry) -> String { e.who == "me" ? tr("Me") : e.who }

    var body: some View { TeenGuard(screen: "TemperatureView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View { FirstUseConsentGate(area: .temp) {
        let pregnancyYear = cycleGoal == "PREGNANT" || cycleGoal == "POSTPARTUM"
        let mine = (savedReadings ?? TempLog.entries).map { ($0, false) }
        let all = (mine + health.body.map { ($0, true) }).sorted { $0.0.at < $1.0.at }
        let entries = all.map(\.0)
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    T("🌡️ TEMPERATURE").font(.hs(12, .bold)).foregroundStyle(HS.readable(0xF97316))
                    T("Fever check").font(.hs(24)).foregroundStyle(HS.text).padding(.bottom, 14)
                    // ── Latest reading and what it means ──
                    if let latest = all.last?.0 {
                        let a = TempLog.assess(latest, entries.filter { $0.at < latest.at }, pregnantOrRecentBirth: pregnancyYear)
                        card(tint: tone(a.level)) {
                            D(TempLog.fmt(latest.f)).font(.hs(34, .heavy)).foregroundStyle(HS.text)
                            D("\(tr(latest.site.label)) · \(whoText(latest)) · \(tr(latest.age.label)) · \(whenText(latest.at))").font(.hs(12)).foregroundStyle(HS.textMuted)
                            T(a.title).font(.hs(18, .bold)).foregroundStyle(tone(a.level)).padding(.top, 8)
                            ForEach(a.lines, id: \.self) { T($0).font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.top, 4) }
                            if a.level == .callNow {
                                // An iPhone can't open the dialer without a number, and HolySteps is used worldwide: words only.
                                T("If it's an emergency, call your local emergency number now.").font(.hs(13, .semibold)).foregroundStyle(tone(a.level))
                                    .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                            }
                        }
                    } else {
                        card {
                            T("Check for a fever").font(.hs(16, .bold)).foregroundStyle(HS.text)
                            T("Take a temperature with a digital thermometer and log it here. HolySteps tells you what it means for that person's age, and when to call the doctor.")
                                .font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.top, 4)
                        }
                    }
                    Button { logging = true } label: {
                        T("🌡️  Log a temperature").font(.hs(15, .bold)).foregroundStyle(HS.onGold)
                            .frame(maxWidth: .infinity).frame(height: 52)
                            .background(GoldSatin(shape: RoundedRectangle(cornerRadius: 16)))
                    }
                    .buttonStyle(.plain).padding(.top, 12)

                    // ── Watch, ring or thermometer app (through Apple Health) ──
                    deviceTemps.padding(.top, 16)
                    if let t = TempLog.trend(health.nights) {
                        card(tint: t.notable ? Self.warm : nil) {
                            T("🌙 Night skin temperature").font(.hs(16, .bold)).foregroundStyle(HS.text)
                            AppleHealthBadge().padding(.top, 2)
                            D(tr("Last night:") + " " + (t.riseF >= 0 ? "+" : "−") + String(format: "%.1f°F", abs(t.riseF)) + " " + tr("compared with your usual") + " (\(t.nights) " + tr("nights") + ").")
                                .font(.hs(14)).foregroundStyle(HS.text).padding(.top, 4)
                            T(t.notable ? "That's a big rise for you. It can come before a cold or flu. Take a real temperature, and rest if you can."
                              : "Watches and rings measure skin, not body temperature, so this shows changes, not a fever.")
                                .font(.hs(12)).foregroundStyle(HS.textSecondary).padding(.top, 4)
                        }
                        .padding(.top, 12)
                    }

                    // ── History ──
                    if !all.isEmpty {
                        T("Recent readings").font(.hs(17, .bold)).foregroundStyle(HS.text).padding(.top, 16).padding(.bottom, 8)
                        if !health.body.isEmpty { AppleHealthBadge(text: "Some readings are from Apple Health").padding(.bottom, 8) }
                        card {
                            ForEach(Array(all.suffix(12).reversed().enumerated()), id: \.offset) { _, item in
                                let e = item.0, fromDevice = item.1
                                let a = TempLog.assess(e, entries.filter { $0.at < e.at }, pregnantOrRecentBirth: pregnancyYear)
                                HStack(spacing: 10) {
                                    Circle().fill(tone(a.level)).frame(width: 10, height: 10)
                                    VStack(alignment: .leading, spacing: 1) {
                                        D("\(TempLog.fmt(e.f)) · \(tr(a.title))").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                        D("\(whoText(e)) · \(tr(e.site.label)) · \(whenText(e.at))" + (fromDevice ? " · " + tr("from Apple Health") : ""))
                                            .font(.hs(11)).foregroundStyle(HS.textMuted)
                                    }
                                    Spacer(minLength: 0)
                                    if !fromDevice {
                                        Button {
                                            TempLog.entries = TempLog.entries.filter { $0 != e }
                                            savedReadings = TempLog.entries
                                        } label: {
                                            D("✕").font(.hs(14)).foregroundStyle(HS.textMuted).frame(width: 36, height: 36)
                                        }
                                        .buttonStyle(.plain).accessibilityLabel(tr("Delete"))
                                    }
                                }
                                .padding(.vertical, 6)
                            }
                        }
                    }

                    // ── How to take it ──
                    T("Getting an accurate reading").font(.hs(17, .bold)).foregroundStyle(HS.text).padding(.top, 16).padding(.bottom, 8)
                    card {
                        ForEach([
                            "Under 3 months: rectal is the most accurate. Armpit is fine for a first check; if it's over 99°F, check rectally.",
                            "3 months to 4 years: rectal or forehead. Ear thermometers work from 6 months.",
                            "4 years and up: by mouth, forehead or ear. Wait 15 minutes after eating or drinking.",
                            "A fever starts at 100.4°F rectal, forehead or ear; 100°F by mouth; 99°F in the armpit.",
                            "Phones can't take a body temperature on their own. Use a digital thermometer; they cost about $10.",
                        ], id: \.self) { line in
                            HStack(alignment: .top, spacing: 8) {
                                D("•").font(.hs(13, .bold)).foregroundStyle(HS.mind)
                                T(line).font(.hs(13)).foregroundStyle(HS.textSecondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    T("Not medical advice. If you're worried, call your doctor, whatever the number says.")
                        .font(.hs(11)).foregroundStyle(HS.textSubtle).padding(.vertical, 12)
                }
                .padding(20).padding(.bottom, 40)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { savedReadings = TempLog.entries }
        .task { await health.load() }
        .sheet(isPresented: $logging) {
            LogTempSheet(cycling: !pregnancyYear && !store.periodStarts.isEmpty) { e, morning in
                TempLog.entries = TempLog.entries + [e]
                ActivityLog.shared.add(.tracker)
                // Taken first thing on waking by a woman tracking her cycle: it also counts as her morning (basal) temperature.
                if morning && e.who == "me" && (94.0...101.5).contains(e.f) { FertilitySigns.shared.setTemp(e.f, day: AppStore.dayKey(e.at)) }
                savedReadings = TempLog.entries
            }
        }
    } }

    private func card<C: View>(tint: Color? = nil, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18).fill(tint.map { $0.opacity(0.12) } ?? HS.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder((tint ?? HS.textMuted).opacity(tint == nil ? 0.18 : 0.45), lineWidth: 1))
    }

    /// Asked for here only, with the reason first (Android's per-kind request on the Temperature screen).
    @ViewBuilder private var deviceTemps: some View {
        if HKHealthStore.isHealthDataAvailable() && !health.asked {
            card {
                T("⌚ From a watch, ring or thermometer").font(.hs(16, .bold)).foregroundStyle(HS.text)
                AppleHealthBadge(text: "Through Apple Health").padding(.top, 2)
                T("Bring in temperatures a smart thermometer app saves to Apple Health, or the nightly wrist temperature from Apple Watch or an Oura ring. HolySteps only reads them.")
                    .font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.top, 4)
                T("Why: body temperature shows a thermometer app's readings here with fever guidance; wrist temperature shows how last night compared with your usual nights.")
                    .font(.hs(11)).foregroundStyle(HS.textMuted).padding(.top, 6)
                Button { Task { await health.connect() } } label: {
                    T("Allow in Apple Health").font(.hs(14, .semibold)).foregroundStyle(HS.gold)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.gold.opacity(0.6)))
                }
                .buttonStyle(.plain).padding(.top, 8)
            }
        }
    }
}

/// Android's LogTempDialog: the number (°F or °C), who it's for (and their age), where it was taken, and for her own
/// waking reading while tracking a cycle, whether it also counts toward her fertility signs.
struct LogTempSheet: View {
    let cycling: Bool
    let onSave: (TempLog.Entry, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var celsius = false
    @State private var forMe = true
    @State private var name = ""
    @State private var age = TempLog.Age.ADULT
    @State private var site = TempLog.Site.ORAL
    @State private var morning = false

    private var f: Double? {
        guard let v = Double(text.replacingOccurrences(of: ",", with: ".")) else { return nil }
        return celsius ? TempLog.cToF(v) : v
    }
    private var ok: Bool { (f.map { (90...110).contains($0) } ?? false) && (forMe || !name.trimmingCharacters(in: .whitespaces).isEmpty) }

    var body: some View {
        HSSheet(title: "Log a temperature") {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        TextField(celsius ? "°C" : "°F", text: $text).keyboardType(.decimalPad)
                            .font(.hs(24, .bold)).padding(10).background(RoundedRectangle(cornerRadius: 12).fill(HS.overlay(0.05)))
                            .onChange(of: text) { v in if v.count > 6 { text = String(v.prefix(6)) } }
                        pick(celsius ? "°C" : "°F", true) { celsius.toggle() }
                    }
                    label("Who")
                    HStack(spacing: 8) {
                        pick("Me", forMe) { forMe = true; age = .ADULT; site = .ORAL }
                        pick("Someone else", !forMe) { forMe = false; age = .UNDER_3M; site = .RECTAL }
                    }
                    if !forMe {
                        TextField(tr("Their name"), text: $name).textFieldStyle(.roundedBorder)
                            .onChange(of: name) { v in if v.count > 30 { name = String(v.prefix(30)) } }
                        label("Age")
                        // The best site for each age (AAP): rectal under 4 (forehead is also accurate from 3 months), mouth from 4.
                        ForEach(TempLog.Age.allCases, id: \.self) { a in
                            pick(a.label, age == a, full: true) { age = a; site = (a == .ADULT || a == .Y2_PLUS) ? .ORAL : .RECTAL }
                        }
                    }
                    label("Where it was taken")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(TempLog.Site.allCases, id: \.self) { s in pick(s.label, site == s, full: true) { site = s } }
                    }
                    if forMe && cycling {
                        Toggle(isOn: $morning) {
                            T("Taken right after waking, before getting up (also counts toward my fertility signs)").font(.hs(12)).foregroundStyle(HS.textSecondary)
                        }
                        .tint(HS.goldButton)
                    }
                    GoldButton(title: "Save") {
                        guard ok, let f else { return }
                        onSave(TempLog.Entry(at: Date(), f: f, site: site, age: forMe ? .ADULT : age, who: forMe ? "me" : name.trimmingCharacters(in: .whitespaces)), morning && forMe)
                        dismiss()
                    }
                    .disabled(!ok).opacity(ok ? 1 : 0.5).padding(.top, 6)
                }
                .padding(20)
            }
        }
        .presentationDetents([.large])
    }

    private func label(_ t: String) -> some View { T(t).font(.hs(12, .semibold)).foregroundStyle(HS.textMuted) }

    private func pick(_ label: String, _ on: Bool, full: Bool = false, _ tap: @escaping () -> Void) -> some View {
        let warm = Color(hex: 0xF97316)
        return Button(action: tap) {
            T(label).font(.hs(13)).foregroundStyle(on ? HS.text : HS.textSecondary)
                .frame(maxWidth: full ? .infinity : nil, minHeight: 40).padding(.horizontal, 10)
                .background(RoundedRectangle(cornerRadius: 10).fill(on ? warm.opacity(0.18) : HS.overlay(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? warm.opacity(0.6) : HS.overlay(0.10), lineWidth: 1))
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Temperatures other apps saved to Apple Health (Android's TemperatureReader, through HealthKit): body temperatures
/// from thermometer apps, and Apple Watch / Oura sleeping wrist temperature as one value per night. Read-only, asked
/// for only from the Temperature screen. Whether reading was allowed can't be seen on iOS, so "asked" means the
/// person has already answered Apple's sheet once.
@MainActor
final class HealthTemps: ObservableObject {
    private let store = HKHealthStore()
    private static let askedKey = "tempHealthAsked"
    @Published var asked = UserDefaults.hs.bool(forKey: askedKey)
    @Published var body: [TempLog.Entry] = []
    @Published var nights: [(String, Double)] = []

    private var types: Set<HKObjectType> { [HKQuantityType(.bodyTemperature), HKQuantityType(.appleSleepingWristTemperature)] }

    func connect() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        guard await AppleHealthIntro.shared.confirm() else { return }
        try? await store.requestAuthorization(toShare: [], read: types)
        UserDefaults.hs.set(true, forKey: Self.askedKey)
        asked = true
        await load()
    }

    func load() async {
        guard asked, HKHealthStore.isHealthDataAvailable() else { return }
        let bodySamples = await samples(HKQuantityType(.bodyTemperature), days: 30)
        body = bodySamples.compactMap { s in
            let f = TempLog.cToF(s.quantity.doubleValue(for: .degreeCelsius()))
            guard (90...110).contains(f), s.sourceRevision.source.bundleIdentifier != Bundle.main.bundleIdentifier else { return nil }
            return TempLog.Entry(at: s.startDate, f: f, site: Self.site(s.metadata?[HKMetadataKeyBodyTemperatureSensorLocation] as? Int), age: .ADULT)
        }
        let wrist = await samples(HKQuantityType(.appleSleepingWristTemperature), days: 45)
        let fmt = DateFormatter(); fmt.locale = Locale(identifier: "en_US_POSIX"); fmt.dateFormat = "yyyy-MM-dd"
        let byNight = Dictionary(grouping: wrist) { fmt.string(from: $0.endDate) }
        nights = byNight.map { (d, list) in (d, list.map { $0.quantity.doubleValue(for: .degreeCelsius()) }.reduce(0, +) / Double(list.count)) }
            .sorted { $0.0 < $1.0 }
    }

    private static func site(_ raw: Int?) -> TempLog.Site {
        guard let raw, let loc = HKBodyTemperatureSensorLocation(rawValue: raw) else { return .OTHER }
        switch loc {
        case .rectum: return .RECTAL
        case .mouth: return .ORAL
        case .armpit: return .ARMPIT
        case .ear, .earDrum: return .EAR
        case .forehead, .temporalArtery: return .FOREHEAD
        default: return .OTHER
        }
    }

    private func samples(_ t: HKQuantityType, days: Int) async -> [HKQuantitySample] {
        await withCheckedContinuation { cont in
            let p = HKQuery.predicateForSamples(withStart: Date().addingTimeInterval(-Double(days) * 86400), end: Date())
            let q = HKSampleQuery(sampleType: t, predicate: p, limit: HKObjectQueryNoLimit,
                                  sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]) { _, r, _ in
                cont.resume(returning: (r as? [HKQuantitySample]) ?? [])
            }
            store.execute(q)
        }
    }
}
