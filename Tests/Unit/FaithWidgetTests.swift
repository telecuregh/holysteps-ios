import XCTest
@testable import HolySteps

final class FaithWidgetTests: XCTestCase {
    func testRotationAndFilters() {
        var art = FaithArt()
        XCTAssertEqual(Set((0..<30).map { art.current(day:$0/3,slot:$0%3)[0] }).count,30)
        art.often = false
        XCTAssertEqual(art.current(day:3,slot:0),art.current(day:3,slot:2))
        for t in FaithArt.topics.dropFirst().dropLast() {
            art.topic = t
            XCTAssertEqual(art.pool.count,3)
        }
        art.saved = ["Psalm 46:10"]
        art.topic = "Favorites"
        XCTAssertEqual(art.pool.first?.first,"Psalm 46:10")
    }
}

final class UpgradeAccessTests: XCTestCase {
    func testProfileMedia() throws {
        XCTAssertTrue(try XCTUnwrap(TrainerClips.photo("SQUAT", gender: "")).path.contains("/woman_3d/"))
        XCTAssertTrue(try XCTUnwrap(TrainerClips.photo("PUSH_UP", gender: "")).path.contains("/man_3d/"))
        XCTAssertNil(TrainerClips.photo("UNKNOWN", gender: ""))
        XCTAssertFalse(TrainerClips.hasLoop(try XCTUnwrap(TrainerClips.photo("CRUNCH", gender: "male"))))
        XCTAssertFalse(TrainerClips.hasLoop(try XCTUnwrap(TrainerClips.photo("PUSH_UP_DOWN", gender: "male"))))
        XCTAssertEqual(TrainerClips.art(""), "together")
        let still = try XCTUnwrap(TrainerClips.photo("PUSH_UP", gender: "female"))
        XCTAssertTrue(still.path.contains("/woman_a/"))
        XCTAssertFalse(TrainerClips.hasLoop(still))
        XCTAssertNil(TrainerClips.photo("UNKNOWN", gender: "female"))
        XCTAssertTrue(try XCTUnwrap(TrainerClips.photo("SQUAT", gender: "female")).path.contains("/woman_3d/"))
        XCTAssertTrue(try XCTUnwrap(TrainerClips.photo("SQUAT", gender: "male")).path.contains("/man_3d/"))
    }

    func testAudioCatalog() throws {
        let song = try XCTUnwrap(WorshipMusic.worship.first)
        XCTAssertTrue(song.item.allowed(full:false))
        XCTAssertTrue(try XCTUnwrap(Hymn.all.first).item.allowed(full:false))
        for item in WorshipMusic.worship.dropFirst() {
            XCTAssertFalse(item.item.allowed(full:false))
            XCTAssertTrue(item.item.allowed(full:true))
        }
        XCTAssertTrue(MusicItem(id:"own",title:"Mine",subtitle:"",source:.own(Data())).allowed(full:false))
        let url = try XCTUnwrap(URL(string:"https://example.org/test"))
        XCTAssertFalse(MusicItem(id:"remote",title:"",subtitle:"",source:.remote(url),premium:true).allowed(full:false))
    }
    func testOfferContext() {
        let offer = UpgradeChoice.recording("Evening", "6 min")
        XCTAssertEqual(offer.source,"sleep")
        XCTAssertTrue(offer.detail(faith:false).contains("Stillness"))
        XCTAssertFalse(offer.detail(faith:false).contains("Evening"))
        XCTAssertEqual(UpgradeChoice.treadmill.plan,.fitness)
        XCTAssertEqual(UpgradeChoice.widget.plan,.faith)
    }
}
