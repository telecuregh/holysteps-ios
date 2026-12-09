import SwiftUI

/// What HolySteps' AI may know about the person (AIDataScope has the rule). Smart features ("aiFeaturesOn") are off
/// until the person allows them; when on, the AI gets only what the person types into it. Name, faith walk, practice,
/// goals, steps and today's workout are added only with "Use my data" ("aiUseMyData"), and cycle phase and day,
/// perimenopause or menopause, mood and energy check-ins, sleep ratings, named stressors, journal text and ring or
/// watch numbers only with "Use my health info" as well (the consent screen below). All can be turned off at any
/// time (Profile > Faith and content). Off by default, as on Android.
enum AIConsent {
    static let key = "aiHealthContext"
    /// "Use my data in AI replies".
    static let useMyDataKey = "aiUseMyData"
    /// What may be sent right now (AIDataScope).
    static var scope: AIDataScope {
        let d = UserDefaults.standard
        return .stored(smartFeatures: d.object(forKey: "aiFeaturesOn") as? Bool, useMyData: d.object(forKey: useMyDataKey) as? Bool,
                       healthInfo: d.object(forKey: key) as? Bool)
    }
    /// Name, faith walk, practice, goals, steps, step goal and today's workout may go to the AI.
    static var useMyData: Bool { scope.personal }
    static func setUseMyData(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: useMyDataKey)
        // Health info rides on top of it: turning "Use my data" off turns that off too.
        if !on { UserDefaults.standard.set(false, forKey: key) }
    }
    /// Owner rule (Dec 8): someone who already used AI keeps it on; only "Use my data" starts off, and they are told
    /// once. Run at launch (HolyStepsApp.init): notes, the first time only, whether this person had AI on before.
    static func noteEarlierUse(_ d: UserDefaults = .standard) {
        guard !d.bool(forKey: "aiDefaultsSorted_2026_12") else { return }
        if d.object(forKey: "aiFeaturesOn") as? Bool == true, d.object(forKey: useMyDataKey) == nil, !scope.personal {
            d.set(true, forKey: "aiDataNoticePending")
        }
        d.set(true, forKey: "aiDefaultsSorted_2026_12")
    }
    /// The one-time notice for that person (nil once shown, or for anyone else).
    static func keptOnNoticeOnce(_ d: UserDefaults = .standard) -> String? {
        guard d.bool(forKey: "aiDataNoticePending") else { return nil }
        d.set(false, forKey: "aiDataNoticePending")
        return tr("AI chat is still on. It now sends only what you type. To include your name, goals, steps and workouts, turn on \"Use my data in AI replies\" in Profile.")
    }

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
    /// Exactly what goes to the AI providers, shown on the consent sheet.
    static let providers = "OpenAI, Google (Gemini), xAI (Grok) or Groq"
    static let baseItems = [
        "Faith Chat: only the message you type and the last few messages of that chat",
        "Your first name, faith walk, practice, goals, steps, step goal and today's workout only if you also turn on \"Use my data in AI replies\" (the Adaptive Coach needs it to write a plan)",
        "Health details (cycle phase, mood, sleep, stressors, journal tone) only if you also turn on \"Use my health info in coaching\"; journal reflections need that too",
    ]
    /// true only when smart features are on and the person agreed to share their data and health context.
    static var healthContext: Bool { scope.health }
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

/// "Use my data in AI replies": off until turned on here. Lists exactly what it adds to AI requests.
struct AIUseMyDataRow: View {
    @AppStorage("aiFeaturesOn") private var aiOn = false
    @State private var on = AIConsent.useMyData
    var body: some View {
        Toggle(isOn: Binding(get: { on }, set: { v in on = v; AIConsent.setUseMyData(v); if v { aiOn = true } })) {
            VStack(alignment: .leading, spacing: 2) {
                T("Use my data in AI replies").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                T(on ? "On: AI replies can use your first name, faith walk, practice and goals, your steps and step goal, and today's workout."
                     : "Off: the AI gets only what you type. The Adaptive Coach shows its plain note.")
                    .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(HS.goldButton)
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
        .onAppear { on = AIConsent.useMyData }
    }
}

/// The settings row for health context: shows the current choice and opens the consent screen.
struct AIHealthConsentRow: View {
    @AppStorage(AIConsent.key) private var stored = false
    /// Only so the row redraws when "Use my data" changes (health info needs it).
    @AppStorage(AIConsent.useMyDataKey) private var dataFlag: Bool?
    @State private var open = false
    private var on: Bool { stored && AIConsent.healthContext }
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
                    T("It goes to HolySteps' server, which passes it to one of our approved AI providers (OpenAI, Google Gemini, xAI Grok or Groq), used only to write the reply. Your period dates, symptom logs and pregnancy details are never sent.")
                        .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    T("When it's off, nothing about your health is added.")
                        .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    if !aiOn || !AIConsent.useMyData {
                        T("Turning this on also turns on smart features and \"Use my data in AI replies\", which send your messages, first name, faith walk, practice and goals, step count, step goal and today's workout to our approved AI providers (OpenAI, Google Gemini, xAI Grok or Groq) to write replies.")
                            .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    }
                    AILabel()
                    if on && AIConsent.healthContext {
                        GoldButton(title: "Turn it off") {
                            // Keep "Use my data" as it is now (it may have followed this switch until it was set).
                            AIConsent.setUseMyData(AIConsent.useMyData); on = false; dismiss()
                        }
                    } else {
                        GoldButton(title: "Yes, use my health info") { aiOn = true; AIConsent.setUseMyData(true); on = true; dismiss() }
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
                    T("Faith Chat, the Adaptive Coach's daily note and journal reflections are written by an AI service. To write a reply, HolySteps sends these to its server, which passes them to one of our approved AI providers (OpenAI, Google Gemini, xAI Grok or Groq):")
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
                    T("It's used only to write the reply. Nothing is sent until you tap Allow, and you can turn this off any time in Profile, under Faith and content.")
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
            T("Reach someone you trust and tell them what's going on.")
                .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
            // A directory of crisis lines by country: the app itself never names a hotline or a number.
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
