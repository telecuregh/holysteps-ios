import SwiftUI

// Faith in Fitness on screen (Android's ui/screens/FitnessFaithViews.kt): the Profile row and its picker, the quick
// "Scripture cues" switch on Start a Walk, and the line at the finish of a walk.

/// Profile › Faith and content: "Faith in Fitness" with Full, Light and Fitness only. Faith mode only; never locked.
struct FitnessFaithRow: View {
    @AppStorage(FitnessFaith.key) private var raw = FitnessFaith.full.rawValue
    @State private var open = false

    var body: some View {
        let level = FitnessFaith.fromName(raw)
        Button { open = true } label: {
            SettingsRow(symbol: "figure.walk", title: "Faith in Fitness", value: level.shownLabel + " · " + tr(level.blurb), hex: HS.goldEdgeHex)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $open) {
            HSSheet(title: tr("Faith in Fitness"), doneLabel: "Done") {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        T("Choose how much faith shows up in your walks and workouts. Your Faith tab stays the same.")
                            .font(.hs(13)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                        ForEach(FitnessFaith.allCases) { f in
                            let on = f == level
                            Button { raw = f.rawValue; open = false } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        D(f.shownLabel).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                        Spacer()
                                        if on { Image(systemName: "checkmark").foregroundStyle(HS.gold) }
                                    }
                                    T(f.blurb).font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 10).fill(on ? HS.goldButton.opacity(0.18) : .clear))
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? HS.goldEdge : HS.goldEdge.opacity(0.18), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                        T("Free for everyone. Turn it back on anytime.").font(.hs(11)).foregroundStyle(HS.textSubtle)
                    }
                    .padding(20)
                }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

/// The quick "Scripture cues" switch on Start a Walk, mirroring Profile › Faith in Fitness. On is Full. Off is Light (a
/// verse at the finish only) unless the person already chose Fitness only, which it leaves as it is.
struct ScriptureCuesToggle: View {
    @AppStorage(FitnessFaith.key) private var raw = FitnessFaith.full.rawValue

    var body: some View {
        let level = FitnessFaith.fromName(raw)
        GlassCard {
            Toggle(isOn: Binding(get: { level == .full },
                                 set: { on in raw = (on ? FitnessFaith.full : (level == .off ? FitnessFaith.off : FitnessFaith.light)).rawValue })) {
                VStack(alignment: .leading, spacing: 2) {
                    T("Scripture cues").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                    T(level == .full ? "Prayers and verses during your walk."
                      : level == .light ? "Off while you walk. A verse at the finish." : "Fitness only. Turn it back on anytime.")
                        .font(.hs(11)).foregroundStyle(HS.textMuted)
                }
            }
            .tint(HS.goldButton)
        }
    }
}

/// The line at the end of a walk: a verse at Full or Light, encouragement with Fitness only. Never empty.
struct FitnessFinishCard: View {
    let level: FitnessFaith
    let seed: Int

    var body: some View {
        let line = FitnessWords.finish(level, seed: seed)
        GlassCard(glow: HS.goldButton, warm: true) {
            VStack(alignment: .leading, spacing: 4) {
                if line.reference.isEmpty {
                    T(line.text).font(.hs(14)).foregroundStyle(HS.text)
                } else {
                    D("“" + tr(line.text) + "”").font(.hs(14)).italic().foregroundStyle(HS.text)
                    D("— " + tr(line.reference) + (I18n.shared.spanish ? "" : " (KJV)")).font(.hs(12)).foregroundStyle(HS.textMuted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}
