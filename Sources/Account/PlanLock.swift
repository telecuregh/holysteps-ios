import SwiftUI

/// What a whole screen shows when it needs a plan the person doesn't have (Android's PlanLockScreen): what the feature
/// is, what it does, and a way to see the plans. Used for the screens that were free in earlier versions (the baby
/// tracker and the body & energy log), which stay open on a phone that already held records (LegacyTrackers).
enum PlanLock {
    struct Info: Equatable {
        let symbol: String
        let title: String
        let planLine: String
        let points: [String]
        /// Teen Mode never shows this lock (the screen behind it is adult-only).
        let adultOnly: Bool
    }

    /// The lock for each legacy tracker, worded as on Android.
    static func info(_ legacyKey: String) -> Info? {
        switch legacyKey {
        case "body":
            Info(symbol: "bolt", title: "Body & energy", planLine: "Comes with the Cycle or Wellness plan",
                 points: ["A daily log for menopause, arthritis, thyroid or chronic pain", "Rest days on hard days that keep your streak",
                          "Patterns and a 30-day report to share with your doctor", "Anything you've already logged is saved on this phone"],
                 adultOnly: false)
        case "baby":
            Info(symbol: "figure.and.child.holdinghands", title: "Baby tracker", planLine: "Comes with the Cycle or Wellness plan",
                 points: ["Feeds, sleep and diapers, with timers", "Growth charts and milestones",
                          "White noise, and sharing with a partner or caregiver", "Anything you've already logged is saved on this phone"],
                 adultOnly: true)
        default: nil
        }
    }

    enum Shown: Equatable { case content, lock(Info), card, teenHidden }

    /// What Gated draws: the screen when the plan covers it or the phone held records before it became paid; otherwise
    /// the full-screen lock for a legacy tracker (nothing for a teen when it's adult-only), or the usual lock card.
    static func decide(canUse: Bool, granted: Set<String>, legacyKey: String?, teen: Bool) -> Shown {
        if canUse || (legacyKey.map { granted.contains($0) } ?? false) { return .content }
        guard let k = legacyKey, let i = info(k) else { return .card }
        return teen && i.adultOnly ? .teenHidden : .lock(i)
    }
}

/// The full-screen lock (Android's PlanLockScreen), with an optional free part under it (the baby safety guide).
struct PlanLockView<Free: View>: View {
    let info: PlanLock.Info
    let onSeePlans: () -> Void
    @ViewBuilder var free: () -> Free

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GlassCard(warm: true) {
                        VStack(spacing: 8) {
                            IconBadge(symbol: info.symbol, size: 56)
                            T(info.title).font(.hs(24, .regular)).foregroundStyle(HS.text).multilineTextAlignment(.center)
                                .accessibilityAddTraits(.isHeader)
                            ItalicAccent(text: "included with a plan")
                            Label { T(info.planLine).font(.hs(13, .semibold)) } icon: { Image(systemName: "crown") }
                                .foregroundStyle(HS.gold).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    GlassCard(glow: HS.goldButton) {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(info.points, id: \.self) { p in
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: "checkmark").font(.scaled(13, weight: .bold)).foregroundStyle(HS.gold).frame(width: 18).accessibilityHidden(true)
                                    T(p).font(.hs(14)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    GoldButton(title: "See plans", action: onSeePlans)
                    free()
                    Spacer().frame(height: 40)
                }
                .padding(.horizontal, 20).padding(.top, 58)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .hsBackButton()
    }
}
