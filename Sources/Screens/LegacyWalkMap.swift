import SwiftUI
import MapKit

@available(iOS 17, *)
struct ModernWalkCamera<Content: View>: View {
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    let content: (Binding<MapCameraPosition>) -> Content
    var body: some View { content($camera) }
}

struct LegacyWalkMap: UIViewRepresentable {
    let paths: [([CLLocationCoordinate2D], Bool)]
    let zones: [PrivateZone]
    let pins: [(CLLocationCoordinate2D, String)]
    let follow: Bool
    let focus: CLLocationCoordinate2D?
    let onHold: ((CLLocationCoordinate2D) -> Void)?

    final class Coordinator: NSObject, MKMapViewDelegate {
        var hold: ((CLLocationCoordinate2D) -> Void)?
        var framed = false
        @objc func pressed(_ g: UILongPressGestureRecognizer) {
            guard g.state == .began, let map = g.view as? MKMapView else { return }
            hold?(map.convert(g.location(in: map), toCoordinateFrom: map))
        }
        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let line = overlay as? MKPolyline {
                let r = MKPolylineRenderer(polyline: line)
                r.strokeColor = line.title == "private" ? .systemGray : UIColor(HS.goldButton)
                r.lineWidth = 5
                return r
            }
            let r = MKCircleRenderer(overlay: overlay)
            r.strokeColor = .systemPurple
            r.fillColor = UIColor.systemPurple.withAlphaComponent(0.12)
            return r
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> MKMapView {
        let m = MKMapView()
        m.delegate = context.coordinator
        m.mapType = .hybrid
        if onHold != nil {
            m.addGestureRecognizer(UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pressed(_:))))
        }
        return m
    }
    func updateUIView(_ m: MKMapView, context: Context) {
        context.coordinator.hold = onHold
        m.showsUserLocation = follow
        m.removeOverlays(m.overlays)
        m.removeAnnotations(m.annotations.filter { $0 is MKPointAnnotation })
        for z in zones {
            m.addOverlay(MKCircle(center: CLLocationCoordinate2D(latitude: z.lat, longitude: z.lon), radius: Double(z.radiusM)))
        }
        var bounds = MKMapRect.null
        for (path, shown) in paths where path.count > 1 {
            let line = MKPolyline(coordinates: path, count: path.count)
            line.title = shown ? "route" : "private"
            m.addOverlay(line)
            bounds = bounds.union(line.boundingMapRect)
        }
        for (coordinate, label) in pins {
            let pin = MKPointAnnotation()
            pin.coordinate = coordinate
            pin.title = label
            m.addAnnotation(pin)
        }
        if follow {
            if let focus { m.setRegion(MKCoordinateRegion(center: focus, latitudinalMeters: 500, longitudinalMeters: 500), animated: false) }
            else if !context.coordinator.framed { m.setUserTrackingMode(.follow, animated: false) }
        } else if !context.coordinator.framed {
            if !bounds.isNull {
                m.setVisibleMapRect(bounds, edgePadding: UIEdgeInsets(top: 32, left: 32, bottom: 32, right: 32), animated: false)
            } else if !pins.isEmpty && focus == nil {
                m.showAnnotations(m.annotations, animated: false)
            } else if let focus {
                m.setRegion(MKCoordinateRegion(center: focus, latitudinalMeters: 3000, longitudinalMeters: 3000), animated: false)
            }
        }
        context.coordinator.framed = true
    }
}

extension View {
    @ViewBuilder func hsDestination<Item: Hashable, Destination: View>(
        item: Binding<Item?>, @ViewBuilder destination: @escaping (Item) -> Destination
    ) -> some View {
        if #available(iOS 17, *) {
            navigationDestination(item: item, destination: destination)
        } else {
            navigationDestination(isPresented: Binding(
                get: { item.wrappedValue != nil },
                set: { if !$0 { item.wrappedValue = nil } }
            )) {
                if let value = item.wrappedValue { destination(value) }
            }
        }
    }
}
