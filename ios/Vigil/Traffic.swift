import SwiftUI
import Network
import Darwin

/// Count physical Wi-Fi and cellular interfaces once. Never add VPN tunnels on top.
private func counters(_ names: Set<String>) -> [String:ByteSample] {
    var head: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&head) == 0, let head else { return [:] }
    defer { freeifaddrs(head) }
    var totals = [String:ByteSample]()
    var current: UnsafeMutablePointer<ifaddrs>? = head
    while let node = current {
        let iface = node.pointee
        current = iface.ifa_next
        guard let name = iface.ifa_name, let address = iface.ifa_addr, let data = iface.ifa_data,
              Int32(address.pointee.sa_family) == AF_LINK, iface.ifa_flags & UInt32(IFF_UP) != 0 else { continue }
        let key = String(cString: name)
        guard names.contains(key) else { continue }
        let stats = data.assumingMemoryBound(to: if_data.self).pointee
        totals[key] = ByteSample(received: UInt64(stats.ifi_ibytes), sent: UInt64(stats.ifi_obytes))
    }
    return totals
}

@MainActor final class Meter: ObservableObject {
    @Published var readings = [LinkReading]()
    @Published var live = false
    @Published var network = "Checking connection"
    @Published var alerts = [Date]()
    private var names = Set<String>()
    private var previous: ([String:ByteSample], TimeInterval)?
    private var monitor: NWPathMonitor?
    private var session = UUID()
    private var streak = 0
    private var lastAlert = Date.distantPast
    private var timer: Timer?
    func update(_ active: Bool) {
        if active == (monitor != nil) { return }
        timer?.invalidate()
        monitor?.cancel()
        monitor = nil
        session = UUID()
        names = []
        previous = nil
        live = false
        readings = []
        streak = 0
        guard active else { network = "Paused"; return }
        let watcher = NWPathMonitor()
        let id = session
        monitor = watcher
        network = "Checking connection"
        watcher.pathUpdateHandler = { [weak self] path in
            let names = Set(path.availableInterfaces.filter { $0.type == .wifi || $0.type == .cellular || $0.type == .wiredEthernet }.map(\.name))
            let label = path.status != .satisfied ? "Offline" : path.usesInterfaceType(.wifi) ? "Wi-Fi" : path.usesInterfaceType(.cellular) ? "Cellular" : "Connected"
            Task { @MainActor in
                guard let self, self.session == id else { return }
                self.network = label
                self.names = names
                self.tick()
            }
        }
        watcher.start(queue: DispatchQueue(label: "ShieldLark.path"))
        let tick = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        timer = tick
        RunLoop.main.add(tick, forMode: .common)
    }
    func reset() {
        previous = nil
        readings = []
        alerts = []
        streak = 0
        live = false
    }
    private func tick() {
        let now = Date()
        let sample = counters(names)
        defer { previous = (sample, now.timeIntervalSinceReferenceDate) }
        guard let prior = previous, let current = LinkReading(prior.0, sample, seconds: now.timeIntervalSinceReferenceDate - prior.1) else {
            live = false
            readings = []
            streak = 0
            return
        }
        live = true
        streak = current.unusualUpload(after: readings) ? streak + 1 : 0
        if streak >= 3 && now.timeIntervalSince(lastAlert) > 90 {
            alerts = [now] + Array(alerts.prefix(19))
            lastAlert = now
        }
        readings = Array(readings.suffix(59)) + [current]
    }
    static func rate(_ value: Double?) -> String {
        guard let value else { return "—" }
        if value >= 1_000_000 { return String(format: "%.1f MB/s", value / 1_000_000) }
        if value >= 1000 { return String(format: "%.1f KB/s", value / 1000) }
        return "\(Int(value)) B/s"
    }
}

struct TrafficCard: View {
    @EnvironmentObject var meter: Meter
    var detail = false
    let cyan = Color(red: 0.30, green: 0.91, blue: 1)
    let purple = Color(red: 0.73, green: 0.65, blue: 1)
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Text("Network traffic").font(.headline.bold())
                Spacer()
                Text(meter.live ? "Live" : meter.network == "Offline" ? "Offline" : "Waiting")
                    .font(.subheadline.bold()).padding(.horizontal, 10).padding(.vertical, 3)
                    .foregroundStyle(.mint).background(.mint.opacity(0.15), in: Capsule())
                if !detail { Image(systemName: "chevron.right").font(.subheadline.bold()) }
            }
            HStack(alignment: .top, spacing: 6) {
                rate("Incoming", "arrow.down", cyan, meter.live ? meter.readings.last?.incoming : nil)
                rate("Outgoing", "arrow.up", purple, meter.live ? meter.readings.last?.outgoing : nil)
            }
            let points = meter.readings
            let peak = max(1024.0, points.map { max($0.incoming,$0.outgoing) }.max() ?? 0)
            Canvas { context, size in
                let h = size.height - 8
                for i in 0...3 {
                    let y = 4 + h * CGFloat(i) / 3
                    var rule = Path()
                    rule.move(to: CGPoint(x: 0, y: y))
                    rule.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(rule, with: .color(.white.opacity(0.15)), lineWidth: 0.6)
                }
                for n in 0...1 {
                    var line = Path()
                    let ink = n == 0 ? cyan : purple
                    for (i,s) in points.enumerated() {
                        let x = (size.width - 6) * CGFloat(60 - points.count + i) / 59 + 3
                        let y = 4 + h * (1 - CGFloat((n == 0 ? s.incoming : s.outgoing) / peak))
                        let p = CGPoint(x:x, y:y)
                        if i == 0 { line.move(to:p) } else { line.addLine(to:p) }
                        if i == points.count - 1 {
                            context.fill(Path(ellipseIn: CGRect(x:x-3,y:y-3,width:6,height:6)),with:.color(ink))
                        }
                    }
                    context.stroke(line, with:.color(ink), style:StrokeStyle(lineWidth:2,lineCap:.round,lineJoin:.round,dash:n == 0 ? [] : [5,3]))
                }
            }.frame(height: detail ? 132 : 86)
             .accessibilityLabel("Last \(points.count) readings. Peak \(Meter.rate(points.isEmpty ? nil : points.map { max($0.incoming,$0.outgoing) }.max())).")
            if !meter.alerts.isEmpty { Label("Large upload observed", systemImage:"exclamationmark.triangle").font(.subheadline.bold()).foregroundStyle(.orange) }
        }.padding(16).foregroundStyle(.white)
            .background(LinearGradient(colors:[Color(red:0.095,green:0.215,blue:0.41),Color(red:0.032,green:0.085,blue:0.19)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:20))
    }
    func rate(_ name:String, _ icon:String, _ color:Color, _ amount:Double?) -> some View {
        VStack(alignment:.leading,spacing:3) {
            HStack(spacing:3) {
                Image(systemName:icon).foregroundStyle(color)
                Text(name)
            }.font(.subheadline.weight(.semibold))
            Text(Meter.rate(amount)).font(.title3.bold().monospacedDigit()).minimumScaleFactor(0.7).lineLimit(1)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct TrafficDetail: View {
    @EnvironmentObject var meter: Meter
    @State private var view = 0
    var body: some View {
        Page {
            Picker("Traffic", selection:$view) {
                Text("Live").tag(0)
                Text("Alerts").tag(1)
                Text("Apps & domains").tag(2)
            }.pickerStyle(.segmented)
            if view == 0 {
                TrafficCard(detail:true)
                Panel {
                    Label(meter.network, systemImage:"network").font(.headline)
                    Text("Rates come from available network interfaces while this screen or Home is open. They include other apps and don’t identify the sender or contents.").font(.subheadline)
                    if !meter.live { Text("Waiting for two consecutive readings. A dash means the counters are unavailable.").font(.footnote).foregroundStyle(.secondary) }
                }
            } else if view == 1 {
                if meter.alerts.isEmpty { EmptyNote("No large uploads flagged this session", icon:"waveform.path.ecg") }
                ForEach(meter.alerts,id:\.self) { date in
                    Panel {
                        Text(date,style:.time).font(.caption)
                        Text("Sustained upload spike").font(.headline)
                        Text("Above 2 MB/s and eight times your recent median for three readings. Check backup, video and sharing activity. This alone can’t confirm data theft.")
                    }
                }
            } else {
                PrivacyReportView()
            }
        }.navigationTitle("Live traffic").toolbar { Button("Reset") { meter.reset() } }
    }
}
