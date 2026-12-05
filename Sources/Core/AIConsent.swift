import SwiftUI

/// What HolySteps' AI may know about the person's health. Smart features ("aiFeaturesOn") can be on while this stays
/// off: the AI then gets only what the person types into it and plain app facts (steps, today's workout, faith walk).
/// Cycle phase and day, perimenopause or menopause, mood and energy check-ins, sleep ratings, named stressors, journal
/// text and ring or watch numbers go into a prompt only after the person turns this on in the consent screen below,
/// and it can be turned off at any time (Profile > Faith and content). Off by default, as on Android.
enum AIConsent {
    static let key = "aiHealthContext"
    /// Shown on every AI chat surface: the person must always know they are talking to an AI.
    static let label = "AI, not a person. Not therapy or medical advice."
    static var smartFeaturesOn: Bool { UserDefaults.standard.object(forKey: "aiFeaturesOn") as? Bool ?? true }
    /// true only when smart features are on and the person agreed to share health context.
    static var healthContext: Bool { smartFeaturesOn && UserDefaults.standard.bool(forKey: key) }
    static let sentItems = [
        "Your cycle phase and cycle day (never your dates or logged symptoms)",
        "Your life stage, such as perimenopause or menopause",
        "Today's check-in: mood, energy, clarity and peace (1 to 5) and how you slept",
        "Things you told the coach are weighing on you",
        "The tone of your latest journal entry, and the journal entry you ask a reflection for",
        "Numbers from your ring or watch",
    ]
}

/// The small "AI, not a person" line every AI chat surface shows.
struct AILabel: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle").font(.system(size: 11)).accessibilityHidden(true)
            T(AIConsent.label).font(.hs(11, .semibold))
        }
        .foregroundStyle(HS.textMuted)
        .accessibilityElement(children: .combine)
    }
}

/// The settings row for health context: shows the current choice and opens the consent screen.
struct AIHealthConsentRow: View {
    @AppStorage(AIConsent.key) private var on = false
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    T("Use my health info in coaching").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    T(on ? "On: coaching can use your cycle, mood, sleep and journal tone. Tap to see or change."
                         : "Off: no health info is sent to the AI. Tap to see what turning it on would share.")
                        .font(.hs(12)).foregroundStyle(HS.textMuted).multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(HS.textMuted).accessibilityHidden(true)
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $open) { AIHealthConsentView() }
    }
}

/// The separate consent screen: lists exactly what is sent, where, and how to stop it.
struct AIHealthConsentView: View {
    @AppStorage(AIConsent.key) private var on = false
    @AppStorage("aiFeaturesOn") private var aiOn = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HSSheet(title: "Health info in coaching") {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T("Use my health info in coaching").font(.hs(22, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                    T("Off unless you turn it on. When it's on, HolySteps adds these to what it sends the AI service that writes your coach notes, chat answers and journal reflections:")
                        .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(AIConsent.sentItems, id: \.self) { item in
                            HStack(alignment: .top, spacing: 8) {
                                T("•").font(.hs(13)).foregroundStyle(HS.gold)
                                T(item).font(.hs(13)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
                    T("It goes to HolySteps' server, which passes it to an outside AI provider to write the reply. It is not used for ads and not sold. Your period dates, symptom logs and pregnancy details are never sent.")
                        .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    T("When it's off, the AI still works with what you type into it, your steps and today's workout, and nothing about your health is added.")
                        .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    AILabel()
                    if on {
                        GoldButton(title: "Turn it off") { on = false; dismiss() }
                    } else {
                        GoldButton(title: "Yes, use my health info") { on = true; aiOn = true; dismiss() }
                        Button { dismiss() } label: {
                            T("Not now").font(.hs(14)).foregroundStyle(HS.textMuted).frame(maxWidth: .infinity).padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                    }
                    T("You can change this any time in Profile, under Faith and content.").font(.hs(11)).foregroundStyle(HS.textSubtle)
                }
                .padding(20)
            }
        }
    }
}

/// Shown at once, on this phone, when someone writes crisis words in an AI chat or the journal, before or beside any
/// AI reply. No phone numbers or hotline names (HolySteps is used worldwide): the local emergency number, someone
/// they trust, and their own safety plan.
struct CrisisHelpCard: View {
    @State private var plan = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            T("You don't have to carry this alone").font(.hs(15, .bold)).foregroundStyle(HS.ink(0xF87171))
            T("If you're thinking about ending your life or you're in danger, call your local emergency number now, or reach someone you trust and tell them what's going on.")
                .font(.hs(13)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
            Button { plan = true } label: {
                T("Open my safety plan").font(.hs(13, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44)
            }
            .buttonStyle(.plain)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(hex: 0xF87171).opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color(hex: 0xF87171).opacity(0.35), lineWidth: 1))
        .sheet(isPresented: $plan) {
            NavigationStack {
                NpSafetyPlanView(general: true)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Close")) { plan = false }.tint(HS.goldButton) } }
            }
        }
    }
}
