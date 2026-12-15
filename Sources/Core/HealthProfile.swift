import SwiftUI

/// Android's GynCondition + HealthProfile (AppState.kt:383-392, data/HealthProfile.kt): conditions a person can
/// opt in to for extra, condition-relevant symptoms and a practical (non-diagnostic) care note. Kept on this
/// phone only — never shared, never synced, never a diagnosis — same as every other personal-health setting.
struct GynCondition: Identifiable {
    let id: String
    let label: String
    let emoji: String
    let description: String
    /// Hidden for men, same as Android's `womenOnly`.
    let womenOnly: Bool
}

enum HealthProfile {
    static let all: [GynCondition] = [
        GynCondition(id: "PCOS", label: "PCOS", emoji: "🔄",
                      description: "Adds PCOS-related symptoms and pattern tracking to your cycle log", womenOnly: true),
        GynCondition(id: "ENDOMETRIOSIS", label: "Endometriosis", emoji: "🎗️",
                      description: "Adds endometriosis-related symptoms and pain-pattern tracking", womenOnly: true),
        GynCondition(id: "PMDD", label: "PMDD (severe PMS)", emoji: "🌧️",
                      description: "Tracks mood before your period and flags the days to plan gently", womenOnly: true),
        GynCondition(id: "FIBROIDS", label: "Fibroids", emoji: "🩸",
                      description: "Tracks heavy bleeding, pressure and tiredness", womenOnly: true),
        GynCondition(id: "IRREGULAR", label: "Irregular periods", emoji: "📉",
                      description: "Treats predictions as rough guides and tracks what changes", womenOnly: true),
        GynCondition(id: "THYROID", label: "Thyroid condition", emoji: "🦋",
                      description: "Tracks energy, cold or heat, and mood swings", womenOnly: false),
        GynCondition(id: "ANEMIA", label: "Low iron (anemia)", emoji: "🫀",
                      description: "Tracks tiredness and dizziness; gentler workouts on low days", womenOnly: false),
        GynCondition(id: "MIGRAINE", label: "Migraines", emoji: "⚡",
                      description: "Tracks headaches and what comes before them", womenOnly: false),
        GynCondition(id: "DIABETES", label: "Diabetes", emoji: "🩺",
                      description: "Movement tips that help blood sugar, and reminders to check before hard workouts", womenOnly: false),
        GynCondition(id: "HIGH_BP", label: "High blood pressure", emoji: "❤️",
                      description: "Favors steady cardio over heavy straining lifts", womenOnly: false),
    ]

    /// The conditions offered to this person: women see every item, men see the ones that aren't gynecological.
    static func offered(male: Bool) -> [GynCondition] { all.filter { !$0.womenOnly || !male } }

    /// Extra symptoms this condition adds to the cycle log, beyond the base set. PCOS and endometriosis keep
    /// their own symptom lists in the cycle tracker already (CycleTools.swift) and aren't repeated here.
    static let symptoms: [String: [String]] = [
        "PMDD": ["😞 Hopeless or very low", "😤 Very irritable", "😰 On edge", "💤 Can't focus"],
        "FIBROIDS": ["🩸 Very heavy bleeding", "⏳ Period over 7 days", "🫃 Belly pressure", "🚻 Peeing often"],
        "IRREGULAR": ["❓ Late period", "🩸 Spotting between periods", "⏩ Short cycle"],
        "THYROID": ["🥶 Always cold", "🥵 Too warm", "🐢 Sluggish", "💓 Racing heart"],
        "ANEMIA": ["😵 Dizzy standing up", "🫁 Short of breath", "🥱 Worn out"],
        "MIGRAINE": ["⚡ Migraine", "🌈 Aura", "🔆 Light hurts"],
        "DIABETES": ["📉 Low sugar", "📈 High sugar", "🥤 Very thirsty"],
        "HIGH_BP": ["🤕 Pounding headache", "😵 Lightheaded"],
    ]

    /// One practical, non-diagnostic note per condition (movement included). Not shown for PCOS/Endometriosis,
    /// which already have their own dedicated care content in the cycle tracker.
    static func care(_ id: String) -> String? {
        switch id {
        case "PMDD": return "Mark the week before your period on your calendar and keep it lighter. Walks, steady meals and sleep help many women. If those days bring thoughts of hurting yourself, don't wait: call your local emergency number or reach out to a crisis line where you live, and talk to your doctor. PMDD is treatable."
        case "FIBROIDS": return "On heavy days, iron-rich food and gentle movement usually feel better than hard workouts. Soaking a pad or tampon every hour, or feeling faint, is a reason to call your doctor."
        case "IRREGULAR": return "Predictions are rough guides for you. Log every period start so the app learns your real pattern, and mention big changes to your doctor."
        case "THYROID": return "Take your medicine at the same time each day as prescribed. Energy can swing, so let the plan go gentler on sluggish days."
        case "ANEMIA": return "On worn-out or dizzy days, choose walking or stretching over hard cardio. Iron-rich foods with vitamin C help your body absorb iron."
        case "MIGRAINE": return "Regular sleep, meals and water help many people. Logging what came before each migraine (food, sleep, your cycle) can show your triggers."
        case "DIABETES": return "A short walk after meals may support blood-sugar management. If you use insulin or medicine that can cause low blood sugar, follow your clinician's exercise plan and ask when to check and what fast-acting carbohydrate to carry."
        case "HIGH_BP": return "Brisk walking, cycling and swimming help blood pressure. Breathe out on the effort and skip very heavy lifts that make you hold your breath."
        default: return nil
        }
    }

    /// The person's opted-in conditions (GynCondition.id values). Local only — never shared, never synced to
    /// an account, same as every other personal-health setting in HolySteps.
    static var conditions: Set<String> {
        get { Set(SecureStore.load([String].self, forKey: "cycleConditions") ?? []) }
        set { SecureStore.set(newValue.isEmpty ? [String]?.none : Array(newValue).sorted(), forKey: "cycleConditions") }
    }
}

/// Android's Health Profile MultiChoiceDialog (ProfileScreen.kt): opt-in condition toggles, filtered by gender.
struct HealthProfileSheet: View {
    let male: Bool
    @State private var selected = HealthProfile.conditions

    var body: some View {
        HSSheet(title: "Wellness profile") {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    T("Optional. It adds matching symptoms to your log, tips and gentler workouts where they help. Kept on this phone only, never shared, and never a diagnosis.")
                        .font(.hs(12)).foregroundStyle(HS.textMuted).padding(.bottom, 4)
                    ForEach(HealthProfile.offered(male: male)) { c in
                        let on = selected.contains(c.id)
                        Button {
                            if on { selected.remove(c.id) } else { selected.insert(c.id) }
                            HealthProfile.conditions = selected
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                D(c.emoji).font(.scaled(20)).frame(width: 26)
                                VStack(alignment: .leading, spacing: 2) {
                                    T(c.label).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                    T(c.description).font(.hs(12)).foregroundStyle(HS.textMuted)
                                }
                                Spacer(minLength: 6)
                                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(on ? HS.gold : HS.textMuted)
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(on ? HS.goldButton.opacity(0.14) : HS.cardFill))
                            .contentShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
        }
    }
}
