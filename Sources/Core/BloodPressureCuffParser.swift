import Foundation

// Pure logic for the Bluetooth blood-pressure cuff (no CoreBluetooth, no UIKit, so it compiles and is unit tested on Linux too).
// Bluetooth SIG Blood Pressure Service (BLS 1.1, GATT service 0x1810): Blood Pressure Measurement (0x2A35, sent as an
// INDICATION) and the optional Intermediate Cuff Pressure (0x2A36, sent as a notification). Everything is little-endian.
// Ported from the web app's features/bp/ble.ts so both read a cuff identically. Read-only: nothing is written to the cuff.

enum BPCuff {
    static let serviceUUID = "1810"
    static let measurementUUID = "2A35"
    static let intermediateUUID = "2A36"
    /// 1 kPa in mmHg.
    static let kpaToMmHg = 7.500617
}

struct CuffStatus: Equatable, Sendable {
    enum PulseRange: Equatable, Sendable { case ok, high, low }
    var bodyMovement: Bool
    var cuffLoose: Bool
    var irregularPulse: Bool
    var pulseRange: PulseRange?
    var badPosition: Bool
}

/// The cuff's own clock (local time, no time zone).
struct CuffTime: Equatable, Sendable {
    var year: Int, month: Int, day: Int, hours: Int, minutes: Int, seconds: Int
}

struct CuffReading: Equatable, Sendable {
    enum Unit: Equatable, Sendable { case mmHg, kPa }
    /// As sent, in the cuff's own unit.
    var unit: Unit
    var systolic: Double?
    var diastolic: Double?
    var map: Double?
    /// Converted and rounded to whole mmHg (nil when the cuff sent no value).
    var sys: Int?
    var dia: Int?
    var time: CuffTime?
    var pulse: Int?
    var user: Int?
    var status: CuffStatus?
}

enum BPCuffParser {
    /// IEEE 11073-20601 16-bit SFLOAT: a 4-bit signed exponent over a 12-bit signed mantissa, value = mantissa x 10^exponent.
    /// The special values (exponent 0) are NaN 0x07FF, NRes 0x0800, +INF 0x07FE, -INF 0x0802 and reserved 0x0801: all nil.
    static func sfloat(_ raw: UInt16) -> Double? {
        if raw == 0x07FF || raw == 0x0800 || raw == 0x07FE || raw == 0x0802 || raw == 0x0801 { return nil }
        var mantissa = Int(raw & 0x0FFF)
        var exponent = Int(raw >> 12)
        if mantissa >= 0x0800 { mantissa -= 0x1000 }
        if exponent >= 0x8 { exponent -= 0x10 }
        var scale = 1.0
        if exponent >= 0 { for _ in 0..<exponent { scale *= 10 } } else { for _ in 0..<(-exponent) { scale /= 10 } }
        return Double(mantissa) * scale
    }

    /// Blood Pressure Measurement (0x2A35): flags, the three pressures, then the optional fields. nil when the packet is
    /// shorter than its own flags promise (never reads past the end).
    ///
    /// Flags (uint8): bit 0 unit (0 mmHg, 1 kPa), 1 Time Stamp, 2 Pulse Rate, 3 User ID, 4 Measurement Status.
    static func parseMeasurement(_ bytes: [UInt8]) -> CuffReading? {
        guard bytes.count >= 7 else { return nil }
        var r = Reader(bytes)
        guard let flags = r.u8() else { return nil }
        let kpa = flags & 0x01 != 0
        guard let s = r.u16(), let d = r.u16(), let m = r.u16() else { return nil }
        let systolic = sfloat(s), diastolic = sfloat(d), map = sfloat(m)
        var time: CuffTime?
        if flags & 0x02 != 0 {
            guard let year = r.u16(), let month = r.u8(), let day = r.u8(), let h = r.u8(), let mi = r.u8(), let sec = r.u8() else { return nil }
            // Date Time: year 0, month 0 or day 0 mean "not known".
            if year >= 1582, (1...12).contains(Int(month)), (1...31).contains(Int(day)), h <= 23, mi <= 59, sec <= 59 {
                time = CuffTime(year: Int(year), month: Int(month), day: Int(day), hours: Int(h), minutes: Int(mi), seconds: Int(sec))
            }
        }
        var pulse: Int?
        if flags & 0x04 != 0 {
            guard let p = r.u16() else { return nil }
            if let v = sfloat(p), v.isFinite { pulse = Int(v.rounded()) }
        }
        var user: Int?
        if flags & 0x08 != 0 {
            guard let u = r.u8() else { return nil }
            if u != 0xFF { user = Int(u) }
        }
        var status: CuffStatus?
        if flags & 0x10 != 0 {
            guard let b = r.u16() else { return nil }
            let range = (b >> 3) & 0x3
            status = CuffStatus(bodyMovement: b & 0x01 != 0, cuffLoose: b & 0x02 != 0, irregularPulse: b & 0x04 != 0,
                                pulseRange: range == 0 ? .ok : range == 1 ? .high : range == 2 ? .low : nil, badPosition: b & 0x20 != 0)
        }
        func mm(_ x: Double?) -> Int? {
            guard let x, x.isFinite else { return nil }
            return Int((kpa ? x * BPCuff.kpaToMmHg : x).rounded())
        }
        return CuffReading(unit: kpa ? .kPa : .mmHg, systolic: systolic, diastolic: diastolic, map: map, sys: mm(systolic), dia: mm(diastolic),
                           time: time, pulse: pulse, user: user, status: status)
    }

    /// Intermediate Cuff Pressure (0x2A36): the cuff pressure while it inflates, whole mmHg (same layout, first field only).
    static func parseIntermediate(_ bytes: [UInt8]) -> Int? {
        guard bytes.count >= 3 else { return nil }
        guard let v = sfloat(UInt16(bytes[1]) | UInt16(bytes[2]) << 8) else { return nil }
        return Int((bytes[0] & 0x01 != 0 ? v * BPCuff.kpaToMmHg : v).rounded())
    }

    /// The reading's time: the cuff's clock read as local time, unless it is missing, before 2000 or ahead of now.
    static func readingTime(_ r: CuffReading, now: Date, calendar: Calendar = .current) -> Date {
        guard let t = r.time else { return now }
        var c = DateComponents()
        c.year = t.year; c.month = t.month; c.day = t.day; c.hour = t.hours; c.minute = t.minutes; c.second = t.seconds
        guard let d = calendar.date(from: c), d >= Date(timeIntervalSince1970: 946_684_800), d <= now.addingTimeInterval(60) else { return now }
        return d
    }

    /// Whether the app's own input limits accept this reading (top 60-260, bottom 30-180, top above bottom).
    static func isSavable(_ r: CuffReading) -> Bool {
        guard let s = r.sys, let d = r.dia else { return false }
        return (60...260).contains(s) && (30...180).contains(d) && s > d
    }

    /// Pulse within the app's limits (30-220), else nil.
    static func savablePulse(_ r: CuffReading) -> Int? {
        guard let p = r.pulse, (30...220).contains(p) else { return nil }
        return p
    }

    private struct Reader {
        let b: [UInt8]
        var i = 0
        init(_ b: [UInt8]) { self.b = b }
        mutating func u8() -> UInt8? {
            guard i < b.count else { return nil }
            defer { i += 1 }
            return b[i]
        }
        mutating func u16() -> UInt16? {
            guard i + 2 <= b.count else { return nil }
            defer { i += 2 }
            return UInt16(b[i]) | UInt16(b[i + 1]) << 8
        }
    }
}
