import SwiftUI
import CoreLocation

private struct OutdoorResult: Decodable {
    let summary, advice, source: String
    let caution: Bool
    let validUntil: Double
}

@MainActor private final class ForecastReader: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var result: OutdoorResult?
    @Published var message = ""
    @Published var checking = false
    @Published var enabled = false
    private var manager: CLLocationManager?
    private var job: Task<Void, Never>?
    private var timeout: Task<Void, Never>?

    func check() {
        guard !checking, !TeenProfile.isTeen else { return }
        enabled = true
        checking = true
        message = "Checking nearby forecast…"
        result = nil
        let m = CLLocationManager()
        manager = m
        m.desiredAccuracy = kCLLocationAccuracyKilometer
        m.delegate = self
        timeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 25_000_000_000)
            if !Task.isCancelled { self?.failed() }
        }
        if m.authorizationStatus == .notDetermined { m.requestWhenInUseAuthorization() }
        else { request(m) }
    }
    private func request(_ manager: CLLocationManager) {
        guard manager === self.manager, checking else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        case .notDetermined: break
        default: failed()
        }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.request(manager) }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in if manager === self.manager { self.failed() } }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            guard manager === self.manager else { return }
            guard let point = locations.last, abs(point.timestamp.timeIntervalSinceNow) < 600,
                  point.horizontalAccuracy >= 0, point.horizontalAccuracy < 20000 else { self.failed(); return }
            self.manager = nil
            self.load(point.coordinate)
        }
    }
    private func load(_ c: CLLocationCoordinate2D) {
        job = Task {
            do {
                var request = URLRequest(url: URL(string: "https://holysteps.org/holysteps/api/outdoor-forecast")!)
                request.httpMethod = "POST"
                request.timeoutInterval = 9
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONEncoder().encode(["lat": (c.latitude*10).rounded()/10, "lon": (c.longitude*10).rounded()/10])
                let (data, _) = try await URLSession.shared.data(for: request)
                let info = try JSONDecoder().decode(OutdoorResult.self, from: data)
                guard !Task.isCancelled else { return }
                guard info.validUntil > Date().timeIntervalSince1970*1000 else { failed(); return }
                timeout?.cancel()
                message = ""
                result = info
                checking = false
            } catch { if !Task.isCancelled { failed() } }
        }
    }
    func stop() {
        timeout?.cancel()
        job?.cancel()
        manager?.delegate = nil
        manager = nil
        enabled = false
        checking = false
        result = nil
        message = ""
    }
    private func failed() {
        stop()
        message = "Weather unavailable. Check location access and local alerts."
    }
}

struct OutdoorForecastView: View {
    @StateObject private var reader = ForecastReader()
    var body: some View {
        if !TeenProfile.isTeen {
            VStack(alignment: .leading, spacing: 3) {
                Button(reader.enabled ? "Weather on · Stop" : "Check weather · approximate location") {
                    if reader.enabled { reader.stop() } else { reader.check() }
                }
                if let info = reader.result {
                    Text(info.summary).bold()
                    Text(info.advice).foregroundStyle(info.caution ? Color.orange : Color.primary)
                    Text(info.source).font(.caption2)
                } else if !reader.message.isEmpty { Text(reader.message) }
            }
            .font(.footnote)
            .task(id: reader.enabled) {
                while reader.enabled && !Task.isCancelled {
                    let remaining = (reader.result?.validUntil ?? 0)/1000 - Date().timeIntervalSince1970
                    let delay = reader.checking ? 2.0 : max(1, min(900, remaining))
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    if reader.enabled && !Task.isCancelled && !reader.checking { reader.check() }
                }
            }
            .onDisappear { reader.stop() }
        }
    }
}
