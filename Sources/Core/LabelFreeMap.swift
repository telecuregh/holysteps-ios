import Foundation

// ═════════════════════════════════════════════════════════════════════════════
// A map with no words on it, for walk share cards (Android's data/LabelFreeMap.kt, the same rules and numbers).
//
// Why not Apple Maps: MapKit can hide points of interest (pointOfInterestFilter) and mute the colors
// (MKStandardMapConfiguration emphasisStyle .muted), but it has no way to remove street names; only satellite imagery
// comes without labels. So the ground (water, parks, streets) is drawn on the phone from OpenFreeMap's vector tiles
// (OpenMapTiles schema). The style below only has fill and line layers, and the decoder never even reads the label
// layers of a tile (street names, places, house numbers, points of interest), so no name can reach the picture.
//
// OpenFreeMap (https://openfreemap.org, Terms of Service of Nov 24 2026): free, commercial use allowed, no API key, no
// limit on map views. Attribution is required ("OpenFreeMap © OpenMapTiles Data from OpenStreetMap"); the map data is
// © OpenStreetMap contributors (ODbL), so every picture with the map carries [attribution] in small type on the map.
// Only the tiles around the visible (already trimmed) part of the route are asked for, at zoom 14 or coarser (each
// tile is a few kilometers wide), with no cookies, no account and nothing about the person. The picture itself is
// drawn on the phone and never uploaded.
// ═════════════════════════════════════════════════════════════════════════════

struct TileId: Hashable {
    let z: Int, x: Int, y: Int
}

/// The box around the points a picture shows.
struct RouteBounds: Equatable {
    let minLat: Double, maxLat: Double, minLon: Double, maxLon: Double
    var centerLat: Double { (minLat + maxLat) / 2 }
    var centerLon: Double { (minLon + maxLon) / 2 }

    init(minLat: Double, maxLat: Double, minLon: Double, maxLon: Double) {
        self.minLat = minLat; self.maxLat = maxLat; self.minLon = minLon; self.maxLon = maxLon
    }

    /// The box of [points] (lat, lon), or nil with fewer than two.
    init?(_ points: [(lat: Double, lon: Double)]) {
        guard points.count >= 2 else { return nil }
        self.init(minLat: points.map(\.lat).min()!, maxLat: points.map(\.lat).max()!,
                  minLon: points.map(\.lon).min()!, maxLon: points.map(\.lon).max()!)
    }
}

enum LabelFreeMap {
    /// TileJSON for the current planet build; its "tiles" entry gives the versioned tile URL.
    static let tileJSONURL = "https://tiles.openfreemap.org/planet"
    static let host = "tiles.openfreemap.org"
    /// Printed on every picture that shows the map.
    static let attribution = "© OpenFreeMap  © OpenMapTiles  © OpenStreetMap contributors"
    /// OpenMapTiles vector tiles stop at zoom 14; closer views scale those up (vector, so still sharp).
    static let maxTileZoom = 14
    static let maxViewZoom = 17.0
    static let minViewZoom = 3.0
    /// At most this many tiles for one picture, fetched at most [parallel] at a time.
    static let maxTiles = 16
    static let parallel = 4

    /// The "tiles" URL template from a TileJSON document, or nil (only OpenFreeMap's own https host is accepted).
    static func tileTemplate(_ tileJSON: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: tileJSON) as? [String: Any],
              let t = (obj["tiles"] as? [Any])?.first as? String,
              t.hasPrefix("https://\(host)/"), t.contains("{z}"), t.contains("{x}"), t.contains("{y}") else { return nil }
        return t
    }

    static func tileURL(_ template: String, _ t: TileId) -> String {
        template.replacingOccurrences(of: "{z}", with: "\(t.z)").replacingOccurrences(of: "{x}", with: "\(t.x)")
            .replacingOccurrences(of: "{y}", with: "\(t.y)")
    }

    // MARK: Zoom and tiles

    static func wx(_ lon: Double, _ z: Double) -> Double { (lon + 180) / 360 * 256 * pow(2, z) }
    static func wy(_ lat: Double, _ z: Double) -> Double {
        let s = sin(min(max(lat, -85.0511), 85.0511) * .pi / 180)
        return (0.5 - log((1 + s) / (1 - s)) / (4 * .pi)) * 256 * pow(2, z)
    }

    /// The (fractional) zoom at which the box plus [padPx] on each side just fits [w] × [h] pixels.
    static func fitZoom(_ b: RouteBounds, w: Double, h: Double, padPx: Double) -> Double {
        let spanX = max(wx(b.maxLon, 0) - wx(b.minLon, 0), 1e-9)
        let spanY = max(wy(b.minLat, 0) - wy(b.maxLat, 0), 1e-9)
        let z = min(log2(max(1, w - 2 * padPx) / spanX), log2(max(1, h - 2 * padPx) / spanY))
        return min(max(z, minViewZoom), maxViewZoom)
    }

    /// Which tile zoom to fetch for a view at [viewZoom]: one level coarser, so each tile is 2–4× its size on screen
    /// and few are needed.
    static func tileZoom(_ viewZoom: Double) -> Int { min(max(Int(floor(viewZoom)) - 1, 0), maxTileZoom) }

    /// A view: [w] × [h] pixels centered on ([lat], [lon]) at [zoom]. Maps a point to pixels from the top-left.
    struct View: Equatable {
        let lat: Double, lon: Double, zoom: Double, w: Double, h: Double
        private var ox: Double { LabelFreeMap.wx(lon, zoom) - w / 2 }
        private var oy: Double { LabelFreeMap.wy(lat, zoom) - h / 2 }
        func x(_ lon: Double) -> Double { LabelFreeMap.wx(lon, zoom) - ox }
        func y(_ lat: Double) -> Double { LabelFreeMap.wy(lat, zoom) - oy }
        /// Where tile [t]'s top-left corner lands, and how wide it is on screen.
        func tileLeft(_ t: TileId) -> Double { Double(t.x) * tileSize(t.z) - ox }
        func tileTop(_ t: TileId) -> Double { Double(t.y) * tileSize(t.z) - oy }
        func tileSize(_ z: Int) -> Double { 256 * pow(2, zoom - Double(z)) }

        /// The tiles at [z] that cover the view, middle first.
        func tiles(_ z: Int) -> [TileId] {
            let s = tileSize(z), n = 1 << z
            let x0 = Int(floor(ox / s)), x1 = Int(floor((ox + w) / s))
            let y0 = Int(floor(oy / s)), y1 = Int(floor((oy + h) / s))
            var out: [TileId] = []
            for ty in y0...max(y0, y1) { for tx in x0...max(x0, x1) where (0..<n).contains(ty) && (0..<n).contains(tx) { out.append(TileId(z: z, x: tx, y: ty)) } }
            let cx = (ox + w / 2) / s, cy = (oy + h / 2) / s
            return out.sorted { a, b in
                pow(Double(a.x) + 0.5 - cx, 2) + pow(Double(a.y) + 0.5 - cy, 2) < pow(Double(b.x) + 0.5 - cx, 2) + pow(Double(b.y) + 0.5 - cy, 2)
            }
        }
    }

    /// The view for a route's box in [w] × [h] pixels, and the tile zoom (coarser while there would be too many tiles).
    static func plan(_ b: RouteBounds, w: Double, h: Double, padPx: Double) -> (view: View, tileZoom: Int) {
        let view = View(lat: b.centerLat, lon: b.centerLon, zoom: fitZoom(b, w: w, h: h, padPx: padPx), w: w, h: h)
        var z = tileZoom(view.zoom)
        while z > 0 && view.tiles(z).count > maxTiles { z -= 1 }
        return (view, z)
    }
}

// MARK: - The style: only shapes, never words

/// A layer of the label-free style. There is no symbol (text or icon) kind at all.
struct MapLayerStyle: Equatable {
    enum Kind: Equatable { case background, fill, line }
    let id: String
    let kind: Kind
    /// OpenMapTiles source layer ("water", "transportation", ...).
    let sourceLayer: String
    /// Only features whose "class" is one of these (nil: all).
    var classes: Set<String>? = nil
    /// 0xRRGGBB.
    let color: UInt32
    /// Line width in pixels at view zoom 15 (scaled with the zoom).
    var width: Double = 0
    /// Below this view zoom the layer is left out.
    var minZoom: Double = 0
}

enum LabelFreeStyle {
    /// Source layers that hold words (names, numbers, icons). Never decoded, never drawn.
    static let labelSourceLayers: Set<String> = [
        "transportation_name", "place", "water_name", "poi", "housenumber", "aerodrome_label", "mountain_peak", "aeroway_label",
    ]

    // HolySteps night palette: deep navy land, a darker blue for water, a quiet green-navy for parks, and streets a few
    // steps lighter than the land so the gold route is the brightest thing on the map.
    static let land: UInt32 = 0x0F1A33
    static let water: UInt32 = 0x0A2547
    static let park: UInt32 = 0x12283A
    static let building: UInt32 = 0x14213F
    static let minor: UInt32 = 0x1E2C4F
    static let mid: UInt32 = 0x283A63
    static let major: UInt32 = 0x334A7A
    static let path: UInt32 = 0x22335A

    private static let majorRoads: Set<String> = ["motorway", "trunk", "primary"]
    private static let midRoads: Set<String> = ["secondary", "tertiary"]
    private static let minorRoads: Set<String> = ["minor", "service", "busway", "raceway"]
    private static let paths: Set<String> = ["path", "track", "pedestrian", "bridleway", "cycleway", "footway", "steps"]

    static let layers: [MapLayerStyle] = [
        MapLayerStyle(id: "background", kind: .background, sourceLayer: "", color: land),
        MapLayerStyle(id: "park", kind: .fill, sourceLayer: "park", color: park),
        MapLayerStyle(id: "landcover_green", kind: .fill, sourceLayer: "landcover", classes: ["wood", "grass", "farmland", "wetland"], color: park),
        MapLayerStyle(id: "landuse_green", kind: .fill, sourceLayer: "landuse", classes: ["cemetery", "pitch", "playground", "stadium", "garden"], color: park),
        MapLayerStyle(id: "water", kind: .fill, sourceLayer: "water", color: water),
        MapLayerStyle(id: "waterway", kind: .line, sourceLayer: "waterway", color: water, width: 3),
        MapLayerStyle(id: "building", kind: .fill, sourceLayer: "building", color: building, minZoom: 15),
        MapLayerStyle(id: "road_path", kind: .line, sourceLayer: "transportation", classes: paths, color: path, width: 1.6, minZoom: 14),
        MapLayerStyle(id: "road_minor", kind: .line, sourceLayer: "transportation", classes: minorRoads, color: minor, width: 4, minZoom: 12.5),
        MapLayerStyle(id: "road_mid", kind: .line, sourceLayer: "transportation", classes: midRoads, color: mid, width: 6),
        MapLayerStyle(id: "road_major", kind: .line, sourceLayer: "transportation", classes: majorRoads, color: major, width: 8.5),
    ]

    /// The source layers the style draws (what the decoder reads from a tile).
    static let sourceLayers: Set<String> = Set(layers.map(\.sourceLayer).filter { !$0.isEmpty })

    /// True when [feature] in [sourceLayer] is drawn by [layer] at [zoom]. Label layers never are, whatever the style says.
    static func matches(_ layer: MapLayerStyle, sourceLayer: String, _ feature: MvtFeature, zoom: Double) -> Bool {
        if labelSourceLayers.contains(sourceLayer) { return false }
        if layer.kind == .background || layer.sourceLayer != sourceLayer || zoom < layer.minZoom { return false }
        if layer.kind == .fill && feature.type != MvtFeature.polygon { return false }
        if layer.kind == .line && feature.type != MvtFeature.line { return false }
        if feature.tags["brunnel"] == "tunnel" { return false }
        guard let cls = layer.classes else { return true }
        return feature.tags["class"].map { cls.contains($0) } ?? false
    }

    /// Line width in pixels at [zoom] (the style's widths are for zoom 15).
    static func width(_ layer: MapLayerStyle, zoom: Double) -> Double { layer.width * min(max(pow(2, zoom - 15), 0.45), 2.2) }
}

// MARK: - Mapbox Vector Tile decoding (protobuf, spec 2.1)

/// One feature: its "class"-style tags (string values only) and its geometry as parts of tile coordinates
/// ([x0, y0, x1, y1, ...]).
struct MvtFeature {
    static let point = 1, line = 2, polygon = 3
    let type: Int
    let tags: [String: String]
    let parts: [[Int]]
}

struct MvtLayer {
    let name: String
    let extent: Int
    let features: [MvtFeature]
}

enum MvtDecoder {
    /// Tags kept on a feature (all the style looks at).
    private static let keptKeys: Set<String> = ["class", "brunnel", "subclass"]

    private struct Bad: Error {}

    /// Decodes the layers named in [wanted] (label layers are skipped even if asked for). Bad input gives what was read
    /// so far.
    static func decode(_ data: Data, wanted: Set<String> = LabelFreeStyle.sourceLayers) -> [MvtLayer] {
        var bytes = [UInt8](data)
        if bytes.count > 2, bytes[0] == 0x1F, bytes[1] == 0x8B { bytes = (try? [UInt8](data.gunzipped())) ?? [] }
        var out: [MvtLayer] = []
        var r = Pb(d: bytes, pos: 0, end: bytes.count)
        do {
            while r.more {
                let (field, wire) = try r.key()
                if field == 3 && wire == 2 {
                    let (s, e) = try r.lenRange()
                    if let l = try? layer(bytes, s, e, wanted) { out.append(l) }
                } else { try r.skip(wire) }
            }
        } catch {}
        return out
    }

    private static func layer(_ d: [UInt8], _ start: Int, _ end: Int, _ wanted: Set<String>) throws -> MvtLayer? {
        var name = ""
        var extent = 4096
        var keys: [String] = []
        var values: [String?] = []
        var featureRanges: [(Int, Int)] = []
        var r = Pb(d: d, pos: start, end: end)
        while r.more {
            let (f, w) = try r.key()
            switch (f, w) {
            case (1, 2):
                name = try r.string()
                if LabelFreeStyle.labelSourceLayers.contains(name) || !wanted.contains(name) { return nil }
            case (2, 2): featureRanges.append(try r.lenRange())
            case (3, 2): keys.append(try r.string())
            case (4, 2): let (s, e) = try r.lenRange(); values.append(try value(d, s, e))
            case (5, 0): extent = Int(try r.varint())
            default: try r.skip(w)
            }
        }
        guard !name.isEmpty else { return nil }
        let feats = featureRanges.compactMap { try? feature(d, $0.0, $0.1, keys, values) }
        return MvtLayer(name: name, extent: max(1, extent), features: feats)
    }

    private static func value(_ d: [UInt8], _ s: Int, _ e: Int) throws -> String? {
        var r = Pb(d: d, pos: s, end: e)
        var v: String?
        while r.more {
            let (f, w) = try r.key()
            if f == 1 && w == 2 { v = try r.string() } else { try r.skip(w) }
        }
        return v
    }

    private static func feature(_ d: [UInt8], _ s: Int, _ e: Int, _ keys: [String], _ values: [String?]) throws -> MvtFeature? {
        var r = Pb(d: d, pos: s, end: e)
        var type = 0
        var tags: [Int] = []
        var geom: [Int] = []
        while r.more {
            let (f, w) = try r.key()
            switch (f, w) {
            case (2, 2): tags = try r.packed()
            case (3, 0): type = Int(try r.varint())
            case (4, 2): geom = try r.packed()
            default: try r.skip(w)
            }
        }
        guard (1...3).contains(type) else { return nil }
        var map: [String: String] = [:]
        var i = 0
        while i + 1 < tags.count {
            let ki = tags[i], vi = tags[i + 1]
            if ki < keys.count, vi < values.count, let v = values[vi], keptKeys.contains(keys[ki]) { map[keys[ki]] = v }
            i += 2
        }
        return MvtFeature(type: type, tags: map, parts: geometry(geom))
    }

    /// Decodes the command stream into parts (each MoveTo starts one). ClosePath repeats the first point.
    static func geometry(_ g: [Int]) -> [[Int]] {
        var parts: [[Int]] = []
        var cur: [Int] = []
        var x = 0, y = 0, i = 0
        loop: while i < g.count {
            let cmd = g[i] & 7, count = g[i] >> 3
            i += 1
            switch cmd {
            case 1, 2:
                for _ in 0..<count {
                    if i + 1 >= g.count { break loop }    // truncated: keep what was read
                    x += zigzag(g[i]); y += zigzag(g[i + 1]); i += 2
                    if cmd == 1 { if cur.count >= 2 { parts.append(cur) }; cur = [] }
                    cur.append(x); cur.append(y)
                }
            case 7:
                if cur.count >= 2 { cur.append(cur[0]); cur.append(cur[1]) }
            default:
                break loop
            }
        }
        if cur.count >= 2 { parts.append(cur) }
        return parts
    }

    static func zigzag(_ n: Int) -> Int { Int(Int32(truncatingIfNeeded: (n >> 1) ^ -(n & 1))) }

    /// A minimal protobuf reader over [d] from [pos] to [end].
    private struct Pb {
        let d: [UInt8]
        var pos: Int
        let end: Int
        var more: Bool { pos < end }

        mutating func varint() throws -> UInt64 {
            var shift: UInt64 = 0, result: UInt64 = 0
            while true {
                guard pos < end else { throw Bad() }
                let b = d[pos]; pos += 1
                result |= UInt64(b & 0x7F) << shift
                if b & 0x80 == 0 { return result }
                shift += 7
                guard shift < 64 else { throw Bad() }
            }
        }
        mutating func key() throws -> (Int, Int) { let k = try varint(); return (Int(k >> 3), Int(k & 7)) }
        mutating func lenRange() throws -> (Int, Int) {
            let len = try varint()
            guard len <= UInt64(end - pos) else { throw Bad() }
            let s = pos; pos += Int(len); return (s, pos)
        }
        mutating func string() throws -> String {
            let (s, e) = try lenRange()
            return String(decoding: d[s..<e], as: UTF8.self)
        }
        mutating func packed() throws -> [Int] {
            let (s, e) = try lenRange()
            var sub = Pb(d: d, pos: s, end: e)
            var out: [Int] = []
            while sub.more { out.append(Int(truncatingIfNeeded: try sub.varint())) }
            return out
        }
        mutating func skip(_ wire: Int) throws {
            switch wire {
            case 0: _ = try varint()
            case 1: pos += 8
            case 2: _ = try lenRange()
            case 5: pos += 4
            default: throw Bad()
            }
            guard pos <= end else { throw Bad() }
        }
    }
}
