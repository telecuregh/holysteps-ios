import SwiftUI
import UIKit

/// "Connect a cuff": find a Bluetooth blood-pressure cuff, connect, take a reading, and save it into the blood-pressure log
/// exactly like a typed reading. Only cuffs that share readings the standard Bluetooth way (Blood Pressure Profile) appear.
/// Read-only and private: nothing is written to the cuff and nothing leaves this phone.
struct BloodPressureCuffView: View {
    let perinatal: Bool
    var onSaved: (String?) -> Void = { _ in }
    @ObservedObject private var link = BloodPressureCuffLink.shared
    @Environment(\.dismiss) private var dismiss
    @State private var savedNote: String?
    @State private var justSaved = false

    var body: some View {
        NavigationStack {
            ZStack {
                HSBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        T("Connect a cuff").font(.hs(26)).foregroundStyle(HS.text)
                        T("Take a reading with a Bluetooth blood-pressure cuff and it lands in your log. It stays on this phone.")
                            .font(.hs(13)).foregroundStyle(HS.textMuted)
                        GlassCard { VStack(alignment: .leading, spacing: 10) { content }.frame(maxWidth: .infinity, alignment: .leading) }
                        T("Works with cuffs that share their readings the standard Bluetooth way (many Omron, A&D, Beurer, Withings, iHealth and Microlife cuffs). A cuff that only talks to its maker's app won't show up here; type that reading in instead. HolySteps only listens: it never starts, stops or changes your cuff.")
                            .font(.hs(11)).foregroundStyle(HS.textSubtle)
                    }
                    .padding(20)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(tr("Done")) { link.clear(); dismiss() } } }
        }
        .onDisappear { link.stopScan(); link.disconnect() }
    }

    // MARK: States

    @ViewBuilder private var content: some View {
        if let p = link.problem { T(p).font(.hs(12, .semibold)).foregroundStyle(HS.gold) }
        if justSaved {
            savedView
        } else {
            switch link.phase {
            case .scanning:
                T("Looking for cuffs nearby. Switch your cuff's Bluetooth on (many do this with a button or when you start a measurement). This takes up to 20 seconds.")
                    .font(.hs(12)).foregroundStyle(HS.textMuted)
                ForEach(link.found) { d in deviceRow(d) { link.connect(d) } }
                pill("Stop looking") { link.stopScan() }
            case .bluetoothOff:
                T("Bluetooth is off. Turn it on in Control Center or Settings, then look again.").font(.hs(13)).foregroundStyle(HS.text)
                HStack { pill("Open Settings") { openSettings() }; pill("Look again") { link.scan() } }
            case .denied:
                T("HolySteps isn't allowed to use Bluetooth. Allow it in Settings, under HolySteps. It is used only to connect to your cuff or treadmill, and nothing leaves your phone.")
                    .font(.hs(13)).foregroundStyle(HS.text)
                pill("Open Settings") { openSettings() }
            case .unsupported:
                T("This iPhone can't use Bluetooth. Type your reading in instead.").font(.hs(13)).foregroundStyle(HS.text)
            case .connecting:
                HStack(spacing: 10) { ProgressView(); D(tr("Connecting to ") + link.deviceName + "…").font(.hs(13)).foregroundStyle(HS.text) }
                T("If your iPhone asks to pair, accept.").font(.hs(12)).foregroundStyle(HS.textMuted)
                pill("Cancel") { link.disconnect() }
            case .waiting:
                waitingView
            case .lost:
                T("The cuff disconnected.").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                if link.reading != nil { readingView }
                else { T("Wake it up and look again; some cuffs switch Bluetooth off by themselves a minute after a measurement.").font(.hs(12)).foregroundStyle(HS.textMuted) }
                HStack { pill("Look again") { link.disconnect(); link.scan() } }
            case .idle:
                if link.scanEmpty {
                    T("No cuffs found.").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                    T("Wake the cuff and stand near it. Many cuffs allow only one connection at a time, so close other apps that use it, including the cuff maker's app.")
                        .font(.hs(12)).foregroundStyle(HS.textSubtle)
                }
                if !link.found.isEmpty { ForEach(link.found) { d in deviceRow(d) { link.connect(d) } } }
                GoldButton(title: link.scanEmpty ? "Try again" : "Look for my cuff") { link.scan() }
            }
        }
    }

    @ViewBuilder private var waitingView: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle").foregroundStyle(HS.gold)
            D(tr("Connected to ") + link.deviceName).font(.hs(14, .semibold)).foregroundStyle(HS.text)
        }
        if link.reading != nil { readingView }
        else {
            T("Sit quietly for 5 minutes, back supported, feet flat, arm at heart level. Then start a measurement on the cuff; the reading appears here.")
                .font(.hs(13)).foregroundStyle(HS.text)
            if let p = link.livePressure { D(tr("Cuff pressure: ") + "\(p) mmHg").font(.hs(15, .semibold)).foregroundStyle(HS.textSecondary) }
        }
        pill("Disconnect") { link.disconnect() }
    }

    @ViewBuilder private var readingView: some View {
        if let r = link.reading {
            if BPCuffParser.isSavable(r), let s = r.sys, let d = r.dia {
                D("\(s)/\(d)").font(.hs(36, .bold)).foregroundStyle(HS.text)
                D("mmHg" + (BPCuffParser.savablePulse(r).map { "  ·  " + tr("pulse") + " \($0)" } ?? "")).font(.hs(13)).foregroundStyle(HS.textSecondary)
                D(tr(BloodPressureStore.category(s, d))).font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                if r.unit == .kPa { T("The cuff reported kPa; HolySteps shows it in mmHg.").font(.hs(11)).foregroundStyle(HS.textSubtle) }
                ForEach(statusNotes(r), id: \.self) { n in T(n).font(.hs(12)).foregroundStyle(HS.textMuted) }
                GoldButton(title: "Save this reading") { save(r) }
                pill("Discard") { link.clearReading() }
            } else {
                T("The cuff didn't send a usable reading. Check the cuff sits snugly on your bare upper arm, stay still, and try again.")
                    .font(.hs(13)).foregroundStyle(HS.text)
                pill("OK") { link.clearReading() }
            }
        }
    }

    private var savedView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) { Image(systemName: "checkmark.circle.fill").foregroundStyle(HS.gold); T("Saved to your log").font(.hs(15, .semibold)).foregroundStyle(HS.text) }
            if let n = savedNote { T(n).font(.hs(13)).foregroundStyle(HS.textSecondary) }
            T("A second reading 1 minute later counts with this one as a single sitting.").font(.hs(12)).foregroundStyle(HS.textMuted)
            HStack {
                pill("Take another") { justSaved = false; savedNote = nil; link.clearReading() }
                pill("Done") { link.clear(); dismiss() }
            }
        }
    }

    // MARK: Actions

    private func statusNotes(_ r: CuffReading) -> [String] {
        guard let s = r.status else { return [] }
        var out: [String] = []
        if s.bodyMovement { out.append("The cuff noticed movement during the reading. Stay still and take it again.") }
        if s.cuffLoose { out.append("The cuff may be too loose. Fit it snugly on your bare upper arm.") }
        if s.badPosition { out.append("The cuff says your position wasn't right. Sit with your arm resting at heart level.") }
        if s.irregularPulse { out.append("The cuff noticed an irregular pulse. If it happens often, mention it to your doctor.") }
        return out
    }

    private func save(_ r: CuffReading) {
        guard BPCuffParser.isSavable(r), let s = r.sys, let d = r.dia else { return }
        let at = link.readingAt
        let store = BloodPressureStore.shared
        // The same reading twice (a cuff that sends it again on reconnect) is kept once.
        if !store.readings.contains(where: { abs($0.at.timeIntervalSince(at)) < 5 && $0.sys == s && $0.dia == d }) {
            store.add(.init(at: at, sys: s, dia: d, pulse: BPCuffParser.savablePulse(r)))
        }
        savedNote = Numbers.judge(.bp, Double(s), Double(d), male: true, heightIn: 0, perinatal: perinatal)?.words
        onSaved(savedNote)
        link.clearReading()
        justSaved = true
    }

    // MARK: Pieces

    private func pill(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            T(title).font(.hs(14, .semibold)).foregroundStyle(HS.gold)
                .padding(.horizontal, 16).padding(.vertical, 9)
                .overlay(Capsule().strokeBorder(HS.goldEdge, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func deviceRow(_ d: CuffDevice, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                D(d.name).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                Spacer()
                T(d.signal > -60 ? "Strong signal" : d.signal > -80 ? "Good signal" : "Weak signal").font(.hs(11)).foregroundStyle(HS.textMuted)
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
}
