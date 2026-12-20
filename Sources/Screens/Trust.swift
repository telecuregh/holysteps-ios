import SwiftUI

/// Plain-language promises about paying and leaving. Privacy details live on the dedicated Privacy Policy page.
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
