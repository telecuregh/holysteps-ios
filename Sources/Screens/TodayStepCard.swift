import SwiftUI

/// The one thing to do today, first on Faith → Today (same card as Android's TodayStepCard).
/// Before today's prayer: start a short prayer with Grace, or mark that you prayed. After it: the day is done,
/// with one next step: share a streak milestone, or invite a friend to keep a streak with you.
struct TodayStepCard: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var circles = CirclesModel.shared
    @Binding var image: VerseCard?
    @State private var busy = false
    @State private var share: HabitCircle?

    private static let milestones: Set<Int> = [3, 7, 14, 30, 60, 100, 365]
    private var done: Bool { store.prayerDays.contains(AppStore.dayKey()) }
    private var streak: Int { store.prayerStreak }
    private var hasFriend: Bool { circles.circles.contains { $0.isFriendStreak } }

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                if !done {
                    T("Today's step").font(.hs(12, .semibold)).foregroundStyle(HS.gold)
                    T("3 minutes of prayer with Grace").font(.hs(18, .semibold)).foregroundStyle(HS.text)
                    T(streak > 0 ? "Keep your streak going today." : "One short prayer starts your streak.")
                        .font(.hs(13)).foregroundStyle(HS.textMuted)
                    if let prayer = AudioPrayerSession.find("strength_grace_enough") {
                        T(prayer.title).font(.hs(14, .semibold)).foregroundStyle(HS.textSecondary)
                        NavigationLink { AudioPrayerView(startingSession: prayer) } label: { gold("Pray now") }
                            .buttonStyle(.plain).accessibilityIdentifier("today.grace")
                    } else {
                        T("This prayer is unavailable.").font(.hs(14)).foregroundStyle(HS.textSecondary)
                    }
                    Button { store.togglePrayer(firstOpen) } label: {
                        T("I already prayed today").font(.hs(13, .semibold)).foregroundStyle(HS.peach).frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.plain)
                } else {
                    T("Done for today 🙌").font(.hs(18, .semibold)).foregroundStyle(HS.text)
                    D(tr(streak == 1 ? "{0} day in a row" : "{0} days in a row").replacingOccurrences(of: "{0}", with: "\(streak)"))
                        .font(.hs(13)).foregroundStyle(HS.textMuted)
                    if Self.milestones.contains(streak) {
                        Button {
                            image = VerseCard(text: tr("{0} days in a row with God. One holy step at a time.").replacingOccurrences(of: "{0}", with: "\(streak)"),
                                              ref: "HolySteps", translation: "", attribution: "")
                        } label: { gold("Share your streak") }.buttonStyle(.plain)
                    } else if !hasFriend {
                        T("A friend makes it easier to come back tomorrow.").font(.hs(13)).foregroundStyle(HS.textSecondary)
                        Button { Task { await invite() } } label: { gold(busy ? "Making your invite…" : "Keep it going with a friend") }
                            .buttonStyle(.plain).disabled(busy)
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .sheet(item: $share) { s in
            VStack(spacing: 16) {
                T("Invite your friend").font(.hs(20, .semibold))
                D(s.inviteCode).font(.hs(24, .bold)).foregroundStyle(HS.gold)
                ShareLink(item: InviteCode.link(s.inviteCode),
                          message: Text(tr("Keep a prayer streak with me on HolySteps! It grows on days we both pray or read the Bible. Or enter code {0}.").replacingOccurrences(of: "{0}", with: s.inviteCode))) {
                    gold("Share invite")
                }
            }
            .padding(24)
            .presentationDetents([.medium])
        }
    }

    private var firstOpen: Int { store.prayerDoneToday.firstIndex(of: false) ?? 0 }

    private func gold(_ title: String) -> some View {
        T(title).font(.hs(14, .semibold)).foregroundStyle(HS.onGold).frame(maxWidth: .infinity).padding(.vertical, 12)
            .background(GoldSatin(shape: RoundedRectangle(cornerRadius: 14)))
    }

    private func invite() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        if let made = await circles.create(.friendStreak, name: "", habit: "", displayName: store.name) { share = made }
    }
}
