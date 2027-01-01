import Foundation
import SwiftUI

@MainActor
enum DailyActivity {
    private static var busy = false
    static func foreground() async {
        #if !DEBUG && !targetEnvironment(simulator)
        let usage = UsageCounts.shared
        guard !busy, usage.enabled, usage.ageKnown(), !UsageCounts.excluded else { return }
        let d = UserDefaults.hs
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/New_York")
        formatter.dateFormat = "yyyy-MM-dd"
        let day = formatter.string(from: Date())
        guard d.string(forKey: "presence.sent") != day,
              let url = URL(string: AppLinks.site + "/holysteps/api/v2/integrity/presence") else { return }
        busy = true
        defer { busy = false }
        let prior = d.string(forKey: "presence.day") == day ? d.string(forKey: "presence.receipt") : nil
        let receipt = prior ?? UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        d.set(receipt, forKey: "presence.receipt")
        d.set(day, forKey: "presence.day")
        let body: [String: Any] = ["day":day,"receipt":receipt,"app":"ios",
            "build":Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0",
            "first":d.string(forKey:"presence.sent") == nil,"warning":AppIntegrity.tampered]
        var request = URLRequest(url:url,timeoutInterval:12)
        request.httpMethod = "POST"
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject:body)
        if let pass = await Integrity.shared.current() { request.setValue(pass,forHTTPHeaderField:Integrity.header) }
        guard usage.enabled, !UsageCounts.excluded else { return }
        let (status, _) = await UsageCounts.perform(request)
        if status == 200 { d.set(day, forKey:"presence.sent") }
        #endif
    }
}

enum AccountCountRules {
    static let standard = Set("home profile settings search plans faith_tab bible listen devotion verses verse_memory reading_plan quiz music hymns sermon stories studies bible_map journeys audio_sanctuary community groups live widgets today_open walk_finish duels church garden readtogether tradition explain rewards".split(separator: " ").map(String.init))
    static let expanded = Set("fitness_tab walks fitness workouts form_coach programs treadmill app_open session_start foreground_minute devotion_done workout_done".split(separator: " ").map(String.init))
    static func accepts(_ id: String, expandedConsent: Bool) -> Bool {
        standard.contains(id) || (expandedConsent && expanded.contains(id))
    }
    static func day(_ now: Date = Date(), offset: Int = 0) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        let date = cal.date(byAdding: .day, value: offset, to: now) ?? now
        return String(format: "%04d-%02d-%02d", cal.component(.year, from: date), cal.component(.month, from: date), cal.component(.day, from: date))
    }
    static func newVisit(_ left: Date?, now: Date) -> Bool {
        left.map { now.timeIntervalSince($0) >= 1800 } ?? true
    }
}

@MainActor
final class SharedCounts: ObservableObject {
    static let shared = SharedCounts()
    static let notice = "Share daily account counts? These include app opens, sessions, whole minutes on screen, features such as Bible and fitness, and devotional, workout and walk completions. A random code links daily totals to your account for up to 30 days. Reports show groups only. No IP address, location, private content or health measurements in these counts. Turn off to remove this device’s counts."
    private let d = UserDefaults.hs
    @Published private(set) var choice = UserDefaults.hs.object(forKey:"counts.v2.yes") as? Bool
    @Published private(set) var expanded = UserDefaults.hs.bool(forKey:"counts.v3.accepted")
    private var eligible: Bool { AgeGate.band == .adult && !UsageCounts.excluded && UsageCounts.shared.enabled }
    private var receipt: String { UUID().uuidString.lowercased().replacingOccurrences(of:"-",with:"") }
    private var todayShown = ""
    private var visible = false
    private var left: Date?
    private var timer: Task<Void, Never>?
    private var flushing = false
    private var revision = 0
    private let pendingKey = "counts.v3.pending"
    private var pending: [[String:String]] {
        get { d.object(forKey: pendingKey) as? [[String:String]] ?? [] }
        set { d.set(Array(newValue.suffix(60)), forKey: pendingKey) }
    }
    // Installation nonce only, outside profile exports and excluded from iCloud.
    private var currentID:String? {
        var path = FileManager.default.urls(for:.libraryDirectory,in:.userDomainMask)[0].appendingPathComponent("coverage-install.v2")
        do {
            if FileManager.default.fileExists(atPath:path.path) {
                let value = try String(contentsOf:path,encoding:.utf8)
                return value.count == 32 && value.allSatisfy({ $0.isHexDigit }) ? value : nil
            }
            let value=receipt
            try Data(value.utf8).write(to:path,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
            var flags=URLResourceValues()
            flags.isExcludedFromBackup=true
            try path.setResourceValues(flags)
            return value
        } catch { return nil }
    }

    func end() {
        background()
        left = nil
        todayShown = ""
        pending = []
        revision += 1
    }
    func choose(_ value: Bool) {
        guard !value || (eligible && Account.username != nil && ServerAccount.shared.uid != nil) else { return }
        revision += 1
        pending = []
        LinkedUsage.shared.countsTurnedOff()
        choice = value
        expanded = value
        d.set(value, forKey:"counts.v2.yes")
        d.set(value, forKey:"counts.v3.accepted")
        d.set(value ? ServerAccount.shared.uid : nil, forKey:"counts.v3.owner")
        d.removeObject(forKey:"counts.v2.confirmed")
        timer?.cancel()
        if value && visible { startTimer() }
        Task { await flush() }
    }
    func today() {
        let day = AccountCountRules.day()
        guard sharing, todayShown != day else { return }
        todayShown = day
        enqueue("today_open")
    }
    private var sharing: Bool {
        guard eligible, choice == true, Account.username != nil, let uid = ServerAccount.shared.uid else { return false }
        if let owner = d.string(forKey:"counts.v3.owner") { return owner == uid }
        guard !expanded else { return false }
        d.set(uid, forKey:"counts.v3.owner")
        return true
    }
    private func startTimer() {
        timer?.cancel()
        guard expanded, sharing else { return }
        timer = Task {
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { return }
                guard visible, sharing, !Task.isCancelled else { return }
                enqueue("foreground_minute")
            }
        }
    }
    func foreground() {
        guard !visible else { return }
        visible = true
        if choice == true, let owner = d.string(forKey:"counts.v3.owner"),
           let uid = ServerAccount.shared.uid, owner != uid { choose(false); return }
        guard sharing else { if choice == false { Task { await flush() } }; return }
        if expanded {
            enqueue("app_open")
            if AccountCountRules.newVisit(left, now: Date()) { enqueue("session_start") }
            startTimer()
        } else { enqueue("") }
    }
    func background() {
        guard visible else { return }
        visible = false
        left = Date()
        timer?.cancel()
        timer = nil
    }
    func send(_ feature: String) async { enqueue(feature) }
    func enqueue(_ feature: String) {
        guard sharing, feature.isEmpty || AccountCountRules.accepts(feature, expandedConsent: expanded) else { return }
        pending.append(["day": AccountCountRules.day(), "receipt": receipt, "feature": feature])
        Task { await flush() }
    }
    private func flush() async {
        #if !DEBUG && !targetEnvironment(simulator)
        guard !flushing, let yes = choice, !yes || sharing, let id = currentID,
              let url = URL(string: AppLinks.site+"/holysteps/api/account/coverage") else { return }
        let generation = revision
        flushing = true
        defer {
            flushing = false
            if revision != generation { Task { await flush() } }
        }
        var request = URLRequest(url:url,timeoutInterval:12)
        request.httpMethod = "POST"
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        let day = AccountCountRules.day()
        let yesterday = AccountCountRules.day(offset: -1)
        var body: [String:Any] = ["device":id,"adult":true,"notice":expanded ? "aggregate-v3" : "aggregate-v2"]
        let sent = d.string(forKey:"counts.v2.confirmed")
        if yes ? sent != day : sent == nil {
            body["action"] = yes ? "yes" : "no"
            request.httpBody = try? JSONSerialization.data(withJSONObject:body)
            let (code,_) = await UsageCounts.perform(request)
            guard code == 200, revision == generation else { return }
            d.set(day,forKey:"counts.v2.confirmed")
        }
        guard yes, sharing else { return }
        pending = pending.filter { $0["day"] == day || $0["day"] == yesterday }
        while let item = pending.first, sharing, revision == generation {
            guard let token = await ServerAccount.shared.token(), sharing, revision == generation else { return }
            body["action"] = "count"
            for key in ["feature","receipt","day"] { body[key] = item[key] }
            request.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
            request.httpBody = try? JSONSerialization.data(withJSONObject:body)
            let (status,_) = await UsageCounts.perform(request)
            guard revision == generation, let status, [200,400,403].contains(status) else { return }
            if pending.first == item { pending.removeFirst() }
        }
        #endif
    }
}
struct SharedCountsSetting: View {
    @ObservedObject private var sharing = SharedCounts.shared
    var body: some View {
        if AgeGate.band == .adult && !UsageCounts.excluded {
            let es = Locale.preferredLanguages.first?.hasPrefix("es") == true
            Toggle(es ? "Compartir recuentos de mi cuenta" : "Share my account counts",isOn: Binding(get:{sharing.choice == true},set:{sharing.choose($0)}))
                .disabled(sharing.choice != true && (!UsageCounts.shared.enabled || Account.username == nil))
            Text(es ? "¿Compartir recuentos diarios de tu cuenta? Incluyen aperturas, sesiones, minutos en pantalla, funciones como Biblia y ejercicio, y devocionales, entrenamientos y caminatas completados. Un código aleatorio vincula los totales a tu cuenta hasta 30 días. Solo se muestran grupos. Sin dirección IP, ubicación, contenido privado ni datos de salud en estos recuentos. Desactiva la opción para borrar los de este dispositivo." : SharedCounts.notice).font(.footnote)
            if sharing.choice == true && !sharing.expanded {
                Button(es ? "Incluir los nuevos recuentos" : "Include the new counts") { sharing.choose(true) }
            }
        }
    }
}
