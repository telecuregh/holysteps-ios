import SwiftUI

/// AI privacy boundary: only words deliberately typed in AI Chat and recent replies in that chat may be sent to a
/// provider. Profile, health, cycle, journal, prayer, step, wearable and app data stay on this iPhone.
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
        "Only the words you deliberately type in AI Chat and recent replies in that same chat",
        "Your profile, faith choices, cycle, pregnancy, health, journal, prayer, steps, sleep and wearable data stay on this iPhone",
        "Automatic coach notes, journal reflections, devotionals and walk feedback are generated on this iPhone",
    ]
    /// Legacy property retained while older views migrate. Health/app context is never sent.
    static var healthContext: Bool { false }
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

/// Settings privacy statement replacing the former health-context sharing control.
struct AIHealthConsentRow: View {
    @AppStorage(AIConsent.key) private var on = false
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lock.shield.fill").foregroundStyle(HS.gold).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                T("Your app data stays on this iPhone").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                T("AI receives only words you deliberately type in AI Chat. Profile, cycle, health, journal, prayer, steps, sleep and wearable data are never sent to AI.")
                    .font(.hs(12)).foregroundStyle(HS.textMuted).multilineTextAlignment(.leading)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
        .onAppear { if on { on = false } }
    }
}

/// The one-time AI consent sheet, shown before the first AI Chat request and when chat is turned on in Profile. It names what is sent and to whom. Allow sets
/// aiFeaturesOn = true; Not now (or Close) leaves it off and the surface keeps its plain, on-phone fallback.
struct AIConsentSheet: View {
    var onAllow: () -> Void = {}
    @AppStorage("aiFeaturesOn") private var aiOn = false
    @Environment(\.dismiss) private var dismiss
    /// The 18+ question comes before Allow (AIAge), once.
    @State private var adult = AIAge.confirmed
    @State private var under = AIAge.answered && !AIAge.confirmed

    var body: some View {
        HSSheet(title: "AI Chat") {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T("Use AI to write replies?").font(.hs(22, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                    T("To write an AI Chat reply, HolySteps sends only the chat text below to its server, which passes it to an approved OpenAI, Google (Gemini), xAI (Grok), or Groq API configuration—not a free provider tier:")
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
                    T("The provider uses typed chat to generate the reply and for limited safety monitoring under its terms; API content is not used to train its models. Nothing is sent until you tap Allow. Do not type anything you do not want sent to that provider.")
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
