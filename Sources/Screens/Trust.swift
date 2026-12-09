import SwiftUI

/// Android's TrustScreen ("Our promises to you"), keeping only what the iPhone app really does: it has no backup yet
/// and no Google Play, so those lines are left out.
struct TrustView: View {
    @Environment(\.openURL) private var openURL
    @State private var plans = false

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T("How we treat you").font(.hs(24, .semibold)).foregroundStyle(HS.text)
                    T("Short and plain. The full text is in the Privacy Policy and Terms.").font(.hs(13)).foregroundStyle(HS.textSecondary)
                    card("Your data", [
                        "We do not sell your personal information or use it for ads. There are no ad networks in HolySteps.",
                        "Your mood check-ins, journal and prayers stay on your phone. We never collect anything you write, log, pray or listen to.",
                        "We don't keep your network address, your city or a list of the screens you open. Usage figures are anonymous counts.",
                        "What you write in circles, groups, reading groups and your church, and your Walk Safety location, is end-to-end encrypted: only the people in it can read it, not HolySteps. Groups made before this update switch over when a member opens them.",
                        SafetyModel.switchOverPolicy,
                        "Prayer Wall posts and comments you make now carry nothing that says who wrote them, and what you pray for stays on your phone. AI chat gets only what you type in the chat, never your account, birth year or health details.",
                        "Sharing your cycle with your partner sends only your phase dates, never symptoms, notes or moods. You choose how long the code works.",
                    ], link: "Read the Privacy Policy") { openURL(URL(string: AppLinks.site + "/privacy")!) }
                    card("Paying", [
                        "Most of HolySteps is free for good. Safety help, including crisis guidance and the mood check, is always free.",
                        "Plans renew each month or year until you cancel. The price you see is the price you pay.",
                        "If a plan is going to end, we tell you three days before, not after.",
                    ], link: "See plans") { plans = true }
                    card("Leaving", [
                        "Cancel any time in Settings on your iPhone, under your name then Subscriptions. You keep your plan until the end of the time you've paid for.",
                    ], link: "Manage subscriptions") { Task { await StoreKitManager.shared.showManageSubscriptions() } }
                }
                .padding(20).padding(.bottom, 40)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $plans) { PlansView() }
    }

    private func card(_ title: String, _ lines: [String], link: String, _ action: @escaping () -> Void) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                T(title).font(.hs(16, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                ForEach(lines, id: \.self) { l in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "checkmark").font(.scaled(11, weight: .bold)).foregroundStyle(HS.gold).padding(.top, 3).accessibilityHidden(true)
                        T(l).font(.hs(13)).foregroundStyle(HS.textSecondary)
                    }
                }
                Button(action: action) { D(tr(link) + " →").font(.hs(13, .semibold)).foregroundStyle(HS.gold) }.padding(.top, 2)
            }
        }
    }
}
