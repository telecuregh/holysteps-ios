import XCTest
@testable import HolySteps

/// The walk share card (Dec 9 2026): the numbers' formatting (same rules as Android's WalkCardFormatTest), Faith in
/// Fitness on the card, and the label-free map (no label layer can ever be decoded or drawn).
final class WalkCardTests: XCTestCase {
    override func tearDown() { I18n.shared.setChoice(.system); super.tearDown() }

    // MARK: Formatting

    func testDistanceRoundsDownInTheChosenUnit() {
        XCTAssertEqual(WalkCardFormat.distance(km: 1.609344, unit: .miles), "1.0")
        XCTAssertEqual(WalkCardFormat.distance(km: 1.609344, unit: .kilometers), "1.6")
        XCTAssertEqual(WalkCardFormat.distance(km: 3.9, unit: .miles), "2.4")        // 2.423 mi, never rounded up
        XCTAssertEqual(WalkCardFormat.distance(km: 0.0999, unit: .kilometers), "0.0")
        XCTAssertEqual(WalkCardFormat.distance(km: -2, unit: .miles), "0.0")
        XCTAssertEqual(WalkCardFormat.distance(km: 12.34, unit: .kilometers), "12.3")
    }

    func testUnitWords() {
        XCTAssertEqual(WalkCardFormat.unitWord(.miles, distanceText: "1.0"), "mile")
        XCTAssertEqual(WalkCardFormat.unitWord(.miles, distanceText: "2.4"), "miles")
        XCTAssertEqual(WalkCardFormat.unitWord(.kilometers, distanceText: "1.0"), "kilometer")
        XCTAssertEqual(WalkCardFormat.unitWord(.kilometers, distanceText: "0.5"), "kilometers")
        XCTAssertEqual(DistanceUnit.miles.short, "mi")
        XCTAssertEqual(DistanceUnit.kilometers.short, "km")
    }

    func testDuration() {
        XCTAssertEqual(WalkCardFormat.duration(0), "0:00")
        XCTAssertEqual(WalkCardFormat.duration(425), "7:05")
        XCTAssertEqual(WalkCardFormat.duration(2527), "42:07")
        XCTAssertEqual(WalkCardFormat.duration(3912), "1:05:12")
        XCTAssertEqual(WalkCardFormat.duration(-5), "0:00")
        XCTAssertEqual(WalkCardFormat.durationWords(2527), "42 min")
        XCTAssertEqual(WalkCardFormat.durationWords(3900), "1 h 5 min")
        XCTAssertEqual(WalkCardFormat.durationWords(7200), "2 h")
    }

    func testStepsUseUSSeparators() {
        XCTAssertEqual(WalkCardFormat.steps(5230), "5,230")
        XCTAssertEqual(WalkCardFormat.steps(1_234_567), "1,234,567")
        XCTAssertEqual(WalkCardFormat.steps(12), "12")
        XCTAssertEqual(WalkCardFormat.steps(-3), "0")
    }

    func testPace() {
        // 20 minutes for a mile: 20:00 /mi, or 12:25 /km.
        XCTAssertEqual(WalkCardFormat.pace(sec: 1200, km: 1.609344, unit: .miles), "20:00")
        XCTAssertEqual(WalkCardFormat.pace(sec: 1200, km: 1.609344, unit: .kilometers), "12:25")
        XCTAssertEqual(WalkCardFormat.paceWithUnit("20:00", .miles), "20:00 /mi")
        XCTAssertEqual(WalkCardFormat.paceWithUnit("12:25", .kilometers), "12:25 /km")
        XCTAssertNil(WalkCardFormat.pace(sec: 59, km: 1, unit: .kilometers), "under a minute")
        XCTAssertNil(WalkCardFormat.pace(sec: 600, km: 0.04, unit: .kilometers), "too short to be a pace")
        XCTAssertNil(WalkCardFormat.pace(sec: 600, km: 10, unit: .kilometers), "a car ride, not a walk")
        XCTAssertNil(WalkCardFormat.pace(sec: 7200, km: 1, unit: .kilometers), "standing still")
    }

    func testColumnsFollowTheUnitAndHidePace() {
        let mi = SharedWalkStats(distanceTenths: 24, minutes: 42, steps: 5230, paceSecPerUnit: 1052, coarse: false, unit: .miles, seconds: 2527)
        XCTAssertEqual(WalkShareCard.columns(mi).map(\.value), ["42:07", "5,230", "17:32"])
        XCTAssertEqual(WalkShareCard.columns(mi).map(\.label), ["TIME", "STEPS", "PACE /MI"])
        let km = SharedWalkStats(distanceTenths: 39, minutes: 42, steps: 5230, paceSecPerUnit: 654, coarse: false, unit: .kilometers, seconds: 2527)
        XCTAssertEqual(WalkShareCard.columns(km).last?.label, "PACE /KM")
        let noPace = SharedWalkStats(distanceTenths: 24, minutes: 42, steps: 5230, paceSecPerUnit: nil, coarse: false, unit: .miles, seconds: 2527)
        XCTAssertEqual(WalkShareCard.columns(noPace).map(\.label), ["TIME", "STEPS"])
        let coarse = SharedWalkStats(distanceTenths: 20, minutes: 40, steps: 5000, paceSecPerUnit: nil, coarse: true, unit: .miles)
        XCTAssertEqual(WalkShareCard.columns(coarse).map(\.value), ["40 min+", "5,000+"])
        XCTAssertEqual(coarse.seconds, 2400)
    }

    func testPrayerLine() {
        XCTAssertEqual(WalkCardFormat.prayerLine(placesPrayed: 1, prayerMinutes: 30), "Prayed for 1 place")
        XCTAssertEqual(WalkCardFormat.prayerLine(placesPrayed: 3, prayerMinutes: 30), "Prayed for 3 places")
        XCTAssertEqual(WalkCardFormat.prayerLine(placesPrayed: 0, prayerMinutes: 1), "1 minute in prayer")
        XCTAssertEqual(WalkCardFormat.prayerLine(placesPrayed: 0, prayerMinutes: 22), "22 minutes in prayer")
        XCTAssertNil(WalkCardFormat.prayerLine(placesPrayed: 0, prayerMinutes: 0))
    }

    func testVerseRotates() {
        XCTAssertEqual(WalkCardFormat.verse(dayOfYear: 0).ref, "James 5:16")
        XCTAssertEqual(WalkCardFormat.verse(dayOfYear: 1).ref, "Psalm 119:105")
        XCTAssertEqual(WalkCardFormat.verse(dayOfYear: 5).ref, "Isaiah 40:31")
        XCTAssertEqual(WalkCardFormat.verse(dayOfYear: -1).ref, "Isaiah 40:31")
    }

    // MARK: Faith in Fitness on the card

    func testFaithExtrasOnlyForAPrayerWalkWithFaithOn() {
        XCTAssertTrue(WalkShareWords.isPrayerWalk(.full, prayed: true))
        XCTAssertFalse(WalkShareWords.isPrayerWalk(.light, prayed: true))
        XCTAssertFalse(WalkShareWords.isPrayerWalk(.off, prayed: true))
        XCTAssertFalse(WalkShareWords.isPrayerWalk(.full, prayed: false))
        let on = WalkSharePicture.faithExtras(prayerWalk: true, faith: true, prayerMinutes: 22, dayOfYear: 0)
        XCTAssertEqual(on.line, "22 minutes in prayer")
        XCTAssertEqual(on.verse, WalkVerse(text: "The prayer of a righteous person is powerful and effective.", ref: "James 5:16"))
        let off = WalkSharePicture.faithExtras(prayerWalk: true, faith: false, prayerMinutes: 22, dayOfYear: 0)
        XCTAssertNil(off.line); XCTAssertNil(off.verse)
        let plain = WalkSharePicture.faithExtras(prayerWalk: false, faith: true, prayerMinutes: 22, dayOfYear: 0)
        XCTAssertNil(plain.line); XCTAssertNil(plain.verse)
    }

    func testPrayerWalkCardFollowsFaithInFitness() {
        let start = Date(timeIntervalSince1970: 1_765_000_000)
        let full = WalkSharePicture.noRoute(sec: 1500, steps: 3000, km: 2.0, unit: .miles, showPace: true, level: .full, prayed: true, start: start)
        XCTAssertEqual(full.kicker, "Prayer walk")
        XCTAssertEqual(full.prayerLine, "25 minutes in prayer")
        XCTAssertNotNil(full.verse)
        XCTAssertTrue(full.faith)
        XCTAssertEqual(full.stats.distanceText, "1.2")
        XCTAssertEqual(full.stats.unit, .miles)
        XCTAssertNotNil(full.stats.paceText)

        let off = WalkSharePicture.noRoute(sec: 1500, steps: 3000, km: 2.0, unit: .kilometers, showPace: false, level: .off, prayed: true, start: start)
        XCTAssertEqual(off.kicker, "Walk done")
        XCTAssertNil(off.prayerLine)
        XCTAssertNil(off.verse)
        XCTAssertFalse(off.faith, "no emblem with a cross on the card when Off")
        XCTAssertEqual(off.line, FitnessWords.shareLine(.off))
        XCTAssertNil(off.stats.paceText)
        XCTAssertEqual(off.stats.distanceText, "2.0")
        XCTAssertFalse(off.message.lowercased().contains("pray"), off.message)
        for text in [off.kicker, off.line, off.message] {
            for w in ["pray", "god", "verse", "faith", "bible", "jesus"] { XCTAssertFalse(text.lowercased().contains(w), text) }
        }
        XCTAssertFalse(off.showsRoute)
    }

    // MARK: Spanish

    func testEveryCardLineHasSpanish() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_walkcard.json"))
        let table = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        I18n.shared.setChoice(.es)
        for (en, es) in table where !en.contains("{") { XCTAssertEqual(I18n.shared.tr(en), es, en) }
        XCTAssertEqual(tr("Share card"), "Compartir tarjeta")
        XCTAssertEqual(tr("22 minutes in prayer"), "22 minutos en oración")
        XCTAssertEqual(WalkShareCard.word("TIME"), "TIEMPO", "a length of time, not a clock time")
        XCTAssertEqual(WalkShareCard.word("STEPS"), "PASOS")
        XCTAssertEqual(WalkShareCard.word("PACE /MI"), "RITMO /MI")
        XCTAssertEqual(tr("Start and end hidden for privacy"), "Inicio y final ocultos por privacidad")
        XCTAssertEqual(tr("Walk done"), "Caminata hecha")
        XCTAssertEqual(tr("Prayer walk"), "Caminata de oración")
        XCTAssertEqual(tr("Your route on a quiet map with no street names"), "Tu ruta en un mapa tranquilo, sin nombres de calles")
        for v in WalkCardFormat.verses { XCTAssertNotEqual(tr(v.text), v.text); XCTAssertNotEqual(tr(v.ref), v.ref) }
    }

    // MARK: The label-free map

    func testStyleHasNoWordsAndCreditsTheMap() {
        for l in LabelFreeStyle.layers {
            XCTAssertFalse(LabelFreeStyle.labelSourceLayers.contains(l.sourceLayer), l.id)
            XCTAssertTrue([MapLayerStyle.Kind.background, .fill, .line].contains(l.kind))
        }
        XCTAssertTrue(LabelFreeStyle.sourceLayers.isDisjoint(with: LabelFreeStyle.labelSourceLayers))
        for name in ["transportation_name", "place", "water_name", "poi", "housenumber"] {
            XCTAssertTrue(LabelFreeStyle.labelSourceLayers.contains(name), name)
        }
        XCTAssertTrue(LabelFreeMap.attribution.contains("OpenStreetMap"))
        XCTAssertTrue(LabelFreeMap.attribution.contains("OpenMapTiles"))
        XCTAssertTrue(LabelFreeMap.attribution.contains("OpenFreeMap"))
    }

    func testGeometryDecoding() {
        // The MVT spec's examples: a point, a line and a polygon (ClosePath repeats the first point).
        XCTAssertEqual(MvtDecoder.geometry([9, 50, 34]), [[25, 17]])
        XCTAssertEqual(MvtDecoder.geometry([9, 4, 4, 18, 0, 16, 16, 0]), [[2, 2, 2, 10, 10, 10]])
        XCTAssertEqual(MvtDecoder.geometry([9, 6, 12, 18, 10, 12, 24, 44, 15]), [[3, 6, 8, 12, 20, 34, 3, 6]])
        // Two lines in one feature.
        XCTAssertEqual(MvtDecoder.geometry([9, 4, 4, 18, 0, 16, 16, 0, 9, 17, 17, 10, 4, 8]).count, 2)
        // Truncated input keeps what was read and never crashes.
        XCTAssertEqual(MvtDecoder.geometry([9, 4, 4, 18, 0, 16]), [[2, 2, 2, 10]])
        XCTAssertEqual(MvtDecoder.zigzag(3), -2)
        XCTAssertEqual(MvtDecoder.zigzag(4), 2)
    }

    func testDecoderNeverReadsLabelLayers() {
        let tile = Self.tile([
            Self.layer("transportation", keys: ["class", "name"], values: ["minor", "Elm Street"],
                       features: [(type: 2, tags: [0, 0, 1, 1], geom: [9, 4, 4, 18, 0, 16, 16, 0])]),
            Self.layer("transportation_name", keys: ["name"], values: ["Elm Street"],
                       features: [(type: 2, tags: [0, 0], geom: [9, 4, 4, 18, 0, 16, 16, 0])]),
            Self.layer("place", keys: ["name", "class"], values: ["Springfield", "town"],
                       features: [(type: 1, tags: [0, 0, 1, 1], geom: [9, 50, 34])]),
            Self.layer("water", keys: [], values: [],
                       features: [(type: 3, tags: [], geom: [9, 6, 12, 18, 10, 12, 24, 44, 15])]),
        ])
        let layers = MvtDecoder.decode(tile)
        XCTAssertEqual(layers.map(\.name), ["transportation", "water"])
        let road = layers[0].features[0]
        XCTAssertEqual(road.tags, ["class": "minor"], "names are never kept, even on a road")
        XCTAssertEqual(road.parts, [[2, 2, 2, 10, 10, 10]])
        XCTAssertEqual(layers[1].features[0].type, MvtFeature.polygon)
        // Asked for by name, label layers are still skipped.
        let asked = MvtDecoder.decode(tile, wanted: ["transportation_name", "place", "water"])
        XCTAssertEqual(asked.map(\.name), ["water"])
        // And the style never matches a label layer's feature.
        for l in LabelFreeStyle.layers {
            XCTAssertFalse(LabelFreeStyle.matches(l, sourceLayer: "transportation_name", road, zoom: 15), l.id)
        }
        XCTAssertTrue(LabelFreeStyle.matches(LabelFreeStyle.layers.first { $0.id == "road_minor" }!, sourceLayer: "transportation", road, zoom: 15))
        XCTAssertFalse(LabelFreeStyle.matches(LabelFreeStyle.layers.first { $0.id == "road_minor" }!, sourceLayer: "transportation", road, zoom: 12),
                       "minor roads only when close in")
        let tunnel = MvtFeature(type: 2, tags: ["class": "minor", "brunnel": "tunnel"], parts: road.parts)
        XCTAssertFalse(LabelFreeStyle.matches(LabelFreeStyle.layers.first { $0.id == "road_minor" }!, sourceLayer: "transportation", tunnel, zoom: 15))
    }

    func testBadTilesDecodeToWhatWasRead() {
        XCTAssertTrue(MvtDecoder.decode(Data()).isEmpty)
        XCTAssertTrue(MvtDecoder.decode(Data([0xFF, 0xFF, 0xFF])).isEmpty)
        var t = Self.tile([Self.layer("water", keys: [], values: [], features: [(type: 3, tags: [], geom: [9, 6, 12, 18, 10, 12, 24, 44, 15])])])
        t.append(contentsOf: [0x1A, 0x7F])   // a layer that claims more bytes than there are
        XCTAssertEqual(MvtDecoder.decode(t).map(\.name), ["water"])
    }

    func testTileTemplateOnlyFromOpenFreeMap() {
        let ok = Data(#"{"tiles":["https://tiles.openfreemap.org/planet/20261122_124456_pt/{z}/{x}/{y}.pbf"]}"#.utf8)
        let tpl = LabelFreeMap.tileTemplate(ok)
        XCTAssertEqual(tpl.map { LabelFreeMap.tileURL($0, TileId(z: 14, x: 4824, y: 6202)) },
                       "https://tiles.openfreemap.org/planet/20261122_124456_pt/14/4824/6202.pbf")
        XCTAssertNil(LabelFreeMap.tileTemplate(Data(#"{"tiles":["https://evil.example/{z}/{x}/{y}.pbf"]}"#.utf8)))
        XCTAssertNil(LabelFreeMap.tileTemplate(Data(#"{"tiles":["http://tiles.openfreemap.org/{z}/{x}/{y}.pbf"]}"#.utf8)))
        XCTAssertNil(LabelFreeMap.tileTemplate(Data("<html>".utf8)))
    }

    func testPlanFetchesFewCoarseTilesAndKeepsTheRouteInside() {
        // A walk of about 2 km.
        let b = RouteBounds(minLat: 40.700, maxLat: 40.712, minLon: -74.012, maxLon: -73.998)
        let w = Double(WalkShareCard.box.width), h = Double(WalkShareCard.box.height)
        let plan = LabelFreeMap.plan(b, w: w, h: h, padPx: 110)
        XCTAssertLessThanOrEqual(plan.tileZoom, LabelFreeMap.maxTileZoom)
        let tiles = plan.view.tiles(plan.tileZoom)
        XCTAssertFalse(tiles.isEmpty)
        XCTAssertLessThanOrEqual(tiles.count, LabelFreeMap.maxTiles)
        for (lat, lon) in [(b.minLat, b.minLon), (b.maxLat, b.maxLon)] {
            let x = plan.view.x(lon), y = plan.view.y(lat)
            XCTAssertTrue((100...(w - 100)).contains(x) && (100...(h - 100)).contains(y), "\(x), \(y)")
        }
        // A very long route still asks for at most 16 tiles (a coarser zoom).
        let far = RouteBounds(minLat: 40.0, maxLat: 41.0, minLon: -75.0, maxLon: -73.0)
        let p2 = LabelFreeMap.plan(far, w: w, h: h, padPx: 110)
        XCTAssertLessThanOrEqual(p2.view.tiles(p2.tileZoom).count, LabelFreeMap.maxTiles)
        XCTAssertNil(RouteBounds([(lat: 1, lon: 1)]))
    }

    // MARK: A tiny protobuf writer for test tiles

    private static func varint(_ v: UInt64) -> [UInt8] {
        var v = v, out: [UInt8] = []
        repeat { var b = UInt8(v & 0x7F); v >>= 7; if v != 0 { b |= 0x80 }; out.append(b) } while v != 0
        return out
    }
    private static func lenField(_ field: Int, _ bytes: [UInt8]) -> [UInt8] { varint(UInt64(field << 3 | 2)) + varint(UInt64(bytes.count)) + bytes }
    private static func packed(_ field: Int, _ vals: [Int]) -> [UInt8] { lenField(field, vals.flatMap { varint(UInt64($0)) }) }

    static func layer(_ name: String, keys: [String], values: [String], features: [(type: Int, tags: [Int], geom: [Int])]) -> [UInt8] {
        var b = lenField(1, Array(name.utf8))
        for f in features {
            var fb: [UInt8] = []
            if !f.tags.isEmpty { fb += packed(2, f.tags) }
            fb += varint(UInt64(3 << 3 | 0)) + varint(UInt64(f.type))
            fb += packed(4, f.geom)
            b += lenField(2, fb)
        }
        for k in keys { b += lenField(3, Array(k.utf8)) }
        for v in values { b += lenField(4, lenField(1, Array(v.utf8))) }
        b += varint(UInt64(5 << 3 | 0)) + varint(4096)
        b += varint(UInt64(15 << 3 | 0)) + varint(2)
        return b
    }

    static func tile(_ layers: [[UInt8]]) -> Data { Data(layers.flatMap { lenField(3, $0) }) }
}
