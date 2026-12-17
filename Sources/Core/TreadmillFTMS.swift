import Foundation

// Pure logic for the Treadmill feature (no CoreBluetooth, no UIKit, so it compiles and is unit tested on Linux too).
// Bluetooth SIG Fitness Machine Service (FTMS 1.0, GATT service 0x1826): Treadmill Data (0x2ACD), Fitness Machine
// Feature (0x2ACC) and the Heart Rate Measurement (0x2A37) of the optional Heart Rate service (0x180D). Everything is
// little-endian. Read-only: HolySteps never writes to the treadmill.
//
// Pace (Instantaneous and Average, flag bits 5 and 6): a uint8 with 0.1 resolution, read as value / 10 minutes per km.
// The unit is not confirmed by the SIG PDF text (checked by the web agent, no further research), so the code is kept as
// is. 0 and 0xFF mean not available. HolySteps does not show pace; the screens use speed. Vectors need no change.

enum FTMS {
    static let serviceUUID = "1826"
    static let treadmillDataUUID = "2ACD"
    static let featureUUID = "2ACC"
    static let heartRateServiceUUID = "180D"
    static let heartRateMeasurementUUID = "2A37"
}

/// One Treadmill Data notification. Every field is nil when the treadmill leaves it out or says "not available".
struct TreadmillSample: Equatable, Sendable {
    /// Instantaneous speed, km/h (the wire unit is 0.01 km/h).
    var speedKmh: Double?
    var avgSpeedKmh: Double?
    /// Total distance so far, meters (uint24).
    var distanceM: Int?
    /// Incline, percent (wire: sint16, 0.1 %).
    var inclinePercent: Double?
    /// Ramp angle, degrees (wire: sint16, 0.1 degree).
    var rampAngleDeg: Double?
    var elevationGainM: Double?
    var elevationLossM: Double?
    /// Instantaneous / average pace (wire: uint8, 0.1; treadmills send minutes per km). Kept as sent; the screens use speed.
    var paceMinPerKm: Double?
    var avgPaceMinPerKm: Double?
    var totalKcal: Int?
    var kcalPerHour: Int?
    var kcalPerMinute: Int?
    var heartRate: Int?
    var met: Double?
    /// Elapsed time on the treadmill's own clock, seconds.
    var elapsedSec: Int?
    var remainingSec: Int?
    var forceOnBeltN: Int?
    var powerW: Int?
}

/// What the treadmill says it can report (Fitness Machine Feature, 0x2ACC: the first uint32).
struct FTMSFeatures: Equatable, Sendable {
    let raw: UInt32
    var averageSpeed: Bool { raw & (1 << 0) != 0 }
    var cadence: Bool { raw & (1 << 1) != 0 }
    var totalDistance: Bool { raw & (1 << 2) != 0 }
    var inclination: Bool { raw & (1 << 3) != 0 }
    var elevationGain: Bool { raw & (1 << 4) != 0 }
    var pace: Bool { raw & (1 << 5) != 0 }
    var stepCount: Bool { raw & (1 << 6) != 0 }
    var resistanceLevel: Bool { raw & (1 << 7) != 0 }
    var strideCount: Bool { raw & (1 << 8) != 0 }
    var expendedEnergy: Bool { raw & (1 << 9) != 0 }
    var heartRate: Bool { raw & (1 << 10) != 0 }
    var metabolicEquivalent: Bool { raw & (1 << 11) != 0 }
    var elapsedTime: Bool { raw & (1 << 12) != 0 }
    var remainingTime: Bool { raw & (1 << 13) != 0 }
    var powerMeasurement: Bool { raw & (1 << 14) != 0 }
}

enum FTMSParser {
    /// Reads a Treadmill Data (0x2ACD) value. Returns nil for a packet too short for what its own flags promise (never
    /// reads past the end, never crashes).
    ///
    /// Flags (uint16): bit 0 "More Data" (inverted: 0 means Instantaneous Speed IS present, and it is the only field
    /// that works this way), bit 1 Average Speed, 2 Total Distance, 3 Inclination and Ramp Angle, 4 Elevation Gain,
    /// 5 Instantaneous Pace, 6 Average Pace, 7 Expended Energy, 8 Heart Rate, 9 Metabolic Equivalent, 10 Elapsed Time,
    /// 11 Remaining Time, 12 Force on Belt and Power Output. The fields follow the flags in that order.
    static func parseTreadmillData(_ bytes: [UInt8]) -> TreadmillSample? {
        var r = Reader(bytes)
        guard let flags = r.u16() else { return nil }
        func bit(_ n: Int) -> Bool { flags & (1 << UInt16(n)) != 0 }
        var s = TreadmillSample()
        if !bit(0) {
            guard let v = r.u16() else { return nil }
            s.speedKmh = Double(v) / 100
        }
        if bit(1) {
            guard let v = r.u16() else { return nil }
            s.avgSpeedKmh = Double(v) / 100
        }
        if bit(2) {
            guard let v = r.u24() else { return nil }
            s.distanceM = Int(v)
        }
        if bit(3) {
            guard let inc = r.i16(), let ramp = r.i16() else { return nil }
            // 0x7FFF is "data not available" for both.
            if inc != 0x7FFF { s.inclinePercent = Double(inc) / 10 }
            if ramp != 0x7FFF { s.rampAngleDeg = Double(ramp) / 10 }
        }
        if bit(4) {
            guard let up = r.u16(), let down = r.u16() else { return nil }
            if up != 0xFFFF { s.elevationGainM = Double(up) / 10 }
            if down != 0xFFFF { s.elevationLossM = Double(down) / 10 }
        }
        if bit(5) {
            guard let v = r.u8() else { return nil }
            if v != 0 && v != 0xFF { s.paceMinPerKm = Double(v) / 10 }
        }
        if bit(6) {
            guard let v = r.u8() else { return nil }
            if v != 0 && v != 0xFF { s.avgPaceMinPerKm = Double(v) / 10 }
        }
        if bit(7) {
            guard let total = r.u16(), let perHour = r.u16(), let perMin = r.u8() else { return nil }
            if total != 0xFFFF { s.totalKcal = Int(total) }
            if perHour != 0xFFFF { s.kcalPerHour = Int(perHour) }
            if perMin != 0xFF { s.kcalPerMinute = Int(perMin) }
        }
        if bit(8) {
            guard let v = r.u8() else { return nil }
            // 0 means the treadmill has no heart rate to give right now.
            if v != 0 && v != 0xFF { s.heartRate = Int(v) }
        }
        if bit(9) {
            guard let v = r.u8() else { return nil }
            if v != 0xFF { s.met = Double(v) / 10 }
        }
        if bit(10) {
            guard let v = r.u16() else { return nil }
            if v != 0xFFFF { s.elapsedSec = Int(v) }
        }
        if bit(11) {
            guard let v = r.u16() else { return nil }
            if v != 0xFFFF { s.remainingSec = Int(v) }
        }
        if bit(12) {
            guard let force = r.i16(), let power = r.i16() else { return nil }
            if force != 0x7FFF { s.forceOnBeltN = Int(force) }
            if power != 0x7FFF { s.powerW = Int(power) }
        }
        return s
    }

    /// Fitness Machine Feature (0x2ACC): two uint32, the machine features then the target settings. nil when short.
    static func parseFeatures(_ bytes: [UInt8]) -> FTMSFeatures? {
        var r = Reader(bytes)
        guard let f = r.u32() else { return nil }
        return FTMSFeatures(raw: f)
    }

    /// Heart Rate Measurement (0x2A37): flags bit 0 says whether the value is uint8 or uint16. nil when short or 0.
    static func parseHeartRate(_ bytes: [UInt8]) -> Int? {
        var r = Reader(bytes)
        guard let flags = r.u8() else { return nil }
        let v: Int
        if flags & 1 == 0 { guard let b = r.u8() else { return nil }; v = Int(b) }
        else { guard let w = r.u16() else { return nil }; v = Int(w) }
        return v > 0 && v <= 250 ? v : nil
    }

    /// Bounds-checked little-endian reader.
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
        mutating func i16() -> Int16? { u16().map { Int16(bitPattern: $0) } }
        mutating func u24() -> UInt32? {
            guard i + 3 <= b.count else { return nil }
            defer { i += 3 }
            return UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16
        }
        mutating func u32() -> UInt32? {
            guard i + 4 <= b.count else { return nil }
            defer { i += 4 }
            return UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
        }
    }
}

/// Hex text ("00 1f", "001F") to bytes; nil on a bad character or an odd length. For tests and logs.
func treadmillBytes(hex: String) -> [UInt8]? {
    let digits = hex.filter { !$0.isWhitespace }
    guard digits.count % 2 == 0 else { return nil }
    var out: [UInt8] = []
    var it = digits.makeIterator()
    while let a = it.next(), let b = it.next() {
        guard let hi = a.hexDigitValue, let lo = b.hexDigitValue else { return nil }
        out.append(UInt8(hi * 16 + lo))
    }
    return out
}
