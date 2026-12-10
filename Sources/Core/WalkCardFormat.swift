import Foundation

/// The numbers on a walk share card, formatted the same way everywhere (Android's data/WalkCardFormat.kt): distance in
/// the person's unit (miles by default in the US, Profile › Distance Units), time as a clock, steps with separators and
/// pace per mile or kilometer. Pure, for tests (WalkCardTests).
enum WalkCardFormat {
    /// "2.4" (tenths, rounded down so a card never claims more than was walked).
    static func distance(km: Double, unit: DistanceUnit) -> String {
        let tenths = Int(floor(unit.fromKm(max(0, km)) * 10 + 1e-9))
        return "\(tenths / 10).\(tenths % 10)"
    }

    /// "miles" / "kilometers" under the big number ("mile" for exactly 1.0).
    static func unitWord(_ unit: DistanceUnit, distanceText: String) -> String {
        let one = distanceText == "1.0"
        switch unit {
        case .miles: return one ? "mile" : "miles"
        case .kilometers: return one ? "kilometer" : "kilometers"
        }
    }

    /// The walk's length as a clock: "7:05", "42:07", "1:05:12".
    static func duration(_ sec: Int) -> String {
        let s = max(0, sec)
        let h = s / 3600, m = (s % 3600) / 60, r = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, r) : String(format: "%d:%02d", m, r)
    }

    /// Short words for a length of time: "42 min", "1 h 5 min", "2 h".
    static func durationWords(_ sec: Int) -> String {
        let m = max(0, sec) / 60
        let h = m / 60, r = m % 60
        if h == 0 { return "\(m) min" }
        return r == 0 ? "\(h) h" : "\(h) h \(r) min"
    }

    /// "5,230" (US separators on every phone, as the rest of the card).
    static func steps(_ n: Int) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: max(0, n))) ?? "\(max(0, n))"
    }

    /// Seconds per unit as "17:32", or nil when it can't be a walking pace (too short, standing still, a car ride).
    static func pace(sec: Int, km: Double, unit: DistanceUnit) -> String? {
        let units = unit.fromKm(km)
        guard units >= 0.05, sec >= 60 else { return nil }
        let p = Int(Double(sec) / units)
        guard (120...3600).contains(p) else { return nil }
        return String(format: "%d:%02d", p / 60, p % 60)
    }

    /// "17:32 /mi".
    static func paceWithUnit(_ paceText: String, _ unit: DistanceUnit) -> String { "\(paceText) /\(unit.short)" }

    /// The line about prayer on a Prayer Walk card: places prayed for, or minutes walked in prayer (English; the card
    /// translates it with tr).
    static func prayerLine(placesPrayed: Int, prayerMinutes: Int) -> String? {
        if placesPrayed == 1 { return "Prayed for 1 place" }
        if placesPrayed > 1 { return "Prayed for \(placesPrayed) places" }
        if prayerMinutes == 1 { return "1 minute in prayer" }
        if prayerMinutes > 1 { return "\(prayerMinutes) minutes in prayer" }
        return nil
    }

    /// Verses for a Prayer Walk card (each in the Spanish tables), one a day. The same three as Android.
    static let verses: [(text: String, ref: String)] = [
        ("The prayer of a righteous person is powerful and effective.", "James 5:16"),
        ("Your word is a lamp for my feet, a light on my path.", "Psalm 119:105"),
        ("They will run and not grow weary, they will walk and not be faint.", "Isaiah 40:31"),
    ]

    static func verse(dayOfYear: Int) -> (text: String, ref: String) {
        let n = verses.count
        return verses[((dayOfYear % n) + n) % n]
    }
}
