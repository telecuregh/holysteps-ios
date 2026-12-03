import SwiftUI
import UIKit
import HealthKit

// Apple Health, clearly named in the app (App Review Guideline 2.5.1 and Apple's HealthKit Human Interface
// Guidelines): a "From Apple Health" label wherever data read from or saved to Apple Health is shown, a short
// explainer before iPhone's Health permission sheet is shown the first time, and Profile › You › Apple Health,
// which lists exactly what HolySteps reads and writes. The kinds listed below must match the HKObjectType sets the
// code asks for: StepsModel (FitnessView.swift), WearableModel (Wearables.swift), HealthTemps (Temperature.swift),
// SpiritStressModel (SpiritStress.swift), BBTFromHealthButton (CycleCards.swift) and HealthCycleImport
// (BodyBasics.swift). HolySteps does not use CareKit.

/// The small attribution shown next to data that came from (or was saved to) Apple Health. Apple's guidelines ask
/// apps not to use the Health app's icon, so this is the plain "heart.fill" symbol in red with the words.
struct AppleHealthBadge: View {
    var text: String = "From Apple Health"
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "heart.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.red)
            T(text).font(.hs(11, .medium)).foregroundStyle(HS.textMuted)
        }
        .accessibilityElement(children: .combine)
    }
}

/// What HolySteps reads from and writes to Apple Health, in plain words (shown on the explainer and the settings page).
enum AppleHealthInfo {
    struct Kind: Identifiable {
        let id: String
        let symbol: String
        let name: String
        let use: String
    }

    static let reads: [Kind] = [
        Kind(id: "steps", symbol: "figure.walk", name: "Steps",
             use: "Your daily step count, goal and streak, Bible walks, group walking goals and the weekly recap"),
        Kind(id: "sleep", symbol: "bed.double", name: "Sleep",
             use: "Last night's sleep on Fitness, Rings & watches and the weekly recap"),
        Kind(id: "heartRate", symbol: "heart", name: "Heart rate and resting heart rate",
             use: "Your ring or watch readings on Rings & watches"),
        Kind(id: "hrv", symbol: "waveform.path.ecg", name: "Heart rate variability (HRV)",
             use: "Rings & watches, and Spirit & Stress, which compares prayer days with stress"),
        Kind(id: "spo2", symbol: "lungs", name: "Blood oxygen",
             use: "Your ring or watch readings on Rings & watches"),
        Kind(id: "workouts", symbol: "figure.run", name: "Workouts",
             use: "Recent workouts from your ring or watch on Rings & watches"),
        Kind(id: "bodyTemp", symbol: "thermometer", name: "Body temperature and sleeping wrist temperature",
             use: "Readings from a thermometer app, Apple Watch or a ring on the Temperature screen"),
        Kind(id: "bbt", symbol: "thermometer.sun", name: "Basal body temperature",
             use: "Waking temperatures for the Cycle tab, only when you tap to bring them in"),
        Kind(id: "flow", symbol: "drop", name: "Menstrual flow",
             use: "Your period history for the Cycle tab, only when you tap to bring it in"),
        Kind(id: "mindRead", symbol: "face.smiling", name: "State of Mind",
             use: "The moods you logged after prayer, shown in Spirit & Stress (iOS 18 or later)"),
    ]

    static let writes: [Kind] = [
        Kind(id: "mindWrite", symbol: "face.smiling", name: "State of Mind",
             use: "Only when you log how you feel after prayer in Spirit & Stress (iOS 18 or later)"),
    ]

    /// The Health app (opens it; Apple gives no deep link to an app's own permission page).
    static let healthAppURL = URL(string: "x-apple-health://")!
}

/// Shown once, right before iPhone's own Apple Health permission sheet appears for the first time (Apple's HealthKit
/// guidelines: explain why before asking). Every HealthKit authorization request in the app calls `confirm()` first.
@MainActor
final class AppleHealthIntro {
    static let shared = AppleHealthIntro()
    private static let seenKey = "appleHealthIntroSeen"
    /// Also true for someone who already answered iPhone's Health sheet in an earlier version (steps, rings and
    /// watches, temperature or HRV), so the explainer shows before the first request only.
    static var seen: Bool {
        let d = UserDefaults.standard
        return [seenKey, "healthAsked", "wearableOn", "tempHealthAsked", "spiritHrvAsked"].contains { d.bool(forKey: $0) }
    }

    private var waiting: [CheckedContinuation<Bool, Never>] = []
    private weak var host: UIViewController?

    /// True to go on and ask iPhone for permission; false if the person chose "Not now".
    func confirm() async -> Bool {
        if Self.seen { return true }
        if host == nil {
            // Present over whatever is on screen (a sheet included), the same way FreedomContactPicker does.
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
            var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
            while let next = top?.presentedViewController { top = next }
            guard let presenter = top else { return true }
            let sheet = AppleHealthIntroSheet(onContinue: { [weak self] in self?.finish(true) },
                                              onNotNow: { [weak self] in self?.finish(false) })
            let h = UIHostingController(rootView: sheet)
            h.isModalInPresentation = true   // answered with a button, so the wait below always ends
            presenter.present(h, animated: true)
            host = h
        }
        return await withCheckedContinuation { cont in
            waiting.append(cont)
        }
    }

    private func finish(_ ok: Bool) {
        if ok { UserDefaults.standard.set(true, forKey: Self.seenKey) }
        host?.dismiss(animated: true)
        host = nil
        let all = waiting
        waiting = []
        for c in all { c.resume(returning: ok) }
    }
}

struct AppleHealthIntroSheet: View {
    let onContinue: () -> Void
    let onNotNow: () -> Void

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 10) {
                        Image(systemName: "heart.fill").font(.system(size: 28)).foregroundStyle(Color.red).accessibilityHidden(true)
                        T("Apple Health").font(.hs(26, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                    }
                    .padding(.top, 24)
                    T("HolySteps uses Apple Health to count your steps and sleep, show the readings from your ring or watch, bring in temperatures and period history when you ask, and save how you feel after prayer.")
                        .font(.hs(15)).foregroundStyle(HS.text)
                    T("Next, iPhone asks which kinds of data HolySteps may use. You choose each one, and you can change your choice any time in the Health app or in Settings, under Health, then Data Access & Devices.")
                        .font(.hs(14)).foregroundStyle(HS.textSecondary)
                    VStack(alignment: .leading, spacing: 8) {
                        line("lock", "Your health data stays on this iPhone, except a step total you choose to share with a group, circle or Family Relay.")
                        line("nosign", "It is never used for advertising and never sold.")
                        line("hand.raised", "HolySteps reads only what each feature needs. The only thing it saves to Apple Health is the mood you log after prayer.")
                    }
                    GoldButton(title: "Continue") { onContinue() }
                        .padding(.top, 8)
                        .accessibilityIdentifier("apple-health-continue")
                    Button { onNotNow() } label: {
                        T("Not now").font(.hs(15, .semibold)).foregroundStyle(HS.gold).frame(maxWidth: .infinity).padding(.vertical, 10)
                    }
                }
                .padding(24)
            }
        }
    }

    private func line(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(HS.gold).frame(width: 18).padding(.top, 2).accessibilityHidden(true)
            T(text).font(.hs(13)).foregroundStyle(HS.textSecondary)
        }
    }
}

/// Profile › You › Apple Health (also under Profile › App › Devices): what HolySteps reads and writes, how the data
/// is kept, and the way to connect or change permissions.
struct AppleHealthView: View {
    @ObservedObject private var steps = StepsModel.shared
    @ObservedObject private var wear = WearableModel.shared
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        Image(systemName: "heart.fill").font(.system(size: 24)).foregroundStyle(Color.red).accessibilityHidden(true)
                        T("Apple Health").font(.hs(26)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                    }
                    T("HolySteps works with Apple Health, the Health app on your iPhone. You choose each kind of data it may use.")
                        .font(.hs(14)).foregroundStyle(HS.textSecondary)

                    if !steps.available {
                        GlassCard { T("Apple Health isn't available on this device.").font(.hs(14)).foregroundStyle(HS.textMuted) }
                    } else {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 8) {
                                    Image(systemName: steps.asked || wear.on ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(steps.asked || wear.on ? HS.ink(0x56B892) : HS.textMuted)
                                        .accessibilityHidden(true)
                                    T(steps.asked || wear.on ? "Connected to Apple Health" : "Not connected yet").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                                }
                                if !steps.asked {
                                    GoldButton(title: "Connect Apple Health") { Task { await steps.request() } }
                                        .accessibilityIdentifier("apple-health-connect")
                                }
                                Button { openURL(AppleHealthInfo.healthAppURL) } label: {
                                    T("Open the Health app").font(.hs(14, .semibold)).foregroundStyle(HS.gold)
                                }
                                NavigationLink { RingsWatchesView() } label: {
                                    T("Rings & watches: heart rate, HRV, blood oxygen and workouts").font(.hs(14, .semibold)).foregroundStyle(HS.gold).multilineTextAlignment(.leading)
                                }
                                .buttonStyle(.plain)
                                T("To change what HolySteps may read or write, open Settings, then Health, then Data Access & Devices, then HolySteps.")
                                    .font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                        }
                    }

                    SectionHeader(title: "What HolySteps reads").padding(.horizontal, -20)
                    GlassCard {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(AppleHealthInfo.reads) { row($0) }
                            T("Each kind is asked for only when you turn on the feature that uses it.").font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                    }

                    SectionHeader(title: "What HolySteps writes").padding(.horizontal, -20)
                    GlassCard {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(AppleHealthInfo.writes) { row($0) }
                            T("HolySteps never changes or deletes anything else in Apple Health.").font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                    }

                    SectionHeader(title: "Your health data").padding(.horizontal, -20)
                    GlassCard {
                        VStack(alignment: .leading, spacing: 8) {
                            bullet("Data read from Apple Health stays on this iPhone.")
                            bullet("The only exceptions are ones you choose: a step total you share with a group, circle or Family Relay, and, when smart features are on, today's step count sent with a coach request.")
                            bullet("Apple Health data is never used for advertising or marketing, and never sold.")
                        }
                    }
                }
                .padding(20).padding(.bottom, 40)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ k: AppleHealthInfo.Kind) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: k.symbol).font(.system(size: 14)).foregroundStyle(HS.gold).frame(width: 22).padding(.top, 2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                T(k.name).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                T(k.use).font(.hs(12)).foregroundStyle(HS.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func bullet(_ s: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(HS.gold).padding(.top, 3).accessibilityHidden(true)
            T(s).font(.hs(13)).foregroundStyle(HS.textSecondary)
        }
    }
}
