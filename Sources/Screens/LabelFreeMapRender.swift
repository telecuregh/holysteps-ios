import UIKit

/// Fetches OpenFreeMap's vector tiles around the visible (trimmed) route and draws them with the label-free style
/// (LabelFreeMap.swift). Nothing about the person is sent: no cookies, no account, no route, only which few
/// kilometer-wide tiles are needed. The picture is drawn here on the phone. Nil when the tiles can't all be had in
/// time: the card then shows the route on a plain panel.
enum LabelFreeMapRender {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieAcceptPolicy = .never
        c.httpShouldSetCookies = false
        c.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 0)
        c.timeoutIntervalForRequest = 6
        c.timeoutIntervalForResource = 10
        c.httpMaximumConnectionsPerHost = LabelFreeMap.parallel
        c.httpAdditionalHeaders = ["User-Agent": "HolySteps-iOS walk card"]
        return URLSession(configuration: c)
    }()

    private actor TemplateBox {
        var value: String?
        func set(_ v: String) { value = v }
    }
    private static let template = TemplateBox()

    /// The map for [pieces] at [size] pixels, and where each point falls on it.
    static func shot(_ pieces: [[RoutePoint]], size: CGSize, pad: Double = 70) async -> (image: UIImage, points: [[CGPoint]])? {
        guard let bounds = RouteBounds(pieces.flatMap { $0 }.map { (lat: $0.lat, lon: $0.lon) }) else { return nil }
        let plan = LabelFreeMap.plan(bounds, w: size.width, h: size.height, padPx: pad)
        let tiles = Array(plan.view.tiles(plan.tileZoom).prefix(LabelFreeMap.maxTiles))
        guard !tiles.isEmpty, let tpl = await tileTemplate() else { return nil }
        var got: [TileId: [MvtLayer]] = [:]
        // At most [parallel] downloads at a time (OpenFreeMap's own limit for apps).
        for chunk in stride(from: 0, to: tiles.count, by: LabelFreeMap.parallel).map({ Array(tiles[$0..<min($0 + LabelFreeMap.parallel, tiles.count)]) }) {
            await withTaskGroup(of: (TileId, [MvtLayer]?).self) { group in
                for t in chunk { group.addTask { (t, await fetch(t, tpl)) } }
                for await (t, layers) in group { if let layers { got[t] = layers } }
            }
        }
        // Every tile or none: a map with holes is worse than the plain panel.
        guard got.count == tiles.count else { return nil }
        let image = draw(plan.view, tiles: tiles.compactMap { t in got[t].map { (t, $0) } }, size: size)
        let points = pieces.map { $0.map { CGPoint(x: plan.view.x($0.lon), y: plan.view.y($0.lat)) } }
        return (image, points)
    }

    private static func tileTemplate() async -> String? {
        if let t = await template.value { return t }
        guard let url = URL(string: LabelFreeMap.tileJSONURL),
              let got = try? await session.data(from: url),
              (got.1 as? HTTPURLResponse)?.statusCode == 200,
              let t = LabelFreeMap.tileTemplate(got.0) else { return nil }
        await template.set(t)
        return t
    }

    private static func fetch(_ t: TileId, _ tpl: String) async -> [MvtLayer]? {
        guard let url = URL(string: LabelFreeMap.tileURL(tpl, t)),
              let got = try? await session.data(from: url),
              (got.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return MvtDecoder.decode(got.0)    // an empty tile (open sea, say) is a fine answer
    }

    private static func color(_ rgb: UInt32) -> CGColor {
        UIColor(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: 1).cgColor
    }

    /// Draws the style's layers in order over every tile. Only fills and lines: there is no text to draw.
    static func draw(_ view: LabelFreeMap.View, tiles: [(TileId, [MvtLayer])], size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { rc in
            let ctx = rc.cgContext
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            for layer in LabelFreeStyle.layers {
                if layer.kind == .background {
                    ctx.setFillColor(color(layer.color)); ctx.fill(CGRect(origin: .zero, size: size)); continue
                }
                let path = CGMutablePath()
                for (t, layers) in tiles {
                    guard let src = layers.first(where: { $0.name == layer.sourceLayer }) else { continue }
                    let left = view.tileLeft(t), top = view.tileTop(t), k = view.tileSize(t.z) / Double(src.extent)
                    for f in src.features where LabelFreeStyle.matches(layer, sourceLayer: src.name, f, zoom: view.zoom) {
                        for part in f.parts where part.count >= 4 {
                            path.move(to: CGPoint(x: left + Double(part[0]) * k, y: top + Double(part[1]) * k))
                            var i = 2
                            while i + 1 < part.count {
                                path.addLine(to: CGPoint(x: left + Double(part[i]) * k, y: top + Double(part[i + 1]) * k)); i += 2
                            }
                            if layer.kind == .fill { path.closeSubpath() }
                        }
                    }
                }
                if path.isEmpty { continue }
                ctx.addPath(path)
                if layer.kind == .fill {
                    ctx.setFillColor(color(layer.color)); ctx.fillPath(using: .winding)
                } else {
                    ctx.setStrokeColor(color(layer.color)); ctx.setLineWidth(LabelFreeStyle.width(layer, zoom: view.zoom)); ctx.strokePath()
                }
            }
        }
    }
}
