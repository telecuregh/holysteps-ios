import SwiftUI

/// What HolySteps' AI may get (AIDataScope has the rule). Smart features ("aiFeaturesOn") are off until the person
/// allows them; when on, Faith Chat sends only what the person types in it (AIProxy, subpoena-free). A saved journal
/// entry's text goes out, to write its reflection, only with "Use my data" ("aiUseMyData") and "Use my health info"
/// as well (the consent screen below). Nothing else from the app is sent. The replies come from Google's Gemini API
/// (its free tier for now) with Groq as the backup. All can be turned off at any time (Profile > Faith and content).
/// Off by default, as on Android.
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
        return tr("AI chat is still on. It sends only what you type in the chat.")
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
    /// Who writes the replies today (the server's order, ai.ts): Google's Gemini API, on its free tier for now, with Groq
    /// as the backup when Gemini is busy. The consent sheet, Profile and the privacy policy name the same two.
    static let providers = "Google (Gemini) and Groq"
    /// Exactly what is sent (AIProxy sends only these; Faith Chat's request carries no name, steps or health details).
    static let baseItems = [
        "Faith Chat: only the message you type and the last few messages of that chat",
        "Journal reflections: the text of each journal entry you save, only if you also turn on \"Use my health info in coaching\"",
        "Nothing else from the app: not your account ID, name, steps, cycle or other health logs",
    ]
    /// The free-tier line: true while the server runs on Gemini's free tier (aiProviderPolicy.ts, owner switch).
    static let freeTierNote = "Right now HolySteps uses Gemini's free tier, so Google may keep what is sent and use it to improve its services, and people at Google may read it. Groq may keep it under its own terms. Don't send anything you want to keep private."
    /// true only when smart features are on and the person agreed to share their data and health context.
    static var healthContext: Bool { scope.health }
    /// What "Use my health info in coaching" adds to what is sent: the journal entry, for its reflection. Nothing else.
    static let sentItems = [
        "The text of each journal entry you save, so the AI can write a reflection on it",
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
                T(on ? "On: you can turn on journal reflections below. Faith Chat still sends only what you type."
                     : "Off: the AI gets only what you type in Faith Chat, and journal reflections stay off.")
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
                    T(on ? "On: each journal entry you save is sent to write its reflection. Tap to see or change."
                         : "Off: no journal text or health info is sent to the AI. Tap to see what turning it on would send.")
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
                    T("Off unless you turn it on. When it's on, HolySteps also sends this to the AI service:")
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
                    T("It goes through HolySteps' server, without your account ID, to Google's Gemini service, or to Groq when Gemini is busy. Your cycle, mood, sleep, pregnancy details and ring or watch numbers are never sent.")
                        .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    T(AIConsent.freeTierNote)
                        .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    T("When it's off, no journal text is sent, and each entry gets a scripture reflection made on this phone.")
                        .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    if !aiOn || !AIConsent.useMyData {
                        T("Turning this on also turns on smart features (Faith Chat sends the messages you type) and \"Use my data in AI replies\".")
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
                    T("Faith Chat and journal reflections are written by an AI service. To write a reply, HolySteps sends what's listed below through its server, without your account ID, to Google's Gemini service, or to Groq when Gemini is busy:")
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
                    T(AIConsent.freeTierNote)
                        .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    T("Nothing is sent until you tap Allow, and you can turn this off any time in Profile, under Faith and content.")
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
