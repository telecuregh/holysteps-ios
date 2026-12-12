import Foundation
import SwiftUI

/// "Download my data" (OWN-BACKUP-CONTRACT 6): everything this phone keeps, readable, in one zip made on the phone and
/// saved or shared where the person chooses. Never sent to HolySteps, and not the backup (that one is sealed).
/// `HolySteps-my-data-<yyyy-mm-dd>.zip`: README.txt (English and Spanish), all.json (everything), settings.json and a CSV
/// for each area the phone has (UTF-8, a header row, ISO-8601 dates, US English column names). Areas with nothing in
/// them are left out. Secrets (sign-in, pairing and group keys, PINs, tokens) are never in it.
enum MyDataExport {
    static func fileName(_ date: Date = Date()) -> String { "HolySteps-my-data-\(day(date)).zip" }

    /// What the phone holds, gathered on the main thread (the app's stores live there); building is pure.
    struct Input {
        var defaults: [String: Any] = [:]
        var files: [String: Data] = [:]
        var stepsByDay: [String: Int] = [:]
        /// Ready-made CSVs from the app's own stores (cycle.csv is the Cycle tab's own export).
        var csv: [String: String] = [:]
        var groupIds: [String] = []
        var app = ""
    }

    // MARK: Building (pure)

    static func build(_ input: Input, now: Date = Date()) -> [ZipWriter.Entry] {
        let d = readable(input.defaults)
        var out: [ZipWriter.Entry] = [entry("README.txt", readme)]
        var all: [String: Any] = ["exportedAt": iso(now), "app": input.app, "data": d]
        var files: [String: Any] = [:]
        for (name, data) in input.files { files[name] = readableFile(data) }
        if !files.isEmpty { all["files"] = files }
        if let j = json(all) { out.append(ZipWriter.Entry(name: "all.json", data: j)) }
        let settings = d.filter { $0.value is String || $0.value is NSNumber }
        if let j = json(settings) { out.append(ZipWriter.Entry(name: "settings.json", data: j)) }
        var csvs = input.csv
        csvs["steps.csv"] = csvs["steps.csv"] ?? stepsCSV(input)
        csvs["walks.csv"] = walksCSV(input.files["walks.json"])
        csvs["prayers.csv"] = prayersCSV(input.defaults["prayers"] as? Data)
        csvs["journal.csv"] = journalCSV(input.defaults["journal"] as? Data)
        csvs["devotional_progress.csv"] = devotionalCSV(input.defaults)
        csvs["bible_progress.csv"] = bibleCSV(input.defaults)
        csvs["workouts.csv"] = workoutsCSV(input.defaults["strengthLifts"] as? Data)
        csvs["mens_health.csv"] = mensCSV(d)
        csvs["groups.csv"] = input.groupIds.isEmpty ? nil : table(["group_id"], input.groupIds.sorted().map { [$0] })
        for name in csvs.keys.sorted() { if let c = csvs[name] { out.append(entry(name, c)) } }
        return out
    }

    static func zip(_ input: Input, now: Date = Date()) -> Data { ZipWriter.zip(build(input, now: now), date: now) }

    static let readme = """
    HolySteps: your data
    ====================
    Made on your phone. HolySteps never received a copy.

    all.json - everything HolySteps keeps on this phone, as JSON
    settings.json - your settings
    steps.csv - steps per day
    walks.csv - your recorded walks (routes are in all.json)
    prayers.csv - your prayer list
    journal.csv - your journal entries
    devotional_progress.csv - your devotional plan and day
    bible_progress.csv - chapters read, reading days and highlights
    cycle.csv - period dates, flow, signs and the rest of the Cycle tab
    symptoms.csv - cycle symptoms per day
    mood.csv - cycle mood per day (1 to 5)
    workouts.csv - strength workouts
    mens_health.csv - what you logged in Men's care
    groups.csv - the groups this phone has a key for
    A file is left out when there's nothing in it. Dates are ISO 8601.

    HolySteps: tus datos
    ====================
    Hecho en tu teléfono. HolySteps nunca recibió una copia.

    all.json - todo lo que HolySteps guarda en este teléfono, en JSON
    settings.json - tus ajustes
    steps.csv - pasos por día
    walks.csv - tus caminatas grabadas (las rutas están en all.json)
    prayers.csv - tu lista de oración
    journal.csv - las entradas de tu diario
    devotional_progress.csv - tu plan devocional y el día
    bible_progress.csv - capítulos leídos, días de lectura y resaltados
    cycle.csv - fechas del periodo, flujo, señales y lo demás de la pestaña Ciclo
    symptoms.csv - síntomas del ciclo por día
    mood.csv - ánimo del ciclo por día (de 1 a 5)
    workouts.csv - entrenamientos de fuerza
    mens_health.csv - lo que registraste en Cuidado del hombre
    groups.csv - los grupos para los que este teléfono tiene una clave
    Si un archivo no tiene nada, no se incluye. Las fechas están en ISO 8601.

    """

    // MARK: Areas

    static func stepsCSV(_ input: Input) -> String? {
        var days = input.defaults["wyStepHistory"] as? [String: Int] ?? [:]
        for (k, v) in input.stepsByDay where v > 0 { days[k] = max(days[k] ?? 0, v) }
        guard !days.isEmpty else { return nil }
        return table(["date", "steps"], days.keys.sorted().map { [$0, String(days[$0] ?? 0)] })
    }

    static func walksCSV(_ data: Data?) -> String? {
        guard let data, let walks = try? JSONDecoder().decode([WalkRecord].self, from: data), !walks.isEmpty else { return nil }
        let rows = walks.sorted { $0.start < $1.start }.map { w -> [String] in
            [iso(w.start), iso(w.end), w.outdoor ? "yes" : "no", (w.prayer ?? false) ? "yes" : "no", String(w.distanceM),
             String(w.steps), String(w.activeSec), String(w.kcal), String(format: "%.2f", w.avgKmh)]
        }
        return table(["start", "end", "outdoor", "prayer_walk", "distance_m", "steps", "active_seconds", "calories", "average_kmh"], rows)
    }

    static func prayersCSV(_ data: Data?) -> String? {
        guard let data, let list = try? JSONDecoder().decode([PrayerItem].self, from: data), !list.isEmpty else { return nil }
        let rows = list.map { p -> [String] in
            [iso(p.created), p.text, p.forWhom, p.answered ? "yes" : "no", p.answeredAt.map(iso) ?? "",
             String(p.daysPrayed), p.lastPrayedDay, p.testimony]
        }
        return table(["created", "prayer", "for", "answered", "answered_at", "days_prayed", "last_prayed", "testimony"], rows)
    }

    static func journalCSV(_ data: Data?) -> String? {
        guard let data, let list = try? JSONDecoder().decode([JournalEntry].self, from: data), !list.isEmpty else { return nil }
        return table(["created", "entry", "reflection"], list.map { [iso($0.created), $0.text, $0.reflection ?? ""] })
    }

    static func devotionalCSV(_ d: [String: Any]) -> String? {
        guard let plan = d["devotionalPlan"] as? String else { return nil }
        let day = (d["devotionalDay"] as? NSNumber)?.intValue ?? 1
        return table(["plan", "day", "last_read"], [[plan, String(day), d["devotionalDate"] as? String ?? ""]])
    }

    static func bibleCSV(_ d: [String: Any]) -> String? {
        var rows: [[String]] = []
        for c in (d["bibleChaptersRead"] as? [String] ?? []).sorted() { rows.append(["chapter_read", "", c, ""]) }
        for day in (d["readDays"] as? [String] ?? []).sorted() { rows.append(["reading_day", day, "", ""]) }
        if let h = d["bibleHighlights"] as? Data, let list = try? JSONDecoder().decode([Highlight].self, from: h) {
            for x in list {
                let when = iso(Date(timeIntervalSince1970: TimeInterval(x.atMs) / 1000))
                rows.append(["highlight", when, "\(x.book) \(x.ch):\(x.v)", x.note.isEmpty ? x.text : "\(x.text) | \(x.note)"])
            }
        }
        return rows.isEmpty ? nil : table(["type", "date", "reference", "detail"], rows)
    }

    static func workoutsCSV(_ data: Data?) -> String? {
        guard let data, let list = try? JSONDecoder().decode([Lift].self, from: data), !list.isEmpty else { return nil }
        let rows = list.map { l -> [String] in
            [l.date, l.exercise, String(l.sets.count), l.sets.map { "\($0.reps) x \(String(format: "%g", $0.lb)) lb" }.joined(separator: "; ")]
        }
        return table(["date", "exercise", "sets", "detail"], rows)
    }

    /// Men's care keeps each tool under its own "mens…" key: one row per tool, its content as JSON.
    static func mensCSV(_ d: [String: Any]) -> String? {
        let keys = d.keys.filter { $0.hasPrefix("mens") }.sorted()
        guard !keys.isEmpty else { return nil }
        return table(["item", "value"], keys.map { k in [k, d[k].flatMap(jsonText) ?? ""] })
    }

    // MARK: Helpers

    /// Never exported: technical and system keys, and anything that opens or proves something (keys, PINs, tokens).
    static func isSecretOrSystem(_ k: String) -> Bool {
        let prefixes = ["Apple", "NS", "AK", "com.apple", "WebKit", "INNext", "PK", "MSV", "telemetry.", "trust.", "appCheck.", "ownBackup."]
        if prefixes.contains(where: { k.hasPrefix($0) }) { return true }
        let l = k.lowercased()
        let words = ["token", "secret", "pinhash", "pinsalt", "password", "herCycleKey".lowercased(), "herCycleMyKey".lowercased(),
                     "herCycleCode".lowercased(), "privatekey", "authkey", "backupcode", "accountdoccache"]
        return words.contains(where: { l.contains($0) })
    }

    /// The settings as plain JSON values: dates as ISO 8601, data that holds JSON opened, other data left out.
    static func readable(_ defaults: [String: Any]) -> [String: Any] {
        var out: [String: Any] = [:]
        for (k, v) in defaults where !isSecretOrSystem(k) {
            if let r = plain(v) { out[k] = r }
        }
        return out
    }

    static func plain(_ v: Any) -> Any? {
        switch v {
        case let s as String: return s
        case let n as NSNumber: return n
        case let d as Date: return iso(d)
        case let data as Data:
            guard let o = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
            return plain(o)
        case let a as [Any]: return a.compactMap(plain)
        case let m as [String: Any]:
            var out: [String: Any] = [:]
            for (k, x) in m { if let r = plain(x) { out[k] = r } }
            return out
        case is NSNull: return NSNull()
        default: return nil
        }
    }

    private static func readableFile(_ data: Data) -> Any {
        if let o = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]), let p = plain(o) { return p }
        return "(\(data.count) bytes, not text)"
    }

    static func table(_ header: [String], _ rows: [[String]]) -> String {
        ([header] + rows).map { $0.map(cell).joined(separator: ",") }.joined(separator: "\n") + "\n"
    }

    static func cell(_ v: String) -> String {
        v.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) ? "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : v
    }

    static func iso(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: d)
    }

    static func day(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    private static func json(_ o: Any) -> Data? {
        guard JSONSerialization.isValidJSONObject(o) else { return nil }
        return try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys])
    }

    private static func jsonText(_ o: Any) -> String? {
        if let s = o as? String { return s }
        if let n = o as? NSNumber { return n.stringValue }
        guard JSONSerialization.isValidJSONObject(o), let d = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    private static func entry(_ name: String, _ text: String) -> ZipWriter.Entry { ZipWriter.Entry(name: name, data: Data(text.utf8)) }

    // MARK: Gathering (the app)

    /// Everything on this phone, read now. Main thread: the stores live there.
    @MainActor static func gather(store: AppStore) -> Input {
        var input = Input()
        var all = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]
        // Fields sealed with this phone's own key: their plain JSON, as the backup does.
        for key in SecureStore.managedKeys {
            if let p = SecureStore.plainJSON(forKey: key), let o = try? JSONSerialization.jsonObject(with: p, options: [.fragmentsAllowed]) { all[key] = o }
        }
        input.defaults = all
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        for name in Backup.backedUpFiles where name.hasSuffix(".json") {
            if let d = try? Data(contentsOf: support.appendingPathComponent(name)) { input.files[name] = d }
        }
        input.stepsByDay = StepsModel.shared.stepsByDay
        input.csv["cycle.csv"] = cycleCSV(store)
        let symptoms = CycleLog.shared.symptoms
        if !symptoms.isEmpty {
            input.csv["symptoms.csv"] = table(["date", "symptoms"], symptoms.keys.sorted().map { [$0, (symptoms[$0] ?? []).sorted().joined(separator: "; ")] })
        }
        let mood = CycleMoodTests.shared.mood
        if !mood.isEmpty { input.csv["mood.csv"] = table(["date", "mood_1to5"], mood.keys.sorted().map { [$0, String(mood[$0] ?? 0)] }) }
        input.groupIds = Backup.pairingItems().keys.filter { $0.hasPrefix(SGKeys.prefix) }.map { String($0.dropFirst(SGKeys.prefix.count)) }
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        input.app = "HolySteps iOS \(v)"
        return input
    }

    /// The Cycle tab's own export (CycleExport), when there's anything beyond its two always-there rows.
    @MainActor static func cycleCSV(_ store: AppStore) -> String? {
        let c = CycleExport.csv(store)
        let lines = c.split(separator: "\n").dropFirst().filter { !$0.hasPrefix(",cycle_goal,") && !$0.hasPrefix(",life_stage,") }
        return lines.isEmpty ? nil : c
    }

    /// The zip, written to a temporary file that's readable only while the phone is unlocked.
    @MainActor static func file(store: AppStore) -> URL? {
        let data = zip(gather(store: store))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName())
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            return url
        } catch { return nil }
    }
}

/// Profile → Plan & account → Your data → "Download my data": makes the zip, then offers to save or share it.
struct MyDataExportRow: View {
    @EnvironmentObject var store: AppStore
    @State private var url: URL?
    @State private var busy = false

    var body: some View {
        if let url {
            ShareLink(item: url) {
                SettingsRow(symbol: "square.and.arrow.up", title: "Download my data", value: tr("Ready: save or share your zip"), hex: 0x8B5CF6)
            }
            .buttonStyle(.plain)
        } else {
            Button { make() } label: {
                SettingsRow(symbol: "arrow.down.doc", title: "Download my data",
                            value: busy ? tr("Making your zip…") : tr("Everything on this phone, readable, in a zip made here"), hex: 0x8B5CF6)
            }
            .buttonStyle(.plain)
            .disabled(busy)
            .accessibilityIdentifier("download-my-data")
        }
    }

    private func make() {
        busy = true
        Task { @MainActor in
            url = MyDataExport.file(store: store)
            busy = false
        }
    }
}
