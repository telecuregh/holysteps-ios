import XCTest
@testable import HolySteps

/// "Download my data" (OWN-BACKUP-CONTRACT 6, MyDataExport.swift): the zip's files and what's in them, never a secret.
final class MyDataExportTests: XCTestCase {
    func testZipWriterRoundTripsThroughZipReader() throws {
        let entries = [ZipWriter.Entry(name: "README.txt", data: Data("hello\n".utf8)),
                       ZipWriter.Entry(name: "café.csv", data: Data("a,b\n1,2\n".utf8)),
                       ZipWriter.Entry(name: "empty.json", data: Data())]
        let zip = ZipWriter.zip(entries)
        let back = try ZipReader.entries(zip)
        XCTAssertEqual(back.map(\.name), entries.map(\.name))
        XCTAssertEqual(back.map(\.data), entries.map(\.data))
    }

    private func sampleInput() throws -> MyDataExport.Input {
        var input = MyDataExport.Input()
        let journal = [JournalEntry(text: "Grateful, today \"truly\"", created: Date(timeIntervalSince1970: 1_800_000_000))]
        let prayers = [PrayerItem(text: "For Mom", forWhom: "Mom")]
        let walk = WalkRecord(id: "w1", start: Date(timeIntervalSince1970: 1_800_000_000), end: Date(timeIntervalSince1970: 1_800_001_800),
                              outdoor: true, planId: "", activeSec: 1500, stillSec: 300, distanceM: 2400, steps: 3100,
                              bandSec: [0, 0, 1500, 0, 0], avgKmh: 4.8, kcal: 120, route: [], prayer: true)
        input.defaults = [
            "journal": try JSONEncoder().encode(journal),
            "prayers": try JSONEncoder().encode(prayers),
            "wyStepHistory": ["2026-12-01": 5000],
            "devotionalPlan": "women_strength_30", "devotionalDay": 4, "devotionalDate": "2026-12-10",
            "readDays": ["2026-12-09"], "bibleChaptersRead": ["John 3"],
            "mens_vitals_v1": try JSONSerialization.data(withJSONObject: [["day": "2026-12-01", "bp": "120/80"]]),
            "name": "Daniel", "stepGoal": 8000,
            // Never exported.
            "kidsPinHash": "abc123", "kidsPinSalt": "salt", "sessionToken": "tok-SECRET", "herCycleKey": "KEY-SECRET",
            "AppleLanguages": ["en"], "ownBackup.folder": Data([1, 2, 3]),
        ]
        input.files = ["walks.json": try JSONEncoder().encode([walk])]
        input.stepsByDay = ["2026-12-02": 7000]
        input.csv = ["cycle.csv": "date,type,detail\n2026-12-01,period_start,\n"]
        input.app = "HolySteps iOS test"
        return input
    }

    func testExportHasTheContractFiles() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let zip = MyDataExport.zip(try sampleInput(), now: now)
        let files = Dictionary(uniqueKeysWithValues: try ZipReader.entries(zip).map { ($0.name, String(decoding: $0.data, as: UTF8.self)) })
        for name in ["README.txt", "all.json", "settings.json", "steps.csv", "walks.csv", "prayers.csv", "journal.csv",
                     "devotional_progress.csv", "bible_progress.csv", "cycle.csv", "mens_health.csv"] {
            XCTAssertNotNil(files[name], name)
        }
        // Areas with nothing in them are left out.
        for name in ["workouts.csv", "groups.csv", "symptoms.csv", "mood.csv"] { XCTAssertNil(files[name], name) }

        let readme = try XCTUnwrap(files["README.txt"])
        XCTAssertTrue(readme.contains("HolySteps: your data")); XCTAssertTrue(readme.contains("HolySteps: tus datos"))
        XCTAssertTrue(try XCTUnwrap(files["journal.csv"]).hasPrefix("created,entry,reflection\n2027-01-15T"))
        XCTAssertTrue(try XCTUnwrap(files["journal.csv"]).contains("\"Grateful, today \"\"truly\"\"\""), "CSV quoting")
        XCTAssertEqual(files["steps.csv"], "date,steps\n2026-12-01,5000\n2026-12-02,7000\n")
        XCTAssertTrue(try XCTUnwrap(files["walks.csv"]).contains("yes,yes,2400,3100,1500,120,4.80"))
        XCTAssertTrue(try XCTUnwrap(files["prayers.csv"]).contains("For Mom,Mom,no"))
        XCTAssertEqual(files["devotional_progress.csv"], "plan,day,last_read\nwomen_strength_30,4,2026-12-10\n")

        let all = try XCTUnwrap(files["all.json"])
        XCTAssertTrue(all.contains("Daniel"))
        XCTAssertTrue(all.contains("\"walks.json\""))
        for secret in ["abc123", "tok-SECRET", "KEY-SECRET", "kidsPinSalt", "ownBackup.folder", "AppleLanguages"] {
            XCTAssertFalse(all.contains(secret), secret)
            XCTAssertFalse(try XCTUnwrap(files["settings.json"]).contains(secret), secret)
        }
        let settings = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(try XCTUnwrap(files["settings.json"]).utf8)) as? [String: Any])
        XCTAssertEqual(settings["name"] as? String, "Daniel")
        XCTAssertNil(settings["journal"], "settings.json holds settings, not logs")
    }

    func testFileName() {
        var c = DateComponents(); c.year = 2026; c.month = 12; c.day = 11; c.hour = 12
        let d = Calendar(identifier: .gregorian).date(from: c)!
        XCTAssertEqual(MyDataExport.fileName(d), "HolySteps-my-data-2026-12-11.zip")
    }

    func testNothingLoggedStillGivesReadmeAndAll() throws {
        let names = MyDataExport.build(MyDataExport.Input()).map(\.name)
        XCTAssertEqual(names, ["README.txt", "all.json", "settings.json"])
    }
}
