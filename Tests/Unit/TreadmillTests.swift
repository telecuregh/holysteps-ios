import XCTest
import Foundation
#if LOGIC_CHECK
@testable import Logic
#else
@testable import HolySteps
#endif

/// The treadmill's pure logic (TreadmillFTMS.swift, TreadmillSession.swift): the Bluetooth Fitness Machine parser against
/// the vectors shared with the web and Android apps, hand-built packets, a session's sums, the manual entry maths,
/// Wahoo DirCon framing and the workout import choice. Also built on its own with the Swift toolchain on Linux.
final class TreadmillTests: XCTestCase {
    private func close(_ a: Double?, _ b: Double?, _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
        guard let a, let b else { XCTAssertEqual(a == nil, b == nil, msg, file: file, line: line); return }
        XCTAssertEqual(a, b, accuracy: 0.0001, msg, file: file, line: line)
    }

    // MARK: Shared vectors

    func testSharedVectors() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("TreadmillVectors.json")
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let vectors = root["vectors"] as! [[String: Any]]
        XCTAssertGreaterThanOrEqual(vectors.count, 8)
        for v in vectors {
            let name = v["name"] as! String
            let bytes = treadmillBytes(hex: v["hex"] as! String)!
            let expect = v["expect"] as? [String: Any] ?? [:]
            if v["expectError"] != nil || expect["error"] != nil {
                XCTAssertNil(FTMSParser.parseTreadmillData(bytes), name); continue
            }
            guard let s = FTMSParser.parseTreadmillData(bytes) else { XCTFail("rejected: \(name)"); continue }
            func d(_ k: String) -> Double? { (expect[k] as? NSNumber)?.doubleValue }
            close(s.speedKmh, d("speedKmh"), name)
            close(s.avgSpeedKmh, d("avgSpeedKmh"), name)
            XCTAssertEqual(s.distanceM.map(Double.init), d("distanceM"), name)
            close(s.inclinePercent, d("inclinePct"), name)
            close(s.rampAngleDeg, d("rampDeg"), name)
            close(s.elevationGainM, d("posGainM"), name)
            close(s.elevationLossM, d("negGainM"), name)
            close(s.paceMinPerKm, d("paceMinPerKm"), name)
            close(s.avgPaceMinPerKm, d("avgPaceMinPerKm"), name)
            XCTAssertEqual(s.totalKcal.map(Double.init), d("energyKcal"), name)
            XCTAssertEqual(s.kcalPerHour.map(Double.init), d("energyPerHour"), name)
            XCTAssertEqual(s.kcalPerMinute.map(Double.init), d("energyPerMin"), name)
            XCTAssertEqual(s.heartRate.map(Double.init), d("heartRate"), name)
            close(s.met, d("met"), name)
            XCTAssertEqual(s.elapsedSec.map(Double.init), d("elapsedS"), name)
            XCTAssertEqual(s.remainingSec.map(Double.init), d("remainingS"), name)
            XCTAssertEqual(s.forceOnBeltN.map(Double.init), d("forceN"), name)
            XCTAssertEqual(s.powerW.map(Double.init), d("powerW"), name)
        }
    }

    // MARK: Hand-built packets

    func testSpeedOnly() {
        let s = FTMSParser.parseTreadmillData([0x00, 0x00, 0x2C, 0x01])!   // 3.00 km/h
        XCTAssertEqual(s.speedKmh, 3.0)
        XCTAssertNil(s.distanceM); XCTAssertNil(s.heartRate)
    }

    func testSpeedDistanceInclineElapsed() {
        // flags 0x040C: distance, inclination+ramp, elapsed. 5.50 km/h, 1,500 m, 1.0 %, 0.6 deg, 90 s.
        let b: [UInt8] = [0x0C, 0x04, 0x26, 0x02, 0xDC, 0x05, 0x00, 0x0A, 0x00, 0x06, 0x00, 0x5A, 0x00]
        let s = FTMSParser.parseTreadmillData(b)!
        XCTAssertEqual(s.speedKmh!, 5.5, accuracy: 0.001); XCTAssertEqual(s.distanceM, 1500)
        XCTAssertEqual(s.inclinePercent!, 1.0, accuracy: 0.001); XCTAssertEqual(s.rampAngleDeg!, 0.6, accuracy: 0.001)
        XCTAssertEqual(s.elapsedSec, 90)
    }

    func testHeartRateAndZeroMeansNone() {
        XCTAssertEqual(FTMSParser.parseTreadmillData([0x00, 0x01, 0x90, 0x01, 0x8C])!.heartRate, 140)
        XCTAssertNil(FTMSParser.parseTreadmillData([0x00, 0x01, 0x90, 0x01, 0x00])!.heartRate)
    }

    func test24BitDistance() {
        XCTAssertEqual(FTMSParser.parseTreadmillData([0x04, 0x00, 0x00, 0x00, 0x01, 0x02, 0x03])!.distanceM, 0x030201)
        XCTAssertEqual(FTMSParser.parseTreadmillData([0x04, 0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF])!.distanceM, 16_777_215)
    }

    func testTruncatedAndEmptyAreRejected() {
        XCTAssertNil(FTMSParser.parseTreadmillData([]))
        XCTAssertNil(FTMSParser.parseTreadmillData([0x00]))
        XCTAssertNil(FTMSParser.parseTreadmillData([0x00, 0x00, 0x2C]))               // speed cut
        XCTAssertNil(FTMSParser.parseTreadmillData([0x04, 0x00, 0x2C, 0x01, 0x01, 0x02]))   // distance cut
        for n in 0..<12 { _ = FTMSParser.parseTreadmillData(Array([UInt8](repeating: 0xFF, count: n))) }   // never crashes
    }

    func testFeaturesAndHeartRateService() {
        let f = FTMSParser.parseFeatures([0x04, 0x10, 0x00, 0x00, 0, 0, 0, 0])!   // 0x1004: total distance (bit 2) and elapsed time (bit 12)
        XCTAssertTrue(f.totalDistance); XCTAssertFalse(f.averageSpeed); XCTAssertTrue(f.heartRate == false)
        XCTAssertTrue(f.elapsedTime)
        XCTAssertNil(FTMSParser.parseFeatures([1, 2]))
        XCTAssertEqual(FTMSParser.parseHeartRate([0x00, 72]), 72)
        XCTAssertEqual(FTMSParser.parseHeartRate([0x01, 0x90, 0x00]), 144)
        XCTAssertNil(FTMSParser.parseHeartRate([0x00])); XCTAssertNil(FTMSParser.parseHeartRate([0x00, 0]))
    }

    func testHexHelper() {
        XCTAssertEqual(treadmillBytes(hex: "00 1F aB"), [0, 0x1F, 0xAB])
        XCTAssertNil(treadmillBytes(hex: "abc")); XCTAssertNil(treadmillBytes(hex: "zz"))
    }

    // MARK: Session

    func testSessionSumsAndPrefersTheTreadmillOdometer() {
        var s = TreadmillSession()
        var smp = TreadmillSample(); smp.speedKmh = 4.8; smp.distanceM = 1000; smp.inclinePercent = 2
        for i in 0..<60 { smp.distanceM = 1000 + i * 1; s.tick(sample: smp, heartRate: 120, kcalThisSecond: 0.05) }
        XCTAssertEqual(s.activeSec, 60); XCTAssertEqual(s.distanceM, 59, accuracy: 0.001)
        XCTAssertTrue(s.distanceFromTreadmill)
        XCTAssertEqual(s.bandSec[2], 60)   // 4.8 km/h is Moderate
        XCTAssertEqual(s.averageHr, 120); XCTAssertEqual(s.averageInclinePercent, 2, accuracy: 0.001)
        XCTAssertEqual(s.kcal, 3, accuracy: 0.001)
        s.tick(sample: nil, heartRate: nil, kcalThisSecond: 1)
        XCTAssertEqual(s.stillSec, 1); XCTAssertEqual(s.totalSec, 61)
    }

    func testSessionFallsBackToSpeedWithoutOdometerAndTreadmillKcal() {
        var s = TreadmillSession()
        var smp = TreadmillSample(); smp.speedKmh = 3.6; smp.totalKcal = 50
        for _ in 0..<100 { s.tick(sample: smp, heartRate: nil, kcalThisSecond: 0.02) }
        XCTAssertEqual(s.distanceM, 100, accuracy: 0.001); XCTAssertFalse(s.distanceFromTreadmill)
        XCTAssertEqual(s.kcal, 2, accuracy: 0.001)   // the treadmill total never moved: the estimate
        smp.totalKcal = 58; s.tick(sample: smp, heartRate: nil, kcalThisSecond: 0)
        XCTAssertEqual(s.kcal, 8, accuracy: 0.001)
        XCTAssertNil(s.averageHr)
    }

    func testBeltStoppedIsStillTime() {
        var s = TreadmillSession(); var smp = TreadmillSample(); smp.speedKmh = 0.2
        s.tick(sample: smp, heartRate: nil, kcalThisSecond: 1)
        XCTAssertEqual(s.activeSec, 0); XCTAssertEqual(s.stillSec, 1); XCTAssertEqual(s.kcal, 0)
    }

    func testInclineAndStepsMath() {
        XCTAssertEqual(TreadmillMath.inclineMetBonus(kmh: 5, percent: 0), 0)
        XCTAssertEqual(TreadmillMath.inclineMetBonus(kmh: 5, percent: 10), 1.8 * (5000.0 / 60) * 0.1 / 3.5, accuracy: 0.0001)
        XCTAssertEqual(TreadmillMath.estimatedSteps(distanceM: 700, strideM: 0.7), 1000)
        XCTAssertEqual(TreadmillMath.estimatedSteps(distanceM: 0, strideM: 0.7), 0)
        XCTAssertEqual(TreadmillMath.bandIndex(kmh: 0.6), 0); XCTAssertEqual(TreadmillMath.bandIndex(kmh: 7.2), 4)
    }

    // MARK: Manual entry

    func testManualEntry() {
        let (e, p) = TreadmillManual.resolve(speed: 3.0, minutes: 30, distance: nil, incline: 2, km: false)
        XCTAssertNil(p)
        XCTAssertEqual(e!.distanceM, 3.0 * 1.609344 * 0.5 * 1000, accuracy: 0.01); XCTAssertEqual(e!.activeSec, 1800)
        let (e2, _) = TreadmillManual.resolve(speed: nil, minutes: 60, distance: 5, incline: nil, km: true)
        XCTAssertEqual(e2!.avgKmh, 5, accuracy: 0.001)
        XCTAssertEqual(TreadmillManual.resolve(speed: 3, minutes: nil, distance: nil, incline: nil, km: false).1, .needTime)
        XCTAssertEqual(TreadmillManual.resolve(speed: nil, minutes: 20, distance: nil, incline: nil, km: false).1, .needSpeedOrDistance)
        XCTAssertEqual(TreadmillManual.resolve(speed: 40, minutes: 20, distance: nil, incline: nil, km: false).1, .tooFast)
        XCTAssertEqual(TreadmillManual.resolve(speed: 3, minutes: 20, distance: nil, incline: 45, km: false).1, .badIncline)
        XCTAssertEqual(TreadmillManual.resolve(speed: 3, minutes: 9000, distance: nil, incline: nil, km: false).1, .tooLong)
    }

    // MARK: Wi-Fi (DirCon framing)

    func testDirConFraming() {
        XCTAssertEqual(DirCon.discoverServices(seq: 7), [1, 1, 7, 0, 0, 0])
        let en = DirCon.enableNotifications(seq: 2, characteristic: "2ACD")!
        XCTAssertEqual(en.count, 6 + 17); XCTAssertEqual(Array(en[0..<6]), [1, 5, 2, 0, 0, 17])
        XCTAssertEqual(Array(en[6..<22]), treadmillBytes(hex: "00002ACD-0000-1000-8000-00805F9B34FB".replacingOccurrences(of: "-", with: "")))
        XCTAssertEqual(en.last, 1)
        XCTAssertEqual(DirCon.uuidBytes("1826"), treadmillBytes(hex: "00001826-0000-1000-8000-00805F9B34FB".replacingOccurrences(of: "-", with: "")))
        XCTAssertNil(DirCon.uuidBytes("zz"))
    }

    func testDirConPiecesAndNotification() {
        let uuid = DirCon.uuidBytes("2ACD")!
        let msg: [UInt8] = [1, 6, 0, 0, 0, UInt8(16 + 4)] + uuid + [0x00, 0x00, 0x2C, 0x01]
        var buf: [UInt8] = Array(msg[0..<10])
        XCTAssertEqual(DirCon.take(from: &buf)!.count, 0)           // not whole yet
        buf += Array(msg[10...]) + [1, 1, 3, 0, 0, 0]
        let got = DirCon.take(from: &buf)!
        XCTAssertEqual(got.count, 2); XCTAssertTrue(buf.isEmpty)
        let n = DirCon.notification(got[0])!
        XCTAssertEqual(n.short, 0x2ACD)
        XCTAssertEqual(FTMSParser.parseTreadmillData(n.value)?.speedKmh, 3.0)
        var bad: [UInt8] = [9, 1, 0, 0, 0, 0]; XCTAssertNil(DirCon.take(from: &bad))
        var huge: [UInt8] = [1, 1, 0, 0, 0xFF, 0xFF]; XCTAssertNil(DirCon.take(from: &huge))
    }

    func testDirConDiscoveryParsing() {
        let a = DirCon.uuidBytes("1826")!, b = DirCon.uuidBytes("180D")!
        XCTAssertEqual(DirCon.serviceUUIDs(a + b), [a, b])
        let c = DirCon.characteristics(a + DirCon.uuidBytes("2ACD")! + [0x04] + DirCon.uuidBytes("2ACC")! + [0x01])
        XCTAssertEqual(c.count, 2); XCTAssertEqual(c[0].props, 0x04)
    }

    // MARK: From an app (workout import)

    func testImportChoicesDropDuplicatesAndShortOnes() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        func w(_ id: String, _ startMin: Int, _ mins: Int) -> ImportableWorkout {
            ImportableWorkout(id: id, start: t0.addingTimeInterval(Double(startMin * 60)), end: t0.addingTimeInterval(Double((startMin + mins) * 60)),
                              distanceM: 3000, avgHr: nil, kcal: nil, indoor: true, source: "Peloton")
        }
        let all = [w("a", 0, 30), w("b", 100, 3), w("c", 200, 40), w("d", 300, 20), w("e", 400, 20)]
        let saved = [(start: t0.addingTimeInterval(205 * 60), end: t0.addingTimeInterval(235 * 60))]
        let out = WorkoutImport.choices(all, savedIds: ["d"], saved: saved)
        XCTAssertEqual(out.map { $0.id }, ["e", "a"])   // b too short, c overlaps a saved walk, d already imported; newest first
    }

    #if !LOGIC_CHECK
    func testSpeedBandsMatchThePaceBands() {
        XCTAssertEqual(TreadmillMath.bandMinKmh, PaceBand.allCases.map { $0.minKmh })
    }
    #endif
}
