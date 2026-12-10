import SwiftUI

/// The "Mental Health" sub-tab on the Women's (Cycle) and Men's screens (Android: the same tab on CycleScreen and
/// MensHealthScreen). It names the area plainly and opens the Grace-read library, the private mood check and crisis
/// guidance (local emergency number or a crisis line where you live), so nobody has to dig through "More" to find them.
struct MentalHealthTab: View {
    let men: Bool
    private var tint: UInt32 { men ? 0x8B5CF6 : 0xF472B6 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                T(men ? "🧠 Men's Mental Health" : "💜 Women's Mental Health").font(.hs(20, .bold)).foregroundStyle(HS.text).appScreen("mental_health")
                T(men ? "Spoken guidance for depression, anger, grief, anxiety, burnout and recovery. Read by Grace. Private, on your phone."
                      : "Spoken guidance for anxiety, PMS/PMDD, postpartum, grief, burnout and self-worth. Read by Grace. Private, on your phone.")
                    .font(.hs(13)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20).padding(.top, 16)

            if men {
                CoverCard(emoji: "🎧", title: "Listen now", subtitle: "Everyday sessions and talks, read by Grace", tint: tint) { MensMindView() }
                    .padding(.horizontal, 20).padding(.top, 14)
            } else {
                CoverCard(emoji: "🎧", title: "Listen now", subtitle: "Everyday sessions and talks, read by Grace", tint: tint) { WomenMindView() }
                    .padding(.horizontal, 20).padding(.top, 14)
            }
            // Mind Companion: Grace speaking directly to a man or a woman (Android's MindCompanionScreen).
            CoverCard(emoji: "💬", title: "Mind Companion", subtitle: "Grace speaks to what you're going through. Written words, not a chat.", tint: tint) { MindCompanionView(men: men) }
                .padding(.horizontal, 20).padding(.top, 12)
            CoverCard(emoji: "🧠", title: "Mood check-in", subtitle: "A private 1-minute check, with crisis help if you need it", tint: 0xA78BFA) { MoodCheckView() }
                .padding(.horizontal, 20).padding(.top, 12)
            CoverCard(emoji: "🌬️", title: "Anxiety check (GAD-7)", subtitle: "7 questions, 1 minute, private", tint: 0x60A5FA) { ScreenerView(screener: .gad7) }
                .padding(.horizontal, 20).padding(.top, 12)
            CoverCard(emoji: "🍷", title: "Alcohol check (AUDIT-C)", subtitle: "3 questions, private, no judgment", tint: 0xF59E0B) { ScreenerView(screener: .auditC) }
                .padding(.horizontal, 20).padding(.top, 12)
            CoverCard(emoji: "🛟", title: "My safety plan", subtitle: "Ready for the hardest moments. Kept only on this phone.", tint: 0xF87171) {
                NpSafetyPlanView(general: !NewParentCare.inNewParentSeason)
            }
            .padding(.horizontal, 20).padding(.top, 12)

            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    T("Need to talk to someone now?").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    T(CrisisLine.guidance)
                        .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                    Link(destination: CrisisWords.directory) {
                        T(CrisisWords.findHelpline).font(.hs(13, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44)
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 12)

            T("Not medical advice. HolySteps doesn't diagnose or treat any condition.")
                .font(.hs(11)).foregroundStyle(HS.textMuted).padding(.horizontal, 20).padding(.top, 12)
        }
    }
}
