import SwiftUI

/// A short pre-exercise safety check before the first guided workout, program day or Form Coach set (as on Android).
/// The seven questions follow the general health questions of the PAR-Q+ (the PAR-Q+ Collaboration's Physical
/// Activity Readiness Questionnaire, used by ACSM and CSEP). It is not the PAR-Q+ form itself, which must be used
/// whole and unchanged, so it is never named as one. Any "Yes" routes to "talk to your doctor first". Only the date it
/// was done is kept (no answers), and it is asked again after a year, since health can change.
enum ReadinessCheck {
    static let doneKey = "readinessCheckAt"
    static let questions = [
        "Has a doctor ever said you have a heart condition or high blood pressure?",
        "Do you feel pain in your chest at rest, during daily activities, or when you're active?",
        "In the last 12 months, have you lost your balance because of dizziness, or passed out?",
        "Have you been diagnosed with another long-term medical condition (other than heart disease or high blood pressure)?",
        "Are you taking prescribed medicine for a long-term medical condition?",
        "Do you have a bone, joint, or muscle problem now (or in the last 12 months) that more activity could make worse?",
        "Has a doctor ever said you should only exercise with medical supervision?",
    ]
    static var isCurrent: Bool {
        let t = UserDefaults.standard.double(forKey: doneKey)
        return t > 0 && Date().timeIntervalSince1970 - t < 365 * 86_400
    }
    static func markDone() { UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: doneKey) }
}

/// Covers a workout screen until the check is done. `onLeave` closes the workout ("Not now").
struct ReadinessCheckView: View {
    var onDone: () -> Void
    var onLeave: () -> Void
    @State private var answers: [Bool?] = Array(repeating: nil, count: ReadinessCheck.questions.count)

    private var allAnswered: Bool { answers.allSatisfy { $0 != nil } }
    private var anyYes: Bool { answers.contains { $0 == true } }

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    T("Before your first workout").font(.hs(24, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                    T("Seven quick questions to check it's safe for you to be more active. Your answers aren't saved or sent anywhere.")
                        .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                    ForEach(ReadinessCheck.questions.indices, id: \.self) { i in
                        GlassCard {
                            VStack(alignment: .leading, spacing: 8) {
                                D("\(i + 1). " + tr(ReadinessCheck.questions[i])).font(.hs(13, .semibold)).foregroundStyle(HS.text)
                                    .fixedSize(horizontal: false, vertical: true)
                                HStack(spacing: 10) {
                                    choice("Yes", on: answers[i] == true) { answers[i] = true }
                                    choice("No", on: answers[i] == false) { answers[i] = false }
                                }
                            }
                        }
                    }
                    T("Pregnant, or feeling unwell right now (like a cold or fever)? Check with your doctor or midwife first, and wait until you feel better.")
                        .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    if allAnswered {
                        if anyYes {
                            GlassCard(glow: HS.readable(0xF59E0B)) {
                                VStack(alignment: .leading, spacing: 8) {
                                    T("Talk to your doctor first").font(.hs(15, .bold)).foregroundStyle(HS.text)
                                    T("Because you answered yes, please talk with your doctor (or a qualified exercise professional) before you start these workouts, and tell them what you plan to do. Then follow their advice on how hard and how much.")
                                        .font(.hs(12)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                                    T("Stop and get help at once if you feel chest pain, severe shortness of breath, or faint during exercise. In an emergency, call your local emergency number.")
                                        .font(.hs(12)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            GoldButton(title: "My doctor says I can, continue") { ReadinessCheck.markDone(); onDone() }
                            Button { onLeave() } label: {
                                T("Not now").font(.hs(14)).foregroundStyle(HS.textMuted).frame(maxWidth: .infinity).padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)
                        } else {
                            T("You're clear to start. Begin gently and build up slowly. Stop if anything hurts, and see a doctor if you feel chest pain, dizziness or unusual shortness of breath.")
                                .font(.hs(12)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                            GoldButton(title: "Start") { ReadinessCheck.markDone(); onDone() }
                        }
                    } else {
                        Button { onLeave() } label: {
                            T("Not now").font(.hs(14)).foregroundStyle(HS.textMuted).frame(maxWidth: .infinity).padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20).padding(.top, 30).padding(.bottom, 30)
            }
        }
    }

    private func choice(_ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            T(label).font(.hs(13, .semibold)).foregroundStyle(on ? HS.onGold : HS.text)
                .frame(maxWidth: .infinity).padding(.vertical, 9)
                .background(Capsule().fill(on ? HS.goldFill : AnyShapeStyle(HS.overlay(0.07))))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Shows the readiness check over a workout screen the first time (and yearly after).
struct ReadinessGate: ViewModifier {
    var onReady: () -> Void
    var onLeave: () -> Void
    @State private var ready = ReadinessCheck.isCurrent
    func body(content: Content) -> some View {
        content.overlay {
            if !ready { ReadinessCheckView(onDone: { ready = true; onReady() }, onLeave: onLeave) }
        }
    }
}

extension View {
    /// Covers this workout screen with the readiness check until it's done. `onReady` runs once it's passed here
    /// (start the workout then, not before); `onLeave` closes the screen.
    func readinessGate(onReady: @escaping () -> Void = {}, onLeave: @escaping () -> Void) -> some View {
        modifier(ReadinessGate(onReady: onReady, onLeave: onLeave))
    }
}
