import Foundation

// Pure logic for a treadmill session (no CoreBluetooth, no UIKit; compiled and tested on Linux): what one second of
// live data adds up to, the manual entry maths, the steps estimate and the incline's share of the calories. The speed
// bands match PaceBand (WalkLive.swift: stroll, easy, moderate, brisk, power); a unit test keeps the two in step.

enum TreadmillMath {
    /// PaceBand.minKmh, in order.
    static let bandMinKmh: [Double] = [0, 3.2, 4.0, 5.6, 7.0]
    /// Below this the belt counts as standing still.
    static let movingKmh = 0.5
    static let maxKmh = 25.0
    static let maxInclinePercent = 30.0
    static let maxMinutes = 600

    static func bandIndex(kmh: Double) -> Int { bandMinKmh.lastIndex { kmh >= $0 } ?? 0 }

    /// Extra METs for the incline (ACSM walking equation, vertical part: 1.8 x speed in m/min x grade, over 3.5 ml/kg/min
    /// per MET). Walking speeds only; the table METs already cover the flat part.
    static func inclineMetBonus(kmh: Double, percent: Double) -> Double {
        guard kmh > 0, percent > 0 else { return 0 }
        let mPerMin = min(kmh, 8) * 1000 / 60
        return 1.8 * mPerMin * min(percent, maxInclinePercent) / 100 / 3.5
    }

    /// Steps estimated from distance and the person's step length (the app's stride from height, 0.70 m when unknown).
    static func estimatedSteps(distanceM: Double, strideM: Double) -> Int {
        guard distanceM > 0, strideM > 0.2 else { return 0 }
        return Int((distanceM / strideM).rounded())
    }
}

/// A live treadmill session, one tick a second.
struct TreadmillSession: Equatable, Sendable {
    private(set) var activeSec = 0
    private(set) var stillSec = 0
    private(set) var bandSec = [0, 0, 0, 0, 0]
    /// Distance from the speed (m/s added each moving second); the fallback when the treadmill sends no distance.
    private(set) var integratedM = 0.0
    private(set) var baselineDistanceM: Int?
    private(set) var latestDistanceM: Int?
    private(set) var baselineKcal: Int?
    private(set) var latestKcal: Int?
    private(set) var kcalEstimate = 0.0
    private(set) var inclineSum = 0.0
    private(set) var inclineSec = 0
    private(set) var maxInclinePercent = 0.0
    private(set) var hrSum = 0
    private(set) var hrCount = 0
    private(set) var maxHr = 0
    private(set) var topKmh = 0.0

    init() {}

    /// Adds one second. [sample] is the newest Treadmill Data (nil when none arrived lately: the second is still time),
    /// [heartRate] the newest heart rate from the treadmill or a strap, [kcalThisSecond] the app's own estimate for it.
    mutating func tick(sample: TreadmillSample?, heartRate: Int?, kcalThisSecond: Double) {
        if let d = sample?.distanceM {
            if baselineDistanceM == nil { baselineDistanceM = d }
            latestDistanceM = d
        }
        if let k = sample?.totalKcal {
            if baselineKcal == nil { baselineKcal = k }
            latestKcal = k
        }
        if let hr = heartRate ?? sample?.heartRate, hr > 0 {
            hrSum += hr; hrCount += 1; maxHr = max(maxHr, hr)
        }
        let kmh = sample?.speedKmh ?? 0
        guard kmh >= TreadmillMath.movingKmh else { stillSec += 1; return }
        activeSec += 1
        bandSec[TreadmillMath.bandIndex(kmh: kmh)] += 1
        integratedM += kmh / 3.6
        kcalEstimate += max(0, kcalThisSecond)
        topKmh = max(topKmh, kmh)
        if let inc = sample?.inclinePercent {
            let c = min(max(inc, 0), TreadmillMath.maxInclinePercent)
            inclineSum += c; inclineSec += 1; maxInclinePercent = max(maxInclinePercent, c)
        }
    }

    private var odometerUsable: Bool {
        guard let b = baselineDistanceM, let l = latestDistanceM, l >= b else { return false }
        return l > b || integratedM < 1
    }
    /// Meters walked: the treadmill's own odometer since the session began when it has one that only goes up, else the
    /// speed added up.
    var distanceM: Double { odometerUsable ? Double(latestDistanceM! - baselineDistanceM!) : integratedM }
    var distanceFromTreadmill: Bool { odometerUsable }
    /// Calories: the treadmill's own total since the session began when it sends one, else the estimate.
    var kcal: Double {
        if let b = baselineKcal, let l = latestKcal, l > b { return Double(l - b) }
        return kcalEstimate
    }
    var averageKmh: Double { activeSec > 0 ? distanceM / Double(activeSec) * 3.6 : 0 }
    var averageInclinePercent: Double { inclineSec > 0 ? inclineSum / Double(inclineSec) : 0 }
    var averageHr: Int? { hrCount > 0 ? Int((Double(hrSum) / Double(hrCount)).rounded()) : nil }
    var totalSec: Int { activeSec + stillSec }
}

/// "Enter it yourself": speed, incline, minutes and distance typed in the app's unit.
enum TreadmillManual {
    enum Problem: Equatable { case needTime, needSpeedOrDistance, tooFast, tooLong, tooFar, badIncline }

    struct Entry: Equatable {
        let activeSec: Int
        let distanceM: Double
        let avgKmh: Double
        let inclinePercent: Double
    }

    /// [speed] in mph (or km/h when [km]), [distance] in miles (or km), [minutes] whole minutes, [incline] percent.
    /// Needs the minutes and a speed or a distance (the other is worked out; both given: both kept as typed).
    static func resolve(speed: Double?, minutes: Int?, distance: Double?, incline: Double?, km: Bool) -> (Entry?, Problem?) {
        guard let minutes, minutes > 0 else { return (nil, .needTime) }
        guard minutes <= TreadmillMath.maxMinutes else { return (nil, .tooLong) }
        let perUnitKm = km ? 1.0 : 1.609344
        let speedKmh = speed.flatMap { $0 > 0 ? $0 * perUnitKm : nil }
        var distKm = distance.flatMap { $0 > 0 ? $0 * perUnitKm : nil }
        guard speedKmh != nil || distKm != nil else { return (nil, .needSpeedOrDistance) }
        let hours = Double(minutes) / 60
        if distKm == nil, let s = speedKmh { distKm = s * hours }
        guard let dKm = distKm else { return (nil, .needSpeedOrDistance) }
        let avg = dKm / hours
        guard avg <= TreadmillMath.maxKmh, (speedKmh ?? 0) <= TreadmillMath.maxKmh else { return (nil, .tooFast) }
        guard dKm <= 150 else { return (nil, .tooFar) }
        let inc = incline ?? 0
        guard inc >= 0, inc <= TreadmillMath.maxInclinePercent else { return (nil, .badIncline) }
        return (Entry(activeSec: minutes * 60, distanceM: dKm * 1000, avgKmh: avg, inclinePercent: inc), nil)
    }
}

/// Wahoo Direct Connect ("DirCon"), the unofficial open local protocol some trainers and treadmills speak over Wi-Fi:
/// TCP (port 36866 by default) to a service advertised as _wahoo-fitness-tnp._tcp. Messages: a 6-byte header (version 1,
/// type, sequence, response code, data length big-endian) then the data; UUIDs are the raw 128-bit form of the Bluetooth
/// UUIDs, and the values are exactly what Bluetooth would carry (so FTMSParser reads them). Read-only here: only
/// discover, enable notifications and read notifications are ever built. Source: github.com/elfrances/wahoo-fitness-tnp.
enum DirCon {
    static let bonjourType = "_wahoo-fitness-tnp._tcp"
    static let version: UInt8 = 1
    enum MsgType: UInt8 { case discoverServices = 1, discoverCharacteristics = 2, readCharacteristic = 3, writeCharacteristic = 4, enableNotifications = 5, notification = 6 }

    /// "1826" or a full UUID text to its 16 raw bytes (Bluetooth base 0000xxxx-0000-1000-8000-00805F9B34FB).
    static func uuidBytes(_ s: String) -> [UInt8]? {
        let t = s.replacingOccurrences(of: "-", with: "")
        if t.count == 4 { return treadmillBytes(hex: "0000" + t + "00001000800000805F9B34FB") }
        if t.count == 32 { return treadmillBytes(hex: t) }
        return nil
    }

    static func frame(_ type: MsgType, seq: UInt8, data: [UInt8] = []) -> [UInt8] {
        [version, type.rawValue, seq, 0, UInt8(data.count >> 8 & 0xFF), UInt8(data.count & 0xFF)] + data
    }
    static func discoverServices(seq: UInt8) -> [UInt8] { frame(.discoverServices, seq: seq) }
    static func discoverCharacteristics(seq: UInt8, service: String) -> [UInt8]? { uuidBytes(service).map { frame(.discoverCharacteristics, seq: seq, data: $0) } }
    static func enableNotifications(seq: UInt8, characteristic: String, on: Bool = true) -> [UInt8]? {
        uuidBytes(characteristic).map { frame(.enableNotifications, seq: seq, data: $0 + [on ? 1 : 0]) }
    }

    struct Message: Equatable {
        let type: UInt8
        let seq: UInt8
        let code: UInt8
        let data: [UInt8]
    }

    /// Takes whole messages off the front of [buffer] (TCP delivers pieces); a bad version byte or a message larger than
    /// 4 KB returns nil: close the connection.
    static func take(from buffer: inout [UInt8]) -> [Message]? {
        var out: [Message] = []
        while buffer.count >= 6 {
            guard buffer[0] == version else { return nil }
            let len = Int(buffer[4]) << 8 | Int(buffer[5])
            guard len <= 4096 else { return nil }
            guard buffer.count >= 6 + len else { break }
            out.append(Message(type: buffer[1], seq: buffer[2], code: buffer[3], data: Array(buffer[6..<(6 + len)])))
            buffer.removeFirst(6 + len)
        }
        return out
    }

    /// The 16-byte UUIDs inside a discover response's data (Discover Services: all of it; Discover Characteristics: after
    /// the service UUID, 17-byte records of UUID and property bits).
    static func serviceUUIDs(_ data: [UInt8]) -> [[UInt8]] { stride(from: 0, to: data.count - 15, by: 16).map { Array(data[$0..<($0 + 16)]) } }
    static func characteristics(_ data: [UInt8]) -> [(uuid: [UInt8], props: UInt8)] {
        guard data.count >= 16 else { return [] }
        let rest = Array(data[16...])
        return stride(from: 0, to: rest.count - 16, by: 17).map { (Array(rest[$0..<($0 + 16)]), rest[$0 + 16]) }
    }

    /// A notification's characteristic (as a 16-bit number when it sits on the Bluetooth base) and its value.
    static func notification(_ m: Message) -> (short: UInt16?, value: [UInt8])? {
        guard m.type == MsgType.notification.rawValue, m.data.count >= 16 else { return nil }
        let u = Array(m.data[0..<16])
        let base: [UInt8] = [0, 0, 0, 0, 0, 0, 0x10, 0, 0x80, 0, 0, 0x80, 0x5F, 0x9B, 0x34, 0xFB]
        let onBase = u[0] == 0 && u[1] == 0 && Array(u[4...]) == Array(base[4...])
        return (onBase ? UInt16(u[2]) << 8 | UInt16(u[3]) : nil, Array(m.data[16...]))
    }
}

/// "From an app": a workout the treadmill's own app wrote to Apple Health, reduced to what the screens need. Pure so the
/// choice and the de-duplication are tested on Linux.
struct ImportableWorkout: Equatable, Sendable, Identifiable {
    let id: String
    let start: Date
    let end: Date
    let distanceM: Double?
    let avgHr: Int?
    let kcal: Double?
    let indoor: Bool
    /// "Peloton", "Apple Watch" ...: the app or device that wrote it, for the row's label.
    let source: String
    var durationSec: Int { max(0, Int(end.timeIntervalSince(start))) }
}

enum WorkoutImport {
    static let maxAgeDays = 30
    /// A workout is a duplicate of a saved walk when their times overlap by at least half of the shorter one.
    static func overlaps(_ w: ImportableWorkout, savedStart: Date, savedEnd: Date) -> Bool {
        let a = max(w.start, savedStart), b = min(w.end, savedEnd)
        let overlap = b.timeIntervalSince(a)
        let shorter = min(w.end.timeIntervalSince(w.start), savedEnd.timeIntervalSince(savedStart))
        return overlap > 0 && shorter > 0 && overlap >= shorter / 2
    }
    /// Newest first, 5 minutes or longer, not already saved (by workout id or by overlap with a saved walk), at most [limit].
    static func choices(_ all: [ImportableWorkout], savedIds: Set<String>, saved: [(start: Date, end: Date)], limit: Int = 20) -> [ImportableWorkout] {
        let fresh = all.filter { w in
            w.durationSec >= 300 && !savedIds.contains(w.id) && !saved.contains { s in overlaps(w, savedStart: s.start, savedEnd: s.end) }
        }
        return Array(fresh.sorted { $0.start > $1.start }.prefix(limit))
    }
}
