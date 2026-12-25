import SwiftUI
import UIKit

/// Saving a treadmill walk: the same indoor WalkRecord the live walk makes (history, weekly active minutes, the step goal).
@MainActor
enum TreadmillSave {
    /// Steps are never sent by a treadmill: they are estimated from the distance and the person's step length.
    static func record(start: Date, activeSec: Int, stillSec: Int, distanceM: Double, bandSec: [Int], kcal: Double) -> WalkRecord {
        let avg = activeSec > 0 ? distanceM / Double(activeSec) * 3.6 : 0
        return WalkRecord(id: UUID().uuidString, start: start, end: start.addingTimeInterval(Double(activeSec + stillSec)), outdoor: false, planId: "free",
                          activeSec: activeSec, stillSec: stillSec, distanceM: Int(distanceM.rounded()),
                          steps: TreadmillMath.estimatedSteps(distanceM: distanceM, strideM: WalkBody.current.strideM), bandSec: bandSec,
                          avgKmh: avg, kcal: Int(kcal.rounded()), route: [], prayer: nil, autoPause: true)
    }

    static func store(_ r: WalkRecord, addSteps: Bool) {
        WalkStore.shared.add(r)
        ActivityLog.shared.add(.walk)
        if addSteps { StepsModel.shared.logTreadmill(steps: r.steps) }
        FeatureUse.shared.use("Treadmill")
    }
}

/// Fitness › Treadmill: connect by Bluetooth, by Wi-Fi, or from the treadmill's own app, or type the walk in. Read-only and
/// private: everything stays on this phone.
struct TreadmillView: View {
    @ObservedObject private var link = TreadmillLink.shared
    @ObservedObject private var wifi = TreadmillLink.shared.wifi
    @ObservedObject private var health = TreadmillHealthImport.shared
    @Environment(\.dismiss) private var dismiss
    @State private var saved: WalkRecord?
    @State private var addSteps = true
    @State private var tooShort = false
    @State private var confirmDiscard = false
    @State private var speed = ""
    @State private var incline = ""
    @State private var minutes = ""
    @State private var distance = ""
    @State private var manualProblem: String?
    @State private var showConnectionPlans = false
    @ObservedObject private var access = AccountStore.shared

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T("Treadmill").font(.hs(26)).foregroundStyle(HS.text)
                    T("Connect your treadmill, bring in a workout from its app, or type your walk in. It all stays on this phone.")
                        .font(.hs(13)).foregroundStyle(HS.textMuted)
                    if link.active { liveSection }
                    else {
                        if access.hasAnyPlan {
                            bluetoothCard
                            wifiCard
                            appCard
                        } else {
                            GlassCard(padding:16) {
                                VStack(alignment:.leading,spacing:10) {
                                    T("Connected workouts · Any plan").font(.hs(18,.semibold)).foregroundStyle(HS.text)
                                    T("Track a live session over Bluetooth or Wi-Fi, or import a workout. Manual entry stays free.").foregroundStyle(HS.textSecondary)
                                    GoldButton(title:"View plans") { showConnectionPlans = true }
                                }
                            }
                        }
                        manualCard
                    }
                }
                .padding(20)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { FeatureUse.shared.use("Treadmill") }
        .onDisappear { link.stopScan(); wifi.stopSearch() }
        .sheet(isPresented: $showConnectionPlans) { PlansView(choice:.treadmill) }
        .sheet(item: $saved) { r in
            NavigationStack { WalkSummaryView(record: r) { saved = nil } }
        }
        .alert(tr("Too short to save"), isPresented: $tooShort) {
            Button(tr("OK"), role: .cancel) {}
        } message: { T("A walk needs at least a minute of walking.") }
        .confirmationDialog(tr("Throw away this walk?"), isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button(tr("Throw it away"), role: .destructive) { link.clear() }
            Button(tr("Keep it"), role: .cancel) {}
        }
    }

    // MARK: Pieces

    private func cardHeader(_ symbol: String, _ title: String, _ about: String) -> some View {
        HStack(spacing: 12) {
            IconBadge(symbol: symbol, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                T(title).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                T(about).font(.hs(12)).foregroundStyle(HS.textMuted)
            }
            Spacer(minLength: 0)
        }
    }

    private func pill(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            T(title).font(.hs(14, .semibold)).foregroundStyle(HS.gold)
                .padding(.horizontal, 16).padding(.vertical, 9)
                .overlay(Capsule().strokeBorder(HS.goldEdge, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func note(_ s: String) -> some View {
        T(s).font(.hs(12)).foregroundStyle(HS.textSubtle).fixedSize(horizontal: false, vertical: true)
    }

    private func deviceRow(_ d: TreadmillDevice, signal: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                D(d.name).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                Spacer()
                if signal { T(d.signal > -60 ? "Strong signal" : d.signal > -80 ? "Good signal" : "Weak signal").font(.hs(11)).foregroundStyle(HS.textMuted) }
                Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(HS.textMuted)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.goldEdge.opacity(0.3), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func openSettings() {
        if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
    }

    // MARK: Bluetooth

    private var bluetoothCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                cardHeader("dot.radiowaves.left.and.right", "Bluetooth", "Find your treadmill, connect, and watch your walk live.")
                if let p = link.problem { T(p).font(.hs(12, .semibold)).foregroundStyle(HS.gold) }
                switch link.phase {
                case .scanning:
                    T("Looking for treadmills nearby. This takes up to 20 seconds.").font(.hs(12)).foregroundStyle(HS.textMuted)
                    ForEach(link.found) { d in deviceRow(d, signal: true) { link.connect(d) } }
                    pill("Stop looking") { link.stopScan() }
                case .bluetoothOff:
                    T("Bluetooth is off. Turn it on in Control Center or Settings, then scan again.").font(.hs(13)).foregroundStyle(HS.text)
                    HStack { pill("Open Settings") { openSettings() }; pill("Scan again") { link.scan() } }
                case .denied:
                    T("HolySteps isn't allowed to use Bluetooth. Allow it in Settings, under HolySteps. It is used only to connect to your treadmill, and nothing leaves your phone.")
                        .font(.hs(13)).foregroundStyle(HS.text)
                    pill("Open Settings") { openSettings() }
                case .unsupported:
                    T("This iPhone can't use Bluetooth. Use From an app, or Enter it yourself.").font(.hs(13)).foregroundStyle(HS.text)
                default:
                    if link.scanEmpty {
                        T("No treadmills found.").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                        note("Wake the treadmill and stand near it. Many treadmills allow only one connection at a time, so close other apps that use it, including the treadmill maker's app.")
                    }
                    if !link.found.isEmpty {
                        ForEach(link.found) { d in deviceRow(d, signal: true) { link.connect(d) } }
                    }
                    GoldButton(title: link.scanEmpty ? "Try again" : "Scan for treadmills") { link.scan() }
                    note("Looks for treadmills that share their data the standard way (Fitness Machine). HolySteps only listens: it never starts, stops or changes your treadmill.")
                }
            }
        }
    }

    // MARK: Wi-Fi

    private var wifiCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                cardHeader("wifi", "Wi-Fi", "For treadmills that share their data on your home network.")
                if wifi.blocked {
                    T("HolySteps isn't allowed to look at your home network. Turn on Local Network for HolySteps in Settings.").font(.hs(13)).foregroundStyle(HS.text)
                    pill("Open Settings") { openSettings() }
                } else if wifi.searching {
                    T("Looking on your Wi-Fi. This takes about 10 seconds.").font(.hs(12)).foregroundStyle(HS.textMuted)
                    ForEach(wifi.found) { d in deviceRow(d, signal: false) { wifi.connect(d) } }
                } else {
                    if wifi.searchEmpty {
                        T("No treadmill found on your Wi-Fi.").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                        note("That is normal: most treadmills use Wi-Fi only to talk to their own app. For those, use From an app below.")
                    }
                    if !wifi.found.isEmpty { ForEach(wifi.found) { d in deviceRow(d, signal: false) { wifi.connect(d) } } }
                    pill(wifi.searchEmpty ? "Try again" : "Look on my Wi-Fi") { wifi.search() }
                }
                note("Works only with treadmills and trainers that offer Wahoo Direct Connect on the same Wi-Fi as this iPhone. Treadmills whose Wi-Fi only reaches the maker's app can't be found this way: their workouts come in through From an app.")
            }
        }
    }

    // MARK: From an app

    private var appCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                cardHeader("square.and.arrow.down", "From an app", "Bring in a workout your treadmill's app saved to Apple Health.")
                if !health.available {
                    T("Apple Health isn't available on this device. Use Enter it yourself.").font(.hs(13)).foregroundStyle(HS.text)
                } else {
                    if health.loaded && health.workouts.isEmpty {
                        T("No treadmill workouts found in the last 30 days.").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                        note("Finish a workout in your treadmill's app (Peloton, iFit, Kinomap, Zwift, Apple Fitness, Samsung Health, Garmin and others), make sure it saves to Apple Health, then try again.")
                    }
                    ForEach(health.workouts) { w in
                        Button { saved = health.add(w) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    D(w.source).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                                    D(workoutLine(w)).font(.hs(12)).foregroundStyle(HS.textMuted)
                                }
                                Spacer()
                                T("Add").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.goldEdge.opacity(0.3), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                    pill(health.loaded ? "Look again" : "Choose a workout") { Task { await health.open() } }
                    note("HolySteps only reads walking and running workouts from Apple Health, and only after you allow it. It never writes to Health. Steps from the workout are already in your Health total, so they aren't added again.")
                }
            }
        }
    }

    private func workoutLine(_ w: ImportableWorkout) -> String {
        var parts = [w.start.formatted(date: .abbreviated, time: .shortened), tr("\(max(1, w.durationSec / 60)) min")]
        if let d = w.distanceM, d > 0 { parts.append("\(milesText(d)) \(distanceUnitShort)") }
        if let hr = w.avgHr { parts.append(tr("\(hr) bpm")) }
        return parts.joined(separator: " · ")
    }

    // MARK: Enter it yourself

    private func manualField(_ label: String, _ text: Binding<String>, decimal: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            T(label).font(.hs(11)).foregroundStyle(HS.textMuted)
            TextField("", text: text)
                .keyboardType(decimal ? .decimalPad : .numberPad).font(.hs(15)).foregroundStyle(HS.text)
                .padding(10).background(RoundedRectangle(cornerRadius: 10).strokeBorder(HS.overlay(0.15), lineWidth: 1))
        }
    }

    private func number(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) }

    private var manualCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                cardHeader("square.and.pencil", "Enter it yourself", "Type in what the treadmill showed.")
                HStack(spacing: 10) {
                    manualField(usesKm ? "Speed (km/h)" : "Speed (mph)", $speed, decimal: true)
                    manualField("Incline (%)", $incline, decimal: true)
                }
                HStack(spacing: 10) {
                    manualField("Minutes", $minutes, decimal: false)
                    manualField(usesKm ? "Distance (km)" : "Distance (miles)", $distance, decimal: true)
                }
                note("Give the minutes, and either the speed or the distance. The other one is worked out. Steps are estimated from the distance and your step length.")
                if let p = manualProblem { T(p).font(.hs(12, .semibold)).foregroundStyle(HS.gold) }
                Toggle(isOn: $addSteps) { T("Add the estimated steps to today").font(.hs(13)).foregroundStyle(HS.text) }.tint(HS.goldButton)
                GoldButton(title: "Save walk") { saveManual() }
            }
        }
    }

    private func saveManual() {
        let (entry, problem) = TreadmillManual.resolve(speed: number(speed), minutes: Int(minutes), distance: number(distance), incline: number(incline), km: usesKm)
        guard let e = entry else {
            switch problem {
            case .needTime: manualProblem = "Add how many minutes you walked."
            case .needSpeedOrDistance: manualProblem = "Add the speed or the distance."
            case .tooFast: manualProblem = "That speed is faster than a walk or run this screen can save. Check the numbers."
            case .tooLong: manualProblem = "That is longer than ten hours. Check the minutes."
            case .tooFar: manualProblem = "That distance is too far for one session. Check the numbers."
            case .badIncline: manualProblem = "Incline can be from 0 to 30 percent."
            case nil: manualProblem = "Check the numbers."
            }
            return
        }
        manualProblem = nil
        var bands = [0, 0, 0, 0, 0]
        bands[TreadmillMath.bandIndex(kmh: e.avgKmh)] = e.activeSec
        let met = WalkEnergy.met(kmh: e.avgKmh, treadmill: true) + TreadmillMath.inclineMetBonus(kmh: e.avgKmh, percent: e.inclinePercent)
        let kcal = WalkEnergy.activeKcal(met: met, kg: WalkBody.current.kg, seconds: Double(e.activeSec))
        let start = Date().addingTimeInterval(-Double(e.activeSec))
        let r = TreadmillSave.record(start: start, activeSec: e.activeSec, stillSec: 0, distanceM: e.distanceM, bandSec: bands, kcal: kcal)
        TreadmillSave.store(r, addSteps: addSteps)
        speed = ""; incline = ""; minutes = ""; distance = ""
        saved = r
    }

    // MARK: Live

    private func kmhText(_ kmh: Double?) -> String {
        guard let kmh else { return "—" }
        return String(format: "%.1f", usesKm ? kmh : kmh / 1.609344)
    }

    private var inclineText: String {
        guard let i = link.latest?.inclinePercent else { return "—" }
        return String(format: "%.1f", i)
    }

    private func tile(_ label: String, _ value: String, _ unit: String) -> some View {
        GlassCard(padding: 12) {
            VStack(alignment: .leading, spacing: 2) {
                T(label).font(.hs(11)).foregroundStyle(HS.textMuted)
                D(value).font(.hs(24, .semibold)).foregroundStyle(HS.text)
                if !unit.isEmpty { D(unit).font(.hs(11)).foregroundStyle(HS.textSubtle) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var liveSection: some View {
        let s = link.session
        GlassCard(warm: true) {
            VStack(alignment: .leading, spacing: 6) {
                switch link.phase {
                case .connecting: D(tr("Connecting to \(link.deviceName)")).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                case .lost:
                    T("The connection ended").font(.hs(16, .semibold)).foregroundStyle(HS.text)
                    T("What was recorded so far is kept. You can save it.").font(.hs(12)).foregroundStyle(HS.textMuted)
                default:
                    D(tr("Connected to \(link.deviceName)")).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                    T(link.via == .wifi ? "Over Wi-Fi" : "Over Bluetooth").font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                D(clock(s.totalSec)).font(.hs(40, .semibold)).foregroundStyle(HS.gold)
                if link.phase == .live && link.latest == nil { T("Waiting for the treadmill's data. Start the belt.").font(.hs(12)).foregroundStyle(HS.textMuted) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        let cols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        LazyVGrid(columns: cols, spacing: 12) {
            tile("Speed", kmhText(link.latest?.speedKmh), usesKm ? "km/h" : "mph")
            tile("Incline", inclineText, "%")
            tile("Distance", milesText(s.distanceM), distanceUnitShort)
            tile("Heart rate", link.heartRate.map { String($0) } ?? "—", "bpm")
            if !TeenProfile.isTeen { tile("Calories", "\(Int(s.kcal.rounded()))", "kcal") }
            tile("Steps (estimated)", "\(TreadmillMath.estimatedSteps(distanceM: s.distanceM, strideM: WalkBody.current.strideM).formatted())", "")
        }
        if !s.distanceFromTreadmill && s.activeSec > 0 { note("This treadmill doesn't send a distance, so it is worked out from its speed.") }
        Toggle(isOn: $addSteps) { T("Add the estimated steps to today").font(.hs(13)).foregroundStyle(HS.text) }.tint(HS.goldButton)
        if link.phase != .connecting {
            GoldButton(title: link.phase == .lost ? "Save what was recorded" : "Stop and save") { finishLive() }
        }
        Button { if s.activeSec > 0 { confirmDiscard = true } else { link.clear() } } label: {
            T(link.phase == .connecting ? "Cancel" : "Throw it away").font(.hs(14)).foregroundStyle(HS.textMuted).frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private func finishLive() {
        let s = link.session
        link.disconnect()
        guard s.activeSec >= 60 else { tooShort = true; link.clear(); return }
        let r = TreadmillSave.record(start: link.startDate, activeSec: s.activeSec, stillSec: s.stillSec, distanceM: s.distanceM, bandSec: s.bandSec, kcal: s.kcal)
        TreadmillSave.store(r, addSteps: addSteps)
        link.clear()
        saved = r
    }
}

/// The Treadmill row on the Fitness tab and in Start a Walk › Indoor.
struct TreadmillEntryRow: View {
    var body: some View {
        NavigationLink { TreadmillView() } label: {
            GlassCard {
                HStack(spacing: 12) {
                    IconBadge(symbol: "figure.run.treadmill", size: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        T("Treadmill").font(.hs(17, .semibold)).foregroundStyle(HS.text)
                        T("Connect by Bluetooth or Wi-Fi, bring a workout in from its app, or type it in.")
                            .font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                    Spacer(minLength: 10)
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(HS.textMuted)
                }
            }
        }
        .buttonStyle(.plain)
    }
}
