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
    /// Off until the person taps Allow on the AI consent sheet (AIConsentSheet) or turns it on in Profile: nothing is sent
    /// to an AI service before that (App Review 5.1.2(i)).
    static var smartFeaturesOn: Bool { UserDefaults.standard.object(forKey: "aiFeaturesOn") as? Bool ?? false }
    /// true until the person makes a choice in Profile (turned smart features on or off there, or tapped Allow). While
    /// nothing is decided, AI surfaces stay visible and ask with the consent sheet on first use.
    static var undecided: Bool { UserDefaults.standard.object(forKey: "aiFeaturesOn") == nil }
    /// AI surfaces (Faith Chat entry points) show while smart features are on or nobody has turned them off yet.
    static var offered: Bool { smartFeaturesOn || undecided }
    /// Approved API providers are selected on HolySteps' server. Free provider tiers never receive production chats.
    static let providers = "OpenAI, Google (Gemini), xAI (Grok), or Groq through HolySteps' server"
    static let baseItems = [
        "Faith Chat: the message you type and the last few messages of that chat, plus your first name, faith walk stage, goals, faith practice, and today's steps",
        "Adaptive Coach: your step count so far today, your daily step goal and today's workout",
        "Health details (cycle phase, mood, sleep, stressors, journal tone) only if you also turn on \"Use my health info in coaching\"; journal reflections need that too",
    ]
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
    @AppStorage("aiFeaturesOn") private var aiOn = false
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
                    T("It goes to HolySteps' server and then only to an approved AI API provider. HolySteps never sends your request to a free AI tier. The provider uses it to generate the answer and for limited safety monitoring under its terms; API content is not used to train its models. Your period dates, symptom logs and pregnancy details are never sent.")
                        .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    T("When it's off, the AI still works with what you type into it, your steps and today's workout, and nothing about your health is added.")
                        .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    if !aiOn {
                        T("Turning this on also turns on smart features, which send your messages, step count, step goal and today's workout through HolySteps' server to an approved AI API provider.")
                            .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    }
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

/// The one-time AI consent sheet, shown before the first AI request on any surface (Faith Chat, the Adaptive Coach,
/// journal reflections) and when smart features are turned on in Profile. It names what is sent and to whom. Allow sets
/// aiFeaturesOn = true; Not now (or Close) leaves it off and the surface keeps its plain, on-phone fallback.
struct AIConsentSheet: View {
    var onAllow: () -> Void = {}
    @AppStorage("aiFeaturesOn") private var aiOn = false
    @Environment(\.dismiss) private var dismiss
    /// The 18+ question comes before Allow (AIAge), once.
    @State private var adult = AIAge.confirmed
    @State private var under = AIAge.answered && !AIAge.confirmed

    var body: some View {
        HSSheet(title: "Smart features") {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T("Use AI to write replies?").font(.hs(22, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                    T("Faith Chat, the Adaptive Coach's daily note and journal reflections are written by an AI service. To write a reply, HolySteps sends these to its server, which passes them only to an approved OpenAI, Google (Gemini), xAI (Grok), or Groq API configuration—not a free provider tier:")
                        .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(AIConsent.baseItems, id: \.self) { item in
                            HStack(alignment: .top, spacing: 8) {
                                T("•").font(.hs(13)).foregroundStyle(HS.gold)
                                T(item).font(.hs(13)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
                    T("The provider uses it to generate the reply and for limited safety monitoring under its terms; API content is not used to train its models. Nothing is sent until you tap Allow, and you can turn this off any time in Profile, under Faith and content.")
                        .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    AILabel()
                    if adult {
                        GoldButton(title: "Allow") { aiOn = true; dismiss(); onAllow() }
                    } else if under {
                        T(AIAge.underAge).font(.hs(14)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
                    } else {
                        AIAgeQuestion { ok in if ok { adult = true } else { under = true } }
                    }
                    Button { dismiss() } label: {
                        T("Not now").font(.hs(14)).foregroundStyle(HS.textMuted).frame(maxWidth: .infinity).padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                }
                .padding(20)
            }
        }
    }
}

/// Shown at once, on this phone, when someone writes crisis words in an AI chat or the journal, before or beside any
/// AI reply, and before anything is posted to the community. No phone numbers or hotline names (HolySteps is used
/// worldwide): the local emergency number, someone they trust, a directory of crisis lines (findahelpline.com) and
/// their own safety plan.
struct CrisisHelpCard: View {
    @State private var plan = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            T("You don't have to carry this alone").font(.hs(15, .bold)).foregroundStyle(HS.ink(0xF87171))
            T(CrisisWords.guidance)
                .font(.hs(13)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
            if let call = CrisisWords.emergencyCallURL {
                Link(destination: call) { T(CrisisWords.callLocal).font(.hs(13, .semibold)).foregroundStyle(HS.ink(0xF87171)).frame(minHeight: 44) }
            } else {
                T(CrisisWords.callLocal).font(.hs(13, .semibold)).foregroundStyle(HS.text)
            }
            T(CrisisWords.supportText).font(.hs(12)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
            // The directory remains the fallback and covers countries outside the reviewed offline registry.
            Link(destination: CrisisWords.directory) {
                T(CrisisWords.findHelpline).font(.hs(13, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44)
            }
            T(CrisisWords.findHelplineNote).font(.hs(11)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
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
                NpSafetyPlanView(general: !NewParentCare.inNewParentSeason)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Close")) { plan = false }.tint(HS.goldButton) } }
            }
        }
    }
}
