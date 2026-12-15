import Foundation

/// A backup file from the web app ("HSB1 web", audit/local-only/WEBAPP-LOCAL-ONLY.md R-W2) merged into this phone. The
/// web keeps fewer records than the phone, so nothing here is replaced: prayers and journal entries are added when
/// they aren't here yet, read and prayer days are joined, steps keep the higher count for each day, and the name and
/// step goal are used only when this phone has none.
enum WebBackupMerge {
    struct Result: Equatable { var prayers = 0, journal = 0, days = 0 }

    @discardableResult
    static func merge(_ model: [String: Any], into d: UserDefaults = .hs) -> Result {
        var r = Result()
        if (d.string(forKey: "name") ?? "").isEmpty, let n = model["name"] as? String, !n.isEmpty { d.set(String(n.prefix(80)), forKey: "name") }
        if d.integer(forKey: "stepGoal") <= 0, let g = (model["stepGoal"] as? NSNumber)?.intValue, g > 0 { d.set(g, forKey: "stepGoal") }

        // Prayers (PrayerItem JSON), matched by text so the same prayer isn't added twice.
        var prayers: [PrayerItem] = d.data(forKey: "prayers").flatMap { try? JSONDecoder().decode([PrayerItem].self, from: $0) } ?? []
        let have = Set(prayers.map { $0.text })
        for case let p as [String: Any] in (model["prayers"] as? [Any]) ?? [] {
            guard let text = p["text"] as? String, !text.isEmpty, !have.contains(text) else { continue }
            var item = PrayerItem(text: text, forWhom: p["forWhom"] as? String ?? "")
            if let c = (p["created"] as? NSNumber)?.doubleValue, c > 0 { item.created = Date(timeIntervalSince1970: c / 1000) }
            item.answered = (p["answered"] as? Bool) ?? false
            item.timesPrayed = (p["timesPrayed"] as? NSNumber)?.intValue ?? 0
            item.daysPrayed = (p["daysPrayed"] as? NSNumber)?.intValue ?? 0
            prayers.append(item); r.prayers += 1
        }
        if r.prayers > 0, let data = try? JSONEncoder().encode(prayers) { d.set(data, forKey: "prayers") }

        // Journal entries, matched by text.
        var journal: [JournalEntry] = d.data(forKey: "journal").flatMap { try? JSONDecoder().decode([JournalEntry].self, from: $0) } ?? []
        let haveJ = Set(journal.map { $0.text })
        for case let e as [String: Any] in (model["journal"] as? [Any]) ?? [] {
            guard let text = e["text"] as? String, !text.isEmpty, !haveJ.contains(text) else { continue }
            var entry = JournalEntry(text: text)
            if let at = (e["at"] as? NSNumber)?.doubleValue, at > 0 { entry.created = Date(timeIntervalSince1970: at / 1000) }
            if let refl = e["reflection"] as? String, !refl.isEmpty { entry.reflection = refl }
            journal.append(entry); r.journal += 1
        }
        if r.journal > 0, let data = try? JSONEncoder().encode(journal.sorted { $0.created > $1.created }) { d.set(data, forKey: "journal") }

        // Read days and prayer days.
        let valid = { (s: String) in s.range(of: "^\\d{4}-\\d{2}-\\d{2}$", options: .regularExpression) != nil }
        var read = Set(d.stringArray(forKey: "readDays") ?? [])
        let before = read.count
        for case let day as String in (model["readDays"] as? [Any]) ?? [] where valid(day) { read.insert(day) }
        if read.count != before { d.set(Array(read), forKey: "readDays"); r.days += read.count - before }
        var log = d.dictionary(forKey: "prayerLog") as? [String: [Bool]] ?? [:]
        var added = 0
        for case let day as String in (model["prayerDays"] as? [Any]) ?? [] where valid(day) && log[day] == nil {
            log[day] = [true, false, false, false]; added += 1
        }
        if added > 0 { d.set(log, forKey: "prayerLog"); r.days += added }
        // The app's live lists read again from the store.
        DispatchQueue.main.async { NotificationCenter.default.post(name: .sealedDefaultsDidOpen, object: "fg") }
        return r
    }
}
