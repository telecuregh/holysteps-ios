import XCTest
import Foundation
#if LOGIC_CHECK
@testable import Logic
#else
@testable import HolySteps
#endif

/// The Bluetooth blood-pressure cuff parser (BloodPressureCuffParser.swift) against the same vectors as the web app's
/// webappAudioBt test. Also built on its own with the Swift toolchain on Linux.
final class BloodPressureCuffTests: XCTestCase {
    private func bytes(_ b: UInt8...) -> [UInt8] { b }

    func testSfloatExamplesAndSpecialValues() {
        XCTAssertEqual(BPCuffParser.sfloat(0x0072), 114)
        for v: UInt16 in [0x07FF, 0x0800, 0x07FE, 0x0802, 0x0801] { XCTAssertNil(BPCuffParser.sfloat(v), String(v, radix: 16)) }
        XCTAssertEqual(BPCuffParser.sfloat(0xF0A0)!, 16, accuracy: 1e-9)
        XCTAssertEqual(BPCuffParser.sfloat(0xF4E2)!, 125, accuracy: 1e-9)
        XCTAssertEqual(BPCuffParser.sfloat(0x0FFF), -1)
        XCTAssertEqual(BPCuffParser.sfloat(0x1007), 70)
    }

    func testMmHgWithTimePulseUserAndStatus() throws {
        let r = try XCTUnwrap(BPCuffParser.parseMeasurement(bytes(0x1e, 0x78, 0x00, 0x50, 0x00, 0x5d, 0x00, 0xea, 0x07, 0x0c, 0x10, 0x07, 0x1e, 0x05, 0x48, 0x00, 0x01, 0x0c, 0x00)))
        XCTAssertEqual(r.unit, .mmHg)
        XCTAssertEqual(r.sys, 120); XCTAssertEqual(r.dia, 80); XCTAssertEqual(r.map, 93); XCTAssertEqual(r.pulse, 72); XCTAssertEqual(r.user, 1)
        XCTAssertEqual(r.time, CuffTime(year: 2026, month: 12, day: 16, hours: 7, minutes: 30, seconds: 5))
        XCTAssertEqual(r.status?.irregularPulse, true)
        XCTAssertEqual(r.status?.pulseRange, .high)
        XCTAssertEqual(r.status?.bodyMovement, false)
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/New_York")!
        let at = BPCuffParser.readingTime(r, now: Date(timeIntervalSince1970: 1_830_000_000), calendar: cal)
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: at)
        XCTAssertEqual([c.year!, c.month!, c.day!, c.hour!, c.minute!, c.second!], [2026, 12, 16, 7, 30, 5])
        XCTAssertTrue(BPCuffParser.isSavable(r))
    }

    func testKpaConvertsAndUnknownMapAndNoOptionalFields() throws {
        let r = try XCTUnwrap(BPCuffParser.parseMeasurement(bytes(0x01, 0xa0, 0xf0, 0x6b, 0xf0, 0xff, 0x07)))
        XCTAssertEqual(r.unit, .kPa)
        XCTAssertEqual(r.sys, 120); XCTAssertEqual(r.dia, 80)
        XCTAssertNil(r.map); XCTAssertNil(r.time); XCTAssertNil(r.pulse)
        let now = Date()
        XCTAssertEqual(BPCuffParser.readingTime(r, now: now), now)
    }

    func testUnknownDateAndTruncatedPackets() throws {
        let r = try XCTUnwrap(BPCuffParser.parseMeasurement(bytes(0x06, 0x72, 0x00, 0x4c, 0x00, 0x56, 0x00, 0, 0, 0, 0, 0, 0, 0, 0x40, 0x00)))
        XCTAssertEqual(r.sys, 114); XCTAssertEqual(r.dia, 76); XCTAssertEqual(r.pulse, 64); XCTAssertNil(r.time)
        XCTAssertNil(BPCuffParser.parseMeasurement(bytes(0x02, 0x78, 0x00, 0x50, 0x00, 0x5d, 0x00, 0xea, 0x07)))   // time stamp cut short
        XCTAssertNil(BPCuffParser.parseMeasurement(bytes(0x00, 0x78)))
        XCTAssertNil(BPCuffParser.parseMeasurement([]))
        XCTAssertNil(BPCuffParser.parseMeasurement(bytes(0x08, 0x78, 0x00, 0x50, 0x00, 0x5d, 0x00)))   // user id promised, missing
        XCTAssertNil(BPCuffParser.parseMeasurement(bytes(0x10, 0x78, 0x00, 0x50, 0x00, 0x5d, 0x00, 0x01)))   // status cut short
        // A cuff clock in the future is not trusted.
        let ahead = try XCTUnwrap(BPCuffParser.parseMeasurement(bytes(0x02, 0x78, 0x00, 0x50, 0x00, 0x5d, 0x00, 0x34, 0x08, 1, 1, 0, 0, 0)))
        let now = Date(timeIntervalSince1970: 1_767_225_600)
        XCTAssertEqual(BPCuffParser.readingTime(ahead, now: now), now)
    }

    func testSpecialValuesGiveNoReadingAndIntermediatePressure() throws {
        // Systolic NaN: parsed, but nothing to save.
        let nan = try XCTUnwrap(BPCuffParser.parseMeasurement(bytes(0x00, 0xff, 0x07, 0x50, 0x00, 0xff, 0x07)))
        XCTAssertNil(nan.sys); XCTAssertFalse(BPCuffParser.isSavable(nan))
        // +INF, -INF and NRes all read as unknown.
        let inf = try XCTUnwrap(BPCuffParser.parseMeasurement(bytes(0x00, 0xfe, 0x07, 0x02, 0x08, 0x00, 0x08)))
        XCTAssertNil(inf.sys); XCTAssertNil(inf.dia); XCTAssertNil(inf.map)
        XCTAssertEqual(BPCuffParser.parseIntermediate(bytes(0x00, 0x55, 0x00, 0xff, 0x07, 0xff, 0x07)), 85)
        XCTAssertNil(BPCuffParser.parseIntermediate(bytes(0x00, 0x55)))
        XCTAssertEqual(BPCuffParser.parseIntermediate(bytes(0x01, 0xa0, 0xf0, 0xff, 0x07, 0xff, 0x07)), 120)
        // Out-of-range numbers are not savable.
        let low = try XCTUnwrap(BPCuffParser.parseMeasurement(bytes(0x04, 0x28, 0x00, 0x1e, 0x00, 0x20, 0x00, 0x10, 0x00)))
        XCTAssertFalse(BPCuffParser.isSavable(low)); XCTAssertNil(BPCuffParser.savablePulse(low))
    }
}
