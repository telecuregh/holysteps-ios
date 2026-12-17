import SwiftUI
import UserNotifications

/// Android's BloodPressure: home readings the way the 2025 AHA/ACC guideline and Target: BP ask (2 readings 1 minute
/// apart, morning before medicine and evening; twice a day for 7 days before a doctor visit). Categories are the
/// guideline's; pregnancy and the year after birth use the ACOG limits (Numbers.judge). Stays on this iPhone.
final class BloodPressureStore: ObservableObject {
    static let shared = BloodPressureStore()
    struct Reading: Codable, Equatable { var at: Date; var sys: Int; var dia: Int; var pulse: Int? }
    struct Sitting { let at: Date; let sys: Int; let dia: Int; let pulse: Int?; let count: Int; let morning: Bool }
    struct Avg { let sys: Int; let dia: Int; let sittings: Int }
    struct Alert { let urgent: Bool; let title: String; let words: String }

    @Published private(set) var readings: [Reading] { didSet { UserDefaults.hs.set(try? JSONEncoder().encode(readings), forKey: "bpReadings") } }
    @Published var remindOn: Bool { didSet { UserDefaults.hs.set(remindOn, forKey: "bpRemindOn"); schedule() } }
    @Published var morning: Int { didSet { UserDefaults.hs.set(morning, forKey: "bpAM"); schedule() } }
    @Published var evening: Int { didSet { UserDefaults.hs.set(evening, forKey: "bpPM"); schedule() } }

    private init() {
        let d = UserDefaults.hs
        readings = d.data(forKey: "bpReadings").flatMap { try? JSONDecoder().decode([Reading].self, from: $0) } ?? []
        remindOn = d.bool(forKey: "bpRemindOn")
        morning = d.object(forKey: "bpAM") as? Int ?? 7 * 60
        evening = d.object(forKey: "bpPM") as? Int ?? 19 * 60
    }

    func add(_ r: Reading) { readings = (readings + [r]).sorted { $0.at < $1.at }.suffix(2000).map { $0 }; schedule() }
    func remove(_ s: Sitting) { readings.removeAll { $0.at >= s.at && $0.at.timeIntervalSince(s.at) <= 600 } }

    var sittings: [Sitting] {
        var out: [Sitting] = []; var group: [Reading] = []
        func flush() {
            guard let f = group.first else { return }
            let p = group.compactMap(\.pulse)
            out.append(Sitting(at: f.at, sys: Int((Double(group.map(\.sys).reduce(0, +)) / Double(group.count)).rounded()),
                               dia: Int((Double(group.map(\.dia).reduce(0, +)) / Double(group.count)).rounded()),
                               pulse: p.isEmpty ? nil : p.reduce(0, +) / p.count, count: group.count,
                               morning: Calendar.current.component(.hour, from: f.at) < 12))
            group = []
        }
        for r in readings { if let f = group.first, r.at.timeIntervalSince(f.at) > 600 { flush() }; group.append(r) }
        flush(); return out
    }

    static func average(_ s: [Sitting]) -> Avg? {
        s.isEmpty ? nil : Avg(sys: Int((Double(s.map(\.sys).reduce(0, +)) / Double(s.count)).rounded()),
                               dia: Int((Double(s.map(\.dia).reduce(0, +)) / Double(s.count)).rounded()), sittings: s.count)
    }
    static func window(_ s: [Sitting], days: Int, end: Date = Date()) -> [Sitting] {
        s.filter { $0.at > end.addingTimeInterval(-Double(days) * 86_400) && $0.at <= end }
    }
    static func category(_ sys: Int, _ dia: Int) -> String {
        if sys > 180 || dia > 120 { return "Severe" }
        if sys >= 140 || dia >= 90 { return "Stage 2 high" }
        if sys >= 130 || dia >= 80 { return "Stage 1 high" }
        if sys >= 120 { return "Elevated" }
        return "Normal"
    }

    func alert(perinatal: Bool) -> Alert? {
        let s = sittings
        if let last = s.last, Date().timeIntervalSince(last.at) < 86_400 {
            let v = Numbers.judge(.bp, Double(last.sys), Double(last.dia), male: true, heightIn: 0, perinatal: perinatal)
            if v?.band == .urgent { return Alert(urgent: true, title: "Your last reading was very high", words: v!.words) }
            if perinatal && v?.band == .high { return Alert(urgent: false, title: "High for pregnancy or after birth", words: v!.words) }
            if last.sys < 90 && last.dia < 60 { return Alert(urgent: false, title: "Your last reading was low", words: "Low readings are fine for some people. If you feel dizzy, faint, confused or very tired, call your doctor; if you faint or have chest pain, call your local emergency number.") }
        }
        let week = Self.window(s, days: 7)
        if let a = Self.average(week), week.count >= 6 {
            if a.sys >= 140 || a.dia >= 90 { return Alert(urgent: false, title: "Your 7-day average is \(a.sys)/\(a.dia)", words: "That's stage 2 high at home. Make an appointment with your doctor soon and bring this report.") }
            if a.sys >= 130 || a.dia >= 80 { return Alert(urgent: false, title: "Your 7-day average is \(a.sys)/\(a.dia)", words: "That's stage 1 high at home (130/80 or more). Talk with your doctor; walking, less salt and less alcohol all lower it.") }
        }
        if let r = Self.average(Self.window(s, days: 14)), let b = Self.average(Self.window(s, days: 14, end: Date().addingTimeInterval(-14 * 86_400))),
           r.sittings >= 6, b.sittings >= 6, r.sys - b.sys >= 7, r.sys >= 125 {
            return Alert(urgent: false, title: "Rising over the last two weeks", words: "Your average went from \(b.sys)/\(b.dia) to \(r.sys)/\(r.dia). Keep measuring twice a day, and mention it to your doctor.")
        }
        return nil
    }

    /// Days every medicine dose was taken vs days one was missed (3+ sittings of each).
    func medicineEffect() -> (Avg, Avg)? {
        let m = Medicines.shared; guard !m.meds.isEmpty else { return nil }
        let doses = m.meds.reduce(0) { $0 + $1.minutes.count }
        guard let first = m.taken.keys.min() else { return nil }
        let s = sittings.filter { AppStore.dayKey($0.at) >= first }
        let on = s.filter { (m.taken[AppStore.dayKey($0.at)]?.count ?? 0) >= doses }, off = s.filter { (m.taken[AppStore.dayKey($0.at)]?.count ?? 0) < doses }
        guard on.count >= 3, off.count >= 3, let a = Self.average(on), let b = Self.average(off) else { return nil }
        return (a, b)
    }

    func report() -> String {
        let s = sittings, f = DateFormatter(); f.dateFormat = "EEE MMM d, h:mm a"; f.locale = Locale(identifier: "en_US")
        var out = "Home blood pressure report (HolySteps)\n"
        for d in [7, 30] { if let a = Self.average(Self.window(s, days: d)) { out += "\(d)-day average: \(a.sys)/\(a.dia) mmHg from \(a.sittings) sittings (\(Self.category(a.sys, a.dia)))\n" } }
        if let a = Self.average(Self.window(s, days: 30).filter(\.morning)) { out += "Morning average (30 days): \(a.sys)/\(a.dia)\n" }
        if let a = Self.average(Self.window(s, days: 30).filter { !$0.morning }) { out += "Evening average (30 days): \(a.sys)/\(a.dia)\n" }
        if !Medicines.shared.meds.isEmpty { out += "Medicines: " + Medicines.shared.meds.map(\.name).joined(separator: ", ") + "\n" }
        out += "\nReadings (last 30 days; each is the average of the readings taken together):\n"
        for x in Self.window(s, days: 30).reversed() { out += "\(f.string(from: x.at))  \(x.sys)/\(x.dia)" + (x.pulse.map { "  pulse \($0)" } ?? "") + (x.count > 1 ? "  (\(x.count) readings)" : "") + "\n" }
        return out + "\nMeasured at home. Not a diagnosis."
    }

    /// The next 7 mornings and evenings, skipping one already measured today.
    func schedule() {
        let c = UNUserNotificationCenter.current()
        c.getPendingNotificationRequests { reqs in
            c.removePendingNotificationRequests(withIdentifiers: reqs.map(\.identifier).filter { $0.hasPrefix("bp.") })
            DispatchQueue.main.async {
                guard self.remindOn else { return }
                Notify.whenAuthorized {
                let cal = Calendar.current, now = Date(), today = self.sittings.filter { cal.isDateInToday($0.at) }
                for off in 0..<2 {
                    for (am, m) in [(true, self.morning), (false, self.evening)] {
                        guard let day = cal.date(byAdding: .day, value: off, to: cal.startOfDay(for: now)),
                              let at = Notify.date(day, minute: m), at > now,
                              !(off == 0 && today.contains { $0.morning == am }) else { continue }
                        let n = UNMutableNotificationContent()
                        n.title = tr(am ? "Morning blood pressure" : "Evening blood pressure")
                        n.body = tr(am ? "Before medicine and coffee: sit 5 minutes, then take 2 readings 1 minute apart." : "Sit quietly 5 minutes, then take 2 readings 1 minute apart.")
                        n.sound = .default; n.userInfo = ["route": "feature:Blood pressure"]
                        c.add(UNNotificationRequest(identifier: "bp.\(am ? "am" : "pm").\(AppStore.dayKey(at))", content: n,
                            trigger: UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: at), repeats: false)))
                    }
                }
                NotificationBudget.trimSoon()
                }
            }
        }
    }
}

struct BloodPressureView: View {
    @ObservedObject private var bp = BloodPressureStore.shared
    @ObservedObject private var baby = BabyStore.shared
    @ObservedObject private var preg = PregnancyMode.shared
    @State private var tab = 0
    @State private var sys = ""
    @State private var dia = ""
    @State private var pulse = ""
    @State private var note: String?
    @State private var showCuff = false
    private var perinatalStatus: PerinatalSafety.Status {
        PerinatalSafety.resolve(
            goal: UserDefaults.hs.string(forKey: "cycleGoal") ?? "WELLNESS",
            pregnancyMode: preg.on,
            babyBirths: baby.data.babies.map(\.birth),
            checks: Postpartum.checks
        )
    }
    private var perinatal: Bool { perinatalStatus.active }

    var body: some View { TeenGuard(screen: "BloodPressureView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View { FirstUseConsentGate(area: .bp) {
        ZStack {
            HSBackground().appScreen("blood_pressure")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    T("❤️ Blood pressure").font(.hs(26)).foregroundStyle(HS.text)
                    T("Measured at home, kept on this iPhone.").font(.hs(13)).foregroundStyle(HS.textMuted)
                    SubTabs(tabs: ["Log", "Trends", "Reminders", "Report"], selected: $tab)
                    if let a = bp.alert(perinatal: perinatal) {
                        VStack(alignment: .leading, spacing: 4) {
                            D("⚠️ " + tr(a.title)).font(.hs(14, .semibold)).foregroundStyle(.white)
                            T(a.words).font(.hs(13)).foregroundStyle(.white)
                            if a.urgent { T("Call your local emergency number now if you have chest pain, shortness of breath, back pain, numbness or weakness, vision changes or trouble speaking.").font(.hs(13, .semibold)).foregroundStyle(.white) }
                        }
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: a.urgent ? 0x7F1D1D : 0x78350F)))
                    }
                    if perinatal {
                        GlassCard { VStack(alignment: .leading, spacing: 4) {
                            T("Pregnancy and recent-birth safety is on").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                            T(perinatalStatus.source == .undatedPostpartum
                              ? "HolySteps is using the safer pregnancy blood-pressure thresholds because your profile says postpartum. Add your baby's birth date in Baby so this setting can expire after one year."
                              : "HolySteps uses the safer blood-pressure thresholds for pregnancy and the first year after birth, based on private information stored on this iPhone.")
                                .font(.hs(12)).foregroundStyle(HS.textMuted)
                        }.frame(maxWidth: .infinity, alignment: .leading) }
                    }
                    switch tab {
                    case 1: trends
                    case 2: reminders
                    case 3: report
                    default: log
                    }
                    T("Home readings help your doctor; they don't diagnose. Categories follow the 2025 AHA/ACC guideline. In an emergency, call your local emergency number.")
                        .font(.hs(11)).foregroundStyle(HS.textSubtle).padding(.top, 8)
                }
                .padding(.horizontal, 20).padding(.bottom, 40)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showCuff) { BloodPressureCuffView(perinatal: perinatal) { note = $0 } }
    } }

    @ViewBuilder private var log: some View {
        if let w = BloodPressureStore.average(BloodPressureStore.window(bp.sittings, days: 7)) {
            GlassCard { VStack(alignment: .leading, spacing: 2) {
                T("This week at home").font(.hs(12)).foregroundStyle(HS.textMuted)
                D("\(w.sys)/\(w.dia)").font(.hs(30, .bold)).foregroundStyle(HS.text)
                D(tr(BloodPressureStore.category(w.sys, w.dia)) + " · \(w.sittings) " + tr("sittings")).font(.hs(13)).foregroundStyle(HS.textSecondary)
            }.frame(maxWidth: .infinity, alignment: .leading) }
        }
        GlassCard { VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                IconBadge(symbol: "dot.radiowaves.left.and.right", size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    T("Connect a cuff").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    T("Take a reading with a Bluetooth cuff and it saves here.").font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                Spacer(minLength: 0)
            }
            GoldButton(title: "Connect a cuff") { showCuff = true }
        }.frame(maxWidth: .infinity, alignment: .leading) }
        GlassCard { VStack(alignment: .leading, spacing: 8) {
            T("Add a reading").font(.hs(15, .semibold)).foregroundStyle(HS.text)
            T("Take 2 readings 1 minute apart and add both; they count as one sitting.").font(.hs(12)).foregroundStyle(HS.textMuted)
            HStack {
                TextField(tr("Top"), text: $sys).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                TextField(tr("Bottom"), text: $dia).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                TextField(tr("Pulse"), text: $pulse).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
            }
            let s = Int(sys), d = Int(dia)
            GoldButton(title: "Save reading") {
                guard let s, let d, (60...260).contains(s), (30...180).contains(d), s > d else { return }
                bp.add(.init(at: Date(), sys: s, dia: d, pulse: Int(pulse).flatMap { (30...220).contains($0) ? $0 : nil }))
                note = Numbers.judge(.bp, Double(s), Double(d), male: true, heightIn: 0, perinatal: perinatal)?.words
                sys = ""; dia = ""; pulse = ""
            }
            if let note { T(note).font(.hs(13)).foregroundStyle(HS.textSecondary) }
        }}
        GlassCard { VStack(alignment: .leading, spacing: 3) {
            T("How to measure").font(.hs(14, .semibold)).foregroundStyle(HS.text)
            ForEach(["No caffeine, exercise or smoking for 30 minutes before.", "Empty your bladder, then sit quietly for 5 minutes.",
                     "Back supported, feet flat, legs uncrossed.", "Cuff on bare upper arm, arm resting at heart level.",
                     "Don't talk. Take 2 readings 1 minute apart.", "Morning before medicine, and again in the evening."], id: \.self) { D("• " + tr($0)).font(.hs(12)).foregroundStyle(HS.textSecondary) }
        }.frame(maxWidth: .infinity, alignment: .leading) }
        let f: DateFormatter = { let f = DateFormatter(); f.dateFormat = "EEE MMM d · h:mm a"; return f }()
        ForEach(Array(bp.sittings.suffix(14).reversed().enumerated()), id: \.offset) { _, x in
            HStack {
                VStack(alignment: .leading) {
                    D(f.string(from: x.at)).font(.hs(12)).foregroundStyle(HS.textMuted)
                    D(tr(BloodPressureStore.category(x.sys, x.dia))).font(.hs(11)).foregroundStyle(HS.textSubtle)
                }
                Spacer()
                D("\(x.sys)/\(x.dia)" + (x.pulse.map { "  ♥\($0)" } ?? "")).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                Button { bp.remove(x) } label: { Image(systemName: "xmark").font(.scaled(12)).foregroundStyle(HS.textSubtle) }.buttonStyle(.plain)
                    .accessibilityLabel(tr("Remove"))
            }
        }
    }

    @ViewBuilder private var trends: some View {
        let s = bp.sittings
        if s.count < 2 { T("Add a few readings and your averages and trend show here.").font(.hs(14)).foregroundStyle(HS.textMuted) }
        else {
            HStack(spacing: 10) {
                ForEach([7, 30], id: \.self) { d in
                    let a = BloodPressureStore.average(BloodPressureStore.window(s, days: d))
                    GlassCard { VStack(alignment: .leading) {
                        D(tr("\(d) days")).font(.hs(12)).foregroundStyle(HS.textMuted)
                        D(a.map { "\($0.sys)/\($0.dia)" } ?? "—").font(.hs(22, .bold)).foregroundStyle(HS.text)
                        D(a.map { tr(BloodPressureStore.category($0.sys, $0.dia)) } ?? "").font(.hs(12)).foregroundStyle(HS.textSecondary)
                    }.frame(maxWidth: .infinity, alignment: .leading) }
                }
            }
            let pts = BloodPressureStore.window(s, days: 30)
            if pts.count >= 2 {
                GeometryReader { g in
                    let lo = Double(min(100, (pts.map(\.sys).min() ?? 100) - 5)), hi = Double(max(160, (pts.map(\.sys).max() ?? 160) + 5))
                    let t0 = pts.first!.at.timeIntervalSince1970, span = max(1, pts.last!.at.timeIntervalSince1970 - t0)
                    let y = { (v: Int) in g.size.height * (1 - (Double(v) - lo) / (hi - lo)) }
                    ZStack {
                        ForEach([120, 130], id: \.self) { l in Path { p in p.move(to: .init(x: 0, y: y(l))); p.addLine(to: .init(x: g.size.width, y: y(l))) }.stroke(HS.textSubtle, lineWidth: 1) }
                        Path { p in for (i, x) in pts.enumerated() { let pt = CGPoint(x: g.size.width * (x.at.timeIntervalSince1970 - t0) / span, y: y(x.sys)); i == 0 ? p.move(to: pt) : p.addLine(to: pt) } }
                            .stroke(HS.gold, lineWidth: 2.5)
                    }
                }
                .frame(height: 150).padding(10).background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                T("Top number, last 30 days. Lines at 120 and 130.").font(.hs(11)).foregroundStyle(HS.textSubtle)
            }
            if let e = bp.medicineEffect() {
                let on = e.0, off = e.1
                GlassCard { VStack(alignment: .leading, spacing: 4) {
                    T("Your medicine and your readings").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                    D(tr("Days you took every dose: ") + "\(on.sys)/\(on.dia). " + tr("Days a dose was missed: ") + "\(off.sys)/\(off.dia).").font(.hs(13)).foregroundStyle(HS.textSecondary)
                    if off.sys - on.sys >= 5 { T("Missed doses go with higher readings for you. Reminders can help; never change a dose without your doctor.").font(.hs(12)).foregroundStyle(HS.textMuted) }
                }.frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
    }

    @ViewBuilder private var reminders: some View {
        GlassCard { VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $bp.remindOn) { VStack(alignment: .leading) {
                T("Remind me to measure").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                T("Morning and evening. Skipped when you've already measured.").font(.hs(12)).foregroundStyle(HS.textMuted)
            }}.tint(HS.goldButton)
            if bp.remindOn { NotificationsOffNote() }
            if bp.remindOn {
                DatePicker(tr("Morning"), selection: minuteBinding(\.morning), displayedComponents: .hourAndMinute)
                DatePicker(tr("Evening"), selection: minuteBinding(\.evening), displayedComponents: .hourAndMinute)
            }
        }}
        let w = BloodPressureStore.window(bp.sittings, days: 7)
        let am = min(7, w.filter(\.morning).count), pm = min(7, w.filter { !$0.morning }.count)
        GlassCard { VStack(alignment: .leading, spacing: 6) {
            T("Before a doctor visit").font(.hs(15, .semibold)).foregroundStyle(HS.text)
            D(tr("Measure twice a day for 7 days. This week: ") + "\(am) " + tr("of 7 mornings") + ", \(pm) " + tr("of 7 evenings") + ".").font(.hs(13)).foregroundStyle(HS.textSecondary)
            ProgressView(value: Double(am + pm), total: 14).tint(HS.gold)
        }.frame(maxWidth: .infinity, alignment: .leading) }
    }

    private func minuteBinding(_ k: ReferenceWritableKeyPath<BloodPressureStore, Int>) -> Binding<Date> {
        Binding(get: { Calendar.current.date(bySettingHour: bp[keyPath: k] / 60, minute: bp[keyPath: k] % 60, second: 0, of: Date()) ?? Date() },
                set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); bp[keyPath: k] = (c.hour ?? 0) * 60 + (c.minute ?? 0) })
    }

    @ViewBuilder private var report: some View {
        let text = bp.report()
        GlassCard { VStack(alignment: .leading, spacing: 8) {
            T("For your doctor").font(.hs(15, .semibold)).foregroundStyle(HS.text)
            T("Your averages and every sitting from the last 30 days. You choose who gets it.").font(.hs(12)).foregroundStyle(HS.textMuted)
            ShareLink(item: text, subject: Text(tr("Home blood pressure report"))) { D(tr("Share report")).font(.hs(15, .semibold)).foregroundStyle(HS.gold) }
                .disabled(bp.readings.isEmpty)
        }.frame(maxWidth: .infinity, alignment: .leading) }
        D(text).font(.hs(12)).foregroundStyle(HS.textSecondary)
    }
}
